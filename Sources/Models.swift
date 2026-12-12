import AppKit
import Carbon
import CryptoKit
import Foundation

enum ClipKind: String, Codable {
    case text
    case image
    case files
}

enum PasteboardAccessState: Equatable {
    case allowed
    case ask
    case denied
}

struct ClipItem: Identifiable, Codable, Equatable {
    let id: UUID
    let kind: ClipKind

    // Lightweight metadata kept in RAM & metadata.enc
    var previewText: String
    var searchableIndex: String
    var inlineText: String?          // Populated for normal texts <= 8 KB
    var textBlobFilename: String?    // Encrypted blob in blobs/<uuid>.txt.enc for > 8 KB texts
    var rtfFilename: String?         // Encrypted RTF sidecar in blobs/<uuid>.rtf.enc
    var htmlFilename: String?        // Encrypted HTML sidecar in blobs/<uuid>.html.enc

    // Images
    var imageFilename: String?       // Encrypted image in images/<uuid>.png.enc or <uuid>.jpg.enc
    var thumbFilename: String?       // Encrypted small thumbnail in thumbs/<uuid>.thumb.enc
    var imageWidth: Int?
    var imageHeight: Int?
    var imageByteSize: Int?
    var thumbByteSize: Int?
    var imageFormat: String?         // "png" or "jpeg"

    // Finder Files
    var filePaths: [String]?

    // Text metrics & flags
    var charCount: Int?
    var lineCount: Int?
    var isLink: Bool
    var isRTL: Bool
    var isTruncated: Bool
    var originalByteCount: Int?
    var isOneTimeCode: Bool
    var expiresAt: Date?

    // Provenance & state
    var sourceAppName: String?
    var createdAt: Date
    var captureSequence: UInt64?
    var isPinned: Bool
    var contentHash: String
    var sourcePayloadHash: String? = nil

    // Tracking URL sanitizer metadata (backward-compatible optional fields)
    var originalURL: String? = nil
    var cleanedTrackingCount: Int? = nil

    var hasRichFormatting: Bool {
        rtfFilename != nil || htmlFilename != nil
    }

    var totalMediaBytes: Int {
        (imageByteSize ?? 0) + (thumbByteSize ?? 0)
    }

    var displaySubtitle: String {
        var parts: [String] = []
        if let app = sourceAppName, !app.isEmpty {
            parts.append(app)
        }
        switch kind {
        case .image:
            if let w = imageWidth, let h = imageHeight {
                parts.append("\(w)×\(h)")
            }
        case .files:
            let count = filePaths?.count ?? 0
            if count > 0 {
                parts.append(L10n.fileCount(count))
            }
        case .text:
            if let lines = lineCount, lines > 3 {
                parts.append(L10n.lineCount(lines))
            } else if let chars = charCount, chars > 120 {
                parts.append(L10n.charCount(chars))
            }
        }
        parts.append(L10n.formatRelativeTime(createdAt))
        return parts.joined(separator: " · ")
    }

    var primaryLinkURL: URL? {
        guard kind == .text, isLink else { return nil }
        let raw = (inlineText ?? previewText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    var canCleanTrackingURL: Bool {
        guard kind == .text, isLink, cleanedTrackingCount == nil else { return false }
        let raw = inlineText ?? previewText
        return URLSanitizer.hasTrackingParameters(raw)
    }

    var canRestoreOriginalURL: Bool {
        kind == .text && originalURL != nil && (cleanedTrackingCount ?? 0) > 0
    }

    static func detectLink(_ text: String) -> Bool {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.count <= 4096,
              !raw.contains(where: { $0.isWhitespace || $0.isNewline }),
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              url.host != nil else {
            return false
        }
        return scheme == "http" || scheme == "https"
    }

    /// Detects http(s), blob:, or data:image/ URLs that browsers place alongside copied images.
    static func isBareWebOrImageURL(_ text: String) -> Bool {
        // Avoid allocating/lowercasing giant non-URL strings on the main thread.
        guard text.utf8.count <= 4 * 1024 * 1024 else { return false }
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !raw.contains(where: { $0.isWhitespace || $0.isNewline }) else {
            return false
        }
        let prefixLower = raw.prefix(12).lowercased()
        if prefixLower.hasPrefix("blob:") || prefixLower.hasPrefix("data:image/") {
            return true
        }
        return detectLink(raw)
    }
}

enum FilterTab: String, CaseIterable {
    case all
    case pinned
    case images
    case files

    var title: String {
        switch self {
        case .all: return L10n.tabAll
        case .pinned: return L10n.tabPinned
        case .images: return L10n.tabImages
        case .files: return L10n.tabFiles
        }
    }
}

enum HotkeyPreset: String, CaseIterable {
    case ctrlV = "ctrl_v"
    case ctrlShiftV = "ctrl_shift_v"
    case cmdShiftV = "cmd_shift_v"

    var title: String {
        switch self {
        case .ctrlV:
            return "Control + V (⌃V)"
        case .ctrlShiftV:
            return "Control + Shift + V (⌃⇧V)"
        case .cmdShiftV:
            return "Command + Shift + V (⌘⇧V)"
        }
    }

    var shortBadge: String {
        switch self {
        case .ctrlV:
            return "⌃V"
        case .ctrlShiftV:
            return "⌃⇧V"
        case .cmdShiftV:
            return "⌘⇧V"
        }
    }

    var keyCode: UInt32 {
        UInt32(kVK_ANSI_V)
    }

    var carbonModifiers: UInt32 {
        switch self {
        case .ctrlV:
            return UInt32(controlKey)
        case .ctrlShiftV:
            return UInt32(controlKey | shiftKey)
        case .cmdShiftV:
            return UInt32(cmdKey | shiftKey)
        }
    }
}

enum HashHelper {
    static func sha256(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func sha256(_ string: String) -> String {
        sha256(Data(string.utf8))
    }
}
