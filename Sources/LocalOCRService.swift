import Foundation
import ImageIO
import Vision

struct LocalOCRResult: Equatable {
    let text: String
    let lineCount: Int

    var charCount: Int { text.count }
    var isEmpty: Bool { text.isEmpty }

    static let empty = LocalOCRResult(text: "", lineCount: 0)
}

/// Strictly on-device OCR powered by Apple Vision (`VNRecognizeTextRequest`).
/// Zero network requests and zero extra macOS permissions (operates on images already copied into history).
enum LocalOCRService {
    private static let maxInputBytes = 50 * 1024 * 1024
    private static let maxSourceDimension = 16_384
    private static let maxSourcePixels = 64_000_000
    private static let maxOCRPixelSize = 4_096

    private static let preferredLanguages = [
        "en-US",
        "ru-RU",
        "uk-UA",
        "de-DE",
        "fr-FR",
        "es-ES"
    ]

    /// Runs on-device OCR off the main thread and delivers the result on the main queue.
    static func recognizeTextAsync(from imageData: Data, completion: @escaping (LocalOCRResult) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = recognizeText(from: imageData)
            DispatchQueue.main.async {
                completion(result)
            }
        }
    }

    /// Synchronous on-device OCR safe to invoke on a background queue (or in isolated unit tests).
    static func recognizeText(from imageData: Data) -> LocalOCRResult {
        guard let cgImage = safeLoadCGImage(from: imageData) else {
            return .empty
        }

        return autoreleasepool {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true

            if #available(macOS 14.0, *) {
                request.automaticallyDetectsLanguage = true
            }

            if let supported = try? request.supportedRecognitionLanguages() {
                let supportedSet = Set(supported)
                let chosen = preferredLanguages.filter { supportedSet.contains($0) }
                if !chosen.isEmpty {
                    request.recognitionLanguages = chosen
                }
            } else {
                request.recognitionLanguages = preferredLanguages
            }

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                return .empty
            }

            guard let observations = request.results, !observations.isEmpty else {
                return .empty
            }

            var lines: [String] = []
            lines.reserveCapacity(observations.count)
            for observation in observations {
                if let top = observation.topCandidates(1).first {
                    let trimmed = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        lines.append(trimmed)
                    }
                }
            }

            guard !lines.isEmpty else {
                return .empty
            }
            return LocalOCRResult(text: lines.joined(separator: "\n"), lineCount: lines.count)
        }
    }

    /// Safely validates image headers and downscales oversized images before handing pixels to Vision.
    static func safeLoadCGImage(from imageData: Data) -> CGImage? {
        guard !imageData.isEmpty, imageData.count <= maxInputBytes else {
            return nil
        }

        return autoreleasepool {
            let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
            guard let source = CGImageSourceCreateWithData(imageData as CFData, sourceOpts as CFDictionary),
                  let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = props[kCGImagePropertyPixelWidth] as? Int,
                  let height = props[kCGImagePropertyPixelHeight] as? Int else {
                return nil
            }

            guard width > 0, height > 0,
                  width <= maxSourceDimension, height <= maxSourceDimension,
                  width * height <= maxSourcePixels else {
                return nil
            }

            let maxSide = max(width, height)
            let orientation = (props[kCGImagePropertyOrientation] as? Int) ?? 1

            if maxSide > maxOCRPixelSize || orientation != 1 {
                let thumbOpts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: min(maxSide, maxOCRPixelSize),
                    kCGImageSourceShouldCache: false
                ]
                return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary)
            }

            let decodeOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
            return CGImageSourceCreateImageAtIndex(source, 0, decodeOpts as CFDictionary)
        }
    }
}
