import AppKit
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct MockPasteboard: PasteboardReadable {
    var availableTypes: [NSPasteboard.PasteboardType]
    var strings: [NSPasteboard.PasteboardType: String] = [:]
    var datas: [NSPasteboard.PasteboardType: Data] = [:]
    var fileURLs: [URL] = []

    func readFileURLs() -> [URL] { fileURLs }
    func readString(forType type: NSPasteboard.PasteboardType) -> String? { strings[type] }
    func readData(forType type: NSPasteboard.PasteboardType) -> Data? { datas[type] }
}

final class FakeSystemPasteboard: SystemPasteboardControlling {
    private(set) var changeCount: Int = 1
    var availableTypes: [NSPasteboard.PasteboardType] = []
    var strings: [NSPasteboard.PasteboardType: String] = [:]
    var datas: [NSPasteboard.PasteboardType: Data] = [:]
    var fileURLs: [URL] = []

    private(set) var stringReadCount: Int = 0
    private(set) var dataReadCount: Int = 0
    private(set) var clearContentsCount: Int = 0

    func resetCounters() {
        stringReadCount = 0
        dataReadCount = 0
        clearContentsCount = 0
    }

    func simulateExternalCopy(
        types: [NSPasteboard.PasteboardType],
        strings: [NSPasteboard.PasteboardType: String] = [:],
        datas: [NSPasteboard.PasteboardType: Data] = [:],
        fileURLs: [URL] = []
    ) {
        self.availableTypes = types
        self.strings = strings
        self.datas = datas
        self.fileURLs = fileURLs
        self.changeCount += 1
    }

    func readFileURLs() -> [URL] { fileURLs }

    func readString(forType type: NSPasteboard.PasteboardType) -> String? {
        stringReadCount += 1
        return strings[type]
    }

    func readData(forType type: NSPasteboard.PasteboardType) -> Data? {
        dataReadCount += 1
        return datas[type]
    }

    @discardableResult
    func clearContents() -> Int {
        clearContentsCount += 1
        availableTypes.removeAll()
        strings.removeAll()
        datas.removeAll()
        fileURLs.removeAll()
        changeCount += 1
        return changeCount
    }

    @discardableResult
    func setString(_ string: String, forType dataType: NSPasteboard.PasteboardType) -> Bool {
        if !availableTypes.contains(dataType) {
            availableTypes.append(dataType)
        }
        strings[dataType] = string
        return true
    }

    @discardableResult
    func setData(_ data: Data?, forType dataType: NSPasteboard.PasteboardType) -> Bool {
        if let data {
            if !availableTypes.contains(dataType) {
                availableTypes.append(dataType)
            }
            datas[dataType] = data
        } else {
            datas.removeValue(forKey: dataType)
        }
        return true
    }

    @discardableResult
    func writeObjects(_ objects: [NSPasteboardWriting]) -> Bool {
        let urls = objects.compactMap { $0 as? URL }
        fileURLs = urls
        if !urls.isEmpty && !availableTypes.contains(.fileURL) {
            availableTypes.append(.fileURL)
        }
        return true
    }
}

final class MockKeychainProvider: KeychainKeyProviding {
    var storage: [String: Data] = [:]
    var forcedReadStatus: OSStatus? = nil
    var forcedSaveStatus: OSStatus? = nil
    private(set) var saveCallCount: Int = 0
    private(set) var deleteCallCount: Int = 0

    private func compositeKey(service: String, account: String) -> String {
        "\(service)::\(account)"
    }

    func readKey(service: String, account: String) -> (status: OSStatus, data: Data?) {
        if let forced = forcedReadStatus {
            return (forced, nil)
        }
        if let data = storage[compositeKey(service: service, account: account)] {
            return (errSecSuccess, data)
        }
        return (errSecItemNotFound, nil)
    }

    func saveKey(_ data: Data, service: String, account: String) -> OSStatus {
        saveCallCount += 1
        if let forced = forcedSaveStatus {
            return forced
        }
        let k = compositeKey(service: service, account: account)
        if storage[k] != nil {
            return errSecDuplicateItem
        }
        storage[k] = data
        return errSecSuccess
    }

    func deleteKey(service: String, account: String) -> OSStatus {
        deleteCallCount += 1
        storage.removeValue(forKey: compositeKey(service: service, account: account))
        return errSecSuccess
    }
}

@main
struct TestRunner {
    static var passedChecks = 0

    static func assertTrue(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            fputs("FAIL: \(message)\n", stderr)
            exit(1)
        }
        passedChecks += 1
    }

    static func makeTinyPNG(width: Int = 40, height: Int = 30, color: NSColor = .systemBlue) -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])!
    }

    static func makeOpaqueJPEG(width: Int, height: Int, orientation: Int = 1) -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.systemOrange.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()

        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil),
              let cg = rep.cgImage else {
            fputs("FAIL: Could not create test JPEG\n", stderr)
            exit(1)
        }
        let props: [CFString: Any] = [
            kCGImagePropertyOrientation: orientation,
            kCGImageDestinationLossyCompressionQuality: 0.9
        ]
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        CGImageDestinationFinalize(dest)
        return out as Data
    }

    static func makeRetina2xTIFF(pixelWidth: Int, pixelHeight: Int) -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWidth,
            pixelsHigh: pixelHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        rep.size = NSSize(width: CGFloat(pixelWidth) / 2.0, height: CGFloat(pixelHeight) / 2.0) // 144 DPI Retina 2x
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.systemTeal.setFill()
        NSRect(x: 0, y: 0, width: rep.size.width, height: rep.size.height).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.tiffRepresentation!
    }

    static func makeFakeBombPNGHeader(width: UInt32, height: UInt32) -> Data {
        var data = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        var lenBE = UInt32(13).bigEndian
        data.append(Data(bytes: &lenBE, count: 4))
        var ihdr = Data("IHDR".utf8)
        var wBE = width.bigEndian
        var hBE = height.bigEndian
        ihdr.append(Data(bytes: &wBE, count: 4))
        ihdr.append(Data(bytes: &hBE, count: 4))
        ihdr.append(contentsOf: [8, 6, 0, 0, 0])
        data.append(ihdr)
        data.append(contentsOf: [0, 0, 0, 0])
        return data
    }

    /// 240-byte PDF bomb declaring a 1e20 x 1e20 MediaBox (would crash Int(bounds.width * 2) with SIGTRAP if unguarded!).
    static func makePDFBombData(mediaBox: String = "0 0 100000000000000000000 100000000000000000000") -> Data {
        let pdf = """
        %PDF-1.4
        1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj
        2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj
        3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [\(mediaBox)] >> endobj
        xref
        0 4
        0000000000 65535 f 
        trailer << /Root 1 0 R /Size 4 >>
        startxref
        170
        %%EOF
        """
        return Data(pdf.utf8)
    }

    static func makeValidSmallPDF() -> Data {
        let out = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: 120, height: 80)
        guard let consumer = CGDataConsumer(data: out as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            fputs("FAIL: Could not create test PDF\n", stderr)
            exit(1)
        }
        ctx.beginPDFPage(nil)
        ctx.setFillColor(NSColor.systemIndigo.cgColor)
        ctx.fill(CGRect(x: 10, y: 10, width: 100, height: 60))
        ctx.endPDFPage()
        ctx.closePDF()
        return out as Data
    }

    static func makeFastSolidJPEG(width: Int, height: Int) -> Data {
        let bytesPerRow = width * 4
        let raw = Data(repeating: 0x7F, count: bytesPerRow * height)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: raw as CFData),
              let cg = CGImage(
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: bytesPerRow,
                  space: colorSpace,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              ) else {
            fputs("FAIL: Could not build 8K test CGImage\n", stderr)
            exit(1)
        }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else {
            fputs("FAIL: Could not create 8K JPEG destination\n", stderr)
            exit(1)
        }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.75] as CFDictionary)
        CGImageDestinationFinalize(dest)
        return out as Data
    }

    static func makeTextPNG(_ text: String, width: Int = 640, height: Int = 160, fontSize: CGFloat = 46) -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: fontSize),
            .foregroundColor: NSColor.black
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let sz = attrStr.size()
        let drawPoint = NSPoint(
            x: max(20, (CGFloat(width) - sz.width) / 2.0),
            y: max(20, (CGFloat(height) - sz.height) / 2.0)
        )
        attrStr.draw(at: drawPoint)
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])!
    }

    static func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        return condition()
    }

    // ============================================================
    // Regression Suite for Stage 1 Blockers: NV-1, NV-2, NV-3, NV-4, NV-6, NV-7
    // ============================================================

    static func testNV1_ClearUnpinnedAndGiantTextNoFreeze(testKey: SymmetricKey) -> Double {
        let dir = URL(fileURLWithPath: "/tmp/cliphistory_nv1_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fakeNow = Date(timeIntervalSince1970: 1_800_100_000)
        let fakePB = FakeSystemPasteboard()
        let seedStore = ClipboardStore(
            customDirectory: dir,
            overrideKey: testKey,
            pasteboard: fakePB,
            nowProvider: { fakeNow }
        )

        let chunk = String(repeating: "Contract clause 2026 item details. ", count: 5_000) // ~175 KB
        for i in 0..<300 {
            seedStore.insertText("DOC-\(i) " + chunk, sourceAppName: "Pages", date: fakeNow.addingTimeInterval(Double(i)))
        }
        let giant4_5MB = String(repeating: "A", count: 4_500_000)
        seedStore.insertText(giant4_5MB, sourceAppName: "TextEdit", date: fakeNow.addingTimeInterval(400))
        seedStore.flushStorageSync()

        // Simulate app restart (lastCapturedHash == nil) with 4.5 MB text still on system pasteboard!
        fakePB.simulateExternalCopy(types: [.string], strings: [.string: giant4_5MB])
        fakePB.resetCounters()

        let restartedStore = ClipboardStore(
            customDirectory: dir,
            overrideKey: testKey,
            pasteboard: fakePB,
            nowProvider: { fakeNow.addingTimeInterval(500) }
        )
        assertTrue(restartedStore.items.count == 300, "NV-1 setup must reload 300 items")

        let tStart = CFAbsoluteTimeGetCurrent()
        restartedStore.clearUnpinned()
        let clearMs = (CFAbsoluteTimeGetCurrent() - tStart) * 1000.0

        assertTrue(restartedStore.items.isEmpty, "NV-1 clearUnpinned must clear all unpinned items")
        assertTrue(fakePB.stringReadCount == 1, "NV-1 clearUnpinned must read system pasteboard AT MOST ONCE (not 300 times!), got \(fakePB.stringReadCount)")
        assertTrue(fakePB.clearContentsCount == 1, "NV-1 clearUnpinned must clear matched 4.5 MB live pasteboard content")
        assertTrue(clearMs < 250.0, "NV-1 clearUnpinned on 300 items with 4.5 MB pasteboard must not freeze UI, took \(String(format: "%.1f", clearMs))ms")

        // Giant 12 MB CRLF + NFD text capture must offload off main thread cleanly (< 50 ms on main thread)
        let nfdLine = "Cafe\u{0301} договор строка\r\n"
        let giant12MB = String(repeating: nfdLine, count: 350_000) // ~12 MB UTF-8
        let giantPB = MockPasteboard(availableTypes: [.string], strings: [.string: giant12MB])
        let tGiantStart = CFAbsoluteTimeGetCurrent()
        restartedStore.captureFromPasteboard(giantPB, sourceAppName: "Notes", sourceBundleID: "com.apple.Notes")
        let giantMainMs = (CFAbsoluteTimeGetCurrent() - tGiantStart) * 1000.0
        assertTrue(giantMainMs < 50.0, "NV-1 capturing 12 MB CRLF+NFD text must return off main thread in <50ms, took \(String(format: "%.1f", giantMainMs))ms")

        let arrived = waitUntil(timeout: 5.0) { restartedStore.items.count == 1 }
        assertTrue(arrived, "NV-1 async 12 MB text must finish committing in background")
        assertTrue(restartedStore.items[0].isTruncated, "NV-1 12 MB text must be marked truncated at 5 MB cap")
        return clearMs
    }

    static func testNV2_QuickLookLargeTextAnd8KImageDownsampling(testKey: SymmetricKey) -> Double {
        let dir = URL(fileURLWithPath: "/tmp/cliphistory_nv2_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fakeNow = Date(timeIntervalSince1970: 1_800_200_000)
        let store = ClipboardStore(
            customDirectory: dir,
            overrideKey: testKey,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )

        // 2a. 5 MB text Quick Look preview must cap at 50,000 chars asynchronously without blocking
        let fiveMBText = String(repeating: "0123456789abcdefghij", count: 250_000) // 5,000,000 chars
        store.insertText(fiveMBText, sourceAppName: "BBEdit", date: fakeNow)
        store.flushStorageSync()
        let bigTextItem = store.items[0]

        var textPayload: QuickLookTextPayload? = nil
        let tTextStart = CFAbsoluteTimeGetCurrent()
        store.loadQuickLookTextAsync(for: bigTextItem, maxChars: 50_000) { payload in
            textPayload = payload
        }
        let mainReturnMs = (CFAbsoluteTimeGetCurrent() - tTextStart) * 1000.0
        assertTrue(mainReturnMs < 20.0, "NV-2 loadQuickLookTextAsync must not block main thread, took \(String(format: "%.1f", mainReturnMs))ms")
        assertTrue(waitUntil(timeout: 3.0) { textPayload != nil }, "NV-2 Quick Look 5 MB text must load asynchronously")
        assertTrue(textPayload!.text.count == 50_000, "NV-2 Quick Look text must cap at 50,000 chars, got \(textPayload!.text.count)")
        assertTrue(textPayload!.wasPreviewCapped && textPayload!.totalChars == 5_000_000, "NV-2 Quick Look must report capped status and total char count")

        // 2b. 8K image (7680x4320) Quick Look MUST downsample via ImageIO to <= 1200 px (not decode full 8K raster!)
        let jpeg8K = makeFastSolidJPEG(width: 7680, height: 4320)
        let pb8K = MockPasteboard(
            availableTypes: [NSPasteboard.PasteboardType("public.jpeg")],
            datas: [NSPasteboard.PasteboardType("public.jpeg"): jpeg8K]
        )
        store.captureFromPasteboard(pb8K, sourceAppName: "Preview", sourceBundleID: "com.apple.Preview")
        assertTrue(waitUntil(timeout: 5.0) { store.items.contains(where: { $0.kind == .image }) }, "NV-2 8K JPEG must be captured")
        store.flushStorageSync()

        let image8KItem = store.items.first(where: { $0.kind == .image })!
        assertTrue(image8KItem.imageWidth == 7680 && image8KItem.imageHeight == 4320, "NV-2 stored metadata must reflect 8K dimensions")

        var qlImage: NSImage? = nil
        var qlDone = false
        let tImgStart = CFAbsoluteTimeGetCurrent()
        store.loadQuickLookImageAsync(for: image8KItem, maxPixelSize: 1200) { img in
            qlImage = img
            qlDone = true
        }
        assertTrue(waitUntil(timeout: 3.0) { qlDone }, "NV-2 Quick Look 8K image must load asynchronously")
        let qlImgMs = (CFAbsoluteTimeGetCurrent() - tImgStart) * 1000.0
        assertTrue(qlImage != nil, "NV-2 Quick Look 8K image must decode downsampled preview")
        if let cg = qlImage?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            assertTrue(max(cg.width, cg.height) <= 1200, "NV-2 Quick Look 8K image MUST downsample to <=1200px, got \(cg.width)x\(cg.height)")
            assertTrue(cg.width == 1200 && cg.height == 675, "NV-2 8K 16:9 image should downsample to 1200x675, got \(cg.width)x\(cg.height)")
        } else {
            assertTrue(false, "NV-2 Quick Look preview must produce a valid CGImage")
        }
        return qlImgMs
    }

    static func testNV3_PDFBombProtection(testKey: SymmetricKey) {
        let dir = URL(fileURLWithPath: "/tmp/cliphistory_nv3_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // 3a. 240-byte PDF bomb with 1e20 x 1e20 MediaBox
        let bomb1e20 = makePDFBombData(mediaBox: "0 0 100000000000000000000 100000000000000000000")
        assertTrue(ClipboardStore.safeRenderPDF(bomb1e20) == nil, "NV-3 1e20x1e20 PDF bomb must return nil without SIGTRAP")

        // 3b. PDF bomb with 1e308 x 1e308 MediaBox (overflows Double * 2.0 to +inf)
        let bombInf = makePDFBombData(mediaBox: "0 0 1e308 1e308")
        assertTrue(ClipboardStore.safeRenderPDF(bombInf) == nil, "NV-3 1e308x1e308 PDF bomb must return nil without SIGTRAP")

        // 3c. Degenerate zero-size, oversized (20000pt), and negative-giant PDF bombs
        let zeroPDF = makePDFBombData(mediaBox: "0 0 0 0")
        let zeroWidthPDF = makePDFBombData(mediaBox: "0 0 0 500")
        let oversizedPDF = makePDFBombData(mediaBox: "0 0 20000 20000")
        let negGiantPDF = makePDFBombData(mediaBox: "0 0 -100000000000000000000 -100000000000000000000")
        assertTrue(ClipboardStore.safeRenderPDF(zeroPDF) == nil, "NV-3 zero-size PDF must return nil")
        assertTrue(ClipboardStore.safeRenderPDF(zeroWidthPDF) == nil, "NV-3 zero-width PDF must return nil")
        assertTrue(ClipboardStore.safeRenderPDF(oversizedPDF) == nil, "NV-3 >16384pt PDF must return nil")
        assertTrue(ClipboardStore.safeRenderPDF(negGiantPDF) == nil, "NV-3 negative-giant PDF bomb must return nil")

        // 3d. Empty, garbage, and oversized PDFs
        assertTrue(ClipboardStore.safeRenderPDF(Data()) == nil, "NV-3 empty PDF data must return nil")
        assertTrue(ClipboardStore.safeRenderPDF(Data("not-a-pdf".utf8)) == nil, "NV-3 garbage PDF data must return nil")
        assertTrue(ClipboardStore.safeRenderPDF(makeValidSmallPDF(), maxInputBytes: 10) == nil, "NV-3 oversized PDF must respect maxInputBytes")

        // 3e. Positive test: valid small PDF renders cleanly to PNG
        let validPNG = ClipboardStore.safeRenderPDF(makeValidSmallPDF())
        assertTrue(validPNG != nil && validPNG!.count > 50, "NV-3 valid PDF must still render to PNG")

        // 3f. End-to-end captureFromPasteboard with PDF bomb must not crash and must insert 0 items
        let store = ClipboardStore(customDirectory: dir, overrideKey: testKey, disableSystemPasteboardAccess: true)
        let bombPB = MockPasteboard(availableTypes: [.pdf], datas: [.pdf: bomb1e20])
        store.captureFromPasteboard(bombPB, sourceAppName: "Preview", sourceBundleID: "com.apple.Preview")
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        assertTrue(store.items.isEmpty, "NV-3 PDF bomb pasted via pasteboard must never crash or store an item")
    }

    static func testNV4_KeychainDenialAndBackupProtection() {
        let dir = URL(fileURLWithPath: "/tmp/cliphistory_nv4_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fakeNow = Date(timeIntervalSince1970: 1_800_400_000)
        let mockKC = MockKeychainProvider()

        // 4a. Fresh install creates key in Keychain and saves pinned item + second item (creating metadata.prev.enc)
        let store1 = ClipboardStore(
            customDirectory: dir,
            keychainProvider: mockKC,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )
        assertTrue(!store1.isKeychainLocked, "NV-4 fresh Keychain store must unlock")
        store1.insertText("PINNED_CRITICAL_DATA_NV4", sourceAppName: "Notes", date: fakeNow)
        store1.togglePin(store1.items[0])
        store1.flushStorageSync()
        store1.insertText("Second note for backup rotation", sourceAppName: "Notes", date: fakeNow.addingTimeInterval(5))
        store1.flushStorageSync()

        let metaURL = dir.appendingPathComponent("metadata.enc")
        let prevURL = dir.appendingPathComponent("metadata.prev.enc")
        let localKeyURL = dir.appendingPathComponent(".local_key")
        assertTrue(FileManager.default.fileExists(atPath: metaURL.path), "NV-4 metadata.enc must exist")
        assertTrue(FileManager.default.fileExists(atPath: prevURL.path), "NV-4 metadata.prev.enc must exist")

        // 4b. Keychain access denied (errSecAuthFailed / errSecUserCanceled / errSecInteractionNotAllowed) -> MUST lock, NO .local_key, NO wipe!
        for deniedStatus in [errSecAuthFailed, errSecUserCanceled, errSecInteractionNotAllowed] {
            mockKC.forcedReadStatus = deniedStatus
            let locked = ClipboardStore(
                customDirectory: dir,
                keychainProvider: mockKC,
                disableSystemPasteboardAccess: true,
                nowProvider: { fakeNow }
            )
            assertTrue(locked.isKeychainLocked, "NV-4 Keychain status \(deniedStatus) MUST lock store")
            assertTrue(!FileManager.default.fileExists(atPath: localKeyURL.path), "NV-4 Keychain denial MUST NEVER create .local_key")
            locked.insertText("Should be ignored while locked", sourceAppName: "Notes", date: fakeNow)
            locked.flushStorageSync()
        }

        // 4c. Keychain unavailable (errSecNotAvailable) when existing encrypted DB has no .local_key -> MUST lock!
        mockKC.forcedReadStatus = errSecNotAvailable
        let unavailableLocked = ClipboardStore(
            customDirectory: dir,
            keychainProvider: mockKC,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )
        assertTrue(unavailableLocked.isKeychainLocked, "NV-4 Keychain unavailable on existing DB without .local_key MUST lock")
        assertTrue(!FileManager.default.fileExists(atPath: localKeyURL.path), "NV-4 must not invent .local_key on existing DB")

        // 4d. Key missing (errSecItemNotFound) while existing encrypted DB is on disk -> MUST lock, NOT generate a new key!
        let emptyKC = MockKeychainProvider()
        let missingKeyLocked = ClipboardStore(
            customDirectory: dir,
            keychainProvider: emptyKC,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )
        assertTrue(missingKeyLocked.isKeychainLocked, "NV-4 missing Keychain key for existing DB MUST lock")
        assertTrue(emptyKC.saveCallCount == 0, "NV-4 must NOT create a new key when encrypted metadata already exists")

        // 4e. Transient lock -> retryKeychainUnlock() once Keychain becomes available restores pinned history!
        mockKC.forcedReadStatus = errSecInteractionNotAllowed
        let transientStore = ClipboardStore(
            customDirectory: dir,
            keychainProvider: mockKC,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )
        assertTrue(transientStore.isKeychainLocked, "NV-4 store starts locked during transient Keychain lock")
        mockKC.forcedReadStatus = nil
        transientStore.retryKeychainUnlock()
        assertTrue(!transientStore.isKeychainLocked, "NV-4 retryKeychainUnlock must unlock when Keychain recovers")
        assertTrue(transientStore.items.contains(where: { $0.isPinned && $0.inlineText == "PINNED_CRITICAL_DATA_NV4" }), "NV-4 pinned item must survive transient Keychain lock")

        // 4f. Corrupt metadata.enc keeping magic header "CLPH01" -> recovers from metadata.prev.enc AND keeps metadata.prev.enc healthy!
        var corruptedWithMagic = Data("CLPH01".utf8)
        corruptedWithMagic.append(Data(repeating: 0xEE, count: 64))
        try! corruptedWithMagic.write(to: metaURL)

        let recovered = ClipboardStore(
            customDirectory: dir,
            keychainProvider: mockKC,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )
        assertTrue(recovered.items.contains(where: { $0.isPinned && $0.inlineText == "PINNED_CRITICAL_DATA_NV4" }), "NV-4 pinned item must recover from metadata.prev.enc")
        recovered.flushStorageSync()

        let verifyCrypto = CryptoStorage(baseDirectory: dir, keychainProvider: mockKC)
        assertTrue((try? verifyCrypto.readDecrypted(from: prevURL)) != nil, "NV-4 healthy metadata.prev.enc MUST NOT be overwritten by corrupted metadata.enc")

        // 4g. Missing metadata.enc while metadata.prev.enc is healthy -> still recovers pinned item!
        try! FileManager.default.removeItem(at: metaURL)
        let recoveredFromPrevOnly = ClipboardStore(
            customDirectory: dir,
            keychainProvider: mockKC,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )
        assertTrue(recoveredFromPrevOnly.items.contains(where: { $0.isPinned && $0.inlineText == "PINNED_CRITICAL_DATA_NV4" }), "NV-4 missing metadata.enc must recover from metadata.prev.enc")

        // 4h. Stage 2 migration readiness: migrating key from legacy service to new service preserves full history!
        let newService = "com.example.clipboard.encryption.stage2test"
        let migratedStore = ClipboardStore(
            customDirectory: dir,
            keychainProvider: mockKC,
            keychainService: newService,
            legacyKeychainService: CryptoStorage.keychainService,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )
        assertTrue(!migratedStore.isKeychainLocked, "NV-4 Stage 2 key migration must succeed without locking")
        assertTrue(migratedStore.items.contains(where: { $0.isPinned && $0.inlineText == "PINNED_CRITICAL_DATA_NV4" }), "NV-4 Stage 2 key migration must preserve pinned items")
        assertTrue(mockKC.readKey(service: newService, account: CryptoStorage.keychainAccount).status == errSecSuccess, "NV-4 migrated key must be stored under new service")
        assertTrue(mockKC.readKey(service: CryptoStorage.keychainService, account: CryptoStorage.keychainAccount).status == errSecItemNotFound, "NV-4 legacy key must be cleaned up after successful migration")
    }

    static func testNV6_SystemPasteboardCleanupAndZeroSecretResidue(testKey: SymmetricKey) {
        let dir = URL(fileURLWithPath: "/tmp/cliphistory_nv6_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        var fakeNow = Date(timeIntervalSince1970: 1_800_600_000)
        let activeApp: (name: String?, bundleID: String?) = ("Notes", "com.apple.Notes")
        let fakePB = FakeSystemPasteboard()

        let store = ClipboardStore(
            customDirectory: dir,
            overrideKey: testKey,
            pasteboard: fakePB,
            frontmostAppProvider: { activeApp },
            nowProvider: { fakeNow }
        )

        // 6a. Copy normal note -> copy blocked secret (skipped by PrivacyFilter) -> delete old note -> MUST NOT wipe live secret from pasteboard!
        fakePB.simulateExternalCopy(types: [.string], strings: [.string: "Old regular note A"])
        store.checkPasteboard()
        assertTrue(store.items.count == 1, "NV-6 regular note must be captured")
        let oldNote = store.items[0]

        let liveSecret = "sk-ant-api03-livepasswordtoken1234567890abcd"
        fakePB.simulateExternalCopy(types: [.string], strings: [.string: liveSecret])
        store.checkPasteboard()
        assertTrue(store.items.count == 1, "NV-6 blocked secret must not be captured")

        fakePB.resetCounters()
        store.deleteItem(oldNote, allowUndo: false)
        assertTrue(fakePB.clearContentsCount == 0, "NV-6 deleting old note MUST NOT wipe currently copied skipped secret from system pasteboard")
        assertTrue(fakePB.strings[.string] == liveSecret, "NV-6 live secret must remain intact on system pasteboard")

        // 6b. Concealed password manager item on live pasteboard must NEVER be cleared when deleting an older item
        fakePB.simulateExternalCopy(types: [.string], strings: [.string: "Second note B"])
        store.checkPasteboard()
        let noteB = store.items[0]
        fakePB.simulateExternalCopy(
            types: [NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"), .string],
            strings: [.string: "SuperSecretPassword!"]
        )
        store.checkPasteboard()
        fakePB.resetCounters()
        store.deleteItem(noteB, allowUndo: false)
        assertTrue(fakePB.clearContentsCount == 0, "NV-6 concealed password on pasteboard must never be cleared")

        // 6c. Passport photo (TIFF/JPEG) still on pasteboard AFTER app restart -> deleting it MUST clear system pasteboard!
        let passportTIFF = makeRetina2xTIFF(pixelWidth: 80, pixelHeight: 60)
        fakePB.simulateExternalCopy(types: [.tiff], datas: [.tiff: passportTIFF])
        store.checkPasteboard()
        assertTrue(waitUntil(timeout: 3.0) { store.items.contains(where: { $0.kind == .image }) }, "NV-6 TIFF passport image must be captured")
        store.flushStorageSync()

        // Simulate app restart (brand new ClipboardStore with lastCapturedHash == nil, same TIFF still in FakeSystemPasteboard)
        let restarted = ClipboardStore(
            customDirectory: dir,
            overrideKey: testKey,
            pasteboard: fakePB,
            frontmostAppProvider: { activeApp },
            nowProvider: { fakeNow }
        )
        let imgItem = restarted.items.first(where: { $0.kind == .image })!
        fakePB.resetCounters()
        restarted.deleteItem(imgItem, allowUndo: false)
        assertTrue(fakePB.clearContentsCount == 1 && fakePB.availableTypes.isEmpty, "NV-6 deleting passport TIFF image after app restart MUST clear system pasteboard")

        // 6d. Deleted secret & expired 2FA code MUST leave ZERO residue in metadata.enc AND metadata.prev.enc!
        restarted.insertText("KeepMeNote1", sourceAppName: "Notes", date: fakeNow)
        restarted.flushStorageSync()
        restarted.insertText("SensitiveDeleteMe999", sourceAppName: "Notes", date: fakeNow)
        restarted.flushStorageSync()
        let sensitive = restarted.items.first(where: { $0.inlineText == "SensitiveDeleteMe999" })!
        restarted.deleteItem(sensitive, allowUndo: false)
        restarted.flushStorageSync()

        let verifyCrypto = CryptoStorage(baseDirectory: dir, overrideKey: testKey)
        let metaAfterDel = (try? verifyCrypto.readDecrypted(from: dir.appendingPathComponent("metadata.enc"))) ?? Data()
        let prevAfterDel = (try? verifyCrypto.readDecrypted(from: dir.appendingPathComponent("metadata.prev.enc"))) ?? Data()
        assertTrue(metaAfterDel.range(of: Data("SensitiveDeleteMe999".utf8)) == nil, "NV-6 deleted item must not exist in metadata.enc")
        assertTrue(prevAfterDel.range(of: Data("SensitiveDeleteMe999".utf8)) == nil, "NV-6 deleted item must not exist in metadata.prev.enc")

        // Expired 60s 2FA OTP code must ALSO be purged from metadata.prev.enc!
        restarted.insertText("739204", sourceAppName: "Messages", date: fakeNow)
        restarted.flushStorageSync()
        fakeNow = fakeNow.addingTimeInterval(65)
        restarted.pruneExpiredAndExcess(saveIfChanged: true)
        restarted.flushStorageSync()
        let prevAfterOTP = (try? verifyCrypto.readDecrypted(from: dir.appendingPathComponent("metadata.prev.enc"))) ?? Data()
        assertTrue(prevAfterOTP.range(of: Data("739204".utf8)) == nil, "NV-6 expired 2FA code must be purged from metadata.prev.enc")

        // clearUnpinned() must also purge all unpinned secrets from metadata.prev.enc
        restarted.insertText("ClearMeSecret888", sourceAppName: "Notes", date: fakeNow)
        restarted.flushStorageSync()
        restarted.clearUnpinned()
        restarted.flushStorageSync()
        let prevAfterClear = (try? verifyCrypto.readDecrypted(from: dir.appendingPathComponent("metadata.prev.enc"))) ?? Data()
        assertTrue(prevAfterClear.range(of: Data("ClearMeSecret888".utf8)) == nil, "NV-6 clearUnpinned must purge secrets from metadata.prev.enc")

        // 6e. copyItemToSystemPasteboard writes to injected FakeSystemPasteboard with internalMarkerType
        restarted.insertText("CopyBackItem", sourceAppName: "Notes", date: fakeNow)
        let copyItem = restarted.items[0]
        assertTrue(restarted.copyItemToSystemPasteboard(copyItem), "NV-6 copyItemToSystemPasteboard must succeed on FakeSystemPasteboard")
        assertTrue(fakePB.strings[.string] == "CopyBackItem", "NV-6 FakeSystemPasteboard must receive copied text")
        assertTrue(fakePB.availableTypes.contains(PrivacyFilter.internalMarkerType), "NV-6 FakeSystemPasteboard must receive internal marker")
    }

    static func testNV7_PrivacyFilterAllCasesAndGraceWindow(testKey: SymmetricKey) {
        let dir = URL(fileURLWithPath: "/tmp/cliphistory_nv7_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // 7a. All required secret patterns MUST be blocked
        let blockedSamples: [(String, String)] = [
            ("PGP Private Key", "-----BEGIN PGP PRIVATE KEY BLOCK-----\nlQOYBG...\n-----END PGP PRIVATE KEY BLOCK-----"),
            ("SSH Private Key", "-----BEGIN OPENSSH PRIVATE KEY-----\nb3BlbnNzaC...\n-----END OPENSSH PRIVATE KEY-----"),
            ("RSA Private Key", "-----BEGIN RSA PRIVATE KEY-----\nMIIEpAIBAAK...\n-----END RSA PRIVATE KEY-----"),
            ("Visa", "4242 4242 4242 4242"),
            ("Visa NBSP", "4242\u{00A0}4242\u{00A0}4242\u{00A0}4242"),
            ("Visa Narrow NBSP", "4242\u{202F}4242\u{202F}4242\u{202F}4242"),
            ("Visa Thin Space", "4242\u{2009}4242\u{2009}4242\u{2009}4242"),
            ("Maestro 5018", "5018 0000 0000 0009"),
            ("Maestro 6759 19-digit", "6759 0000 0000 0000 005"),
            ("JCB 3528", "3528 0000 0000 0007"),
            ("Uzcard 8600", "8600 0000 0000 0007"),
            ("Humo 9860", "9860 0000 0000 0000"),
            ("Anthropic sk-ant-", "sk-ant-api03-abcdefghijklmnopqrstuvwxyz123456"),
            ("OpenAI sk-proj-", "sk-proj-abcdefghijklmnopqrstuvwxyz123456"),
            ("Telegram Bot 9-digit", "123456789:ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghi"),
            ("Telegram Bot 10-digit", "7123456789:AAHdqTcvCH1vGWJxfSeofSAs0K5PALDsaw"),
            ("Env Prefixed Key", "OPENAI_API_KEY=super_secret_token_99887766"),
            ("Env Bare API_KEY", "API_KEY=super_secret_token_99887766"),
            ("Env Bare PASSWORD", "PASSWORD=my_prod_password_2026"),
            ("Env Password With Dollar Inside", "DB_PASSWORD=my$uper$ecret2026"),
            ("Env Quoted Password With Dollar Inside", "export API_KEY=\"tok$en_value_12345\""),
            ("Env Export", "export DB_PASSWORD=\"my_prod_password_2026\""),
            ("Env Multi-line", "APP_ENV=production\nDB_HOST=127.0.0.1\nBOT_TOKEN=secret_token_value_12345"),
            ("GitHub PAT", "ghp_1234567890abcdefghijklmnop123456"),
            ("AWS Key", "AKIAIOSFODNN7EXAMPLE")
        ]
        for (label, sample) in blockedSamples {
            assertTrue(PrivacyFilter.containsBlockedSecret(sample), "NV-7 secret '\(label)' MUST be blocked")
        }

        // 7b. Negative checks: normal non-secret strings MUST NOT be falsely blocked
        let allowedSamples: [(String, String)] = [
            ("PGP Public Key", "-----BEGIN PGP PUBLIC KEY BLOCK-----\nabc\n-----END PGP PUBLIC KEY BLOCK-----"),
            ("Bad Luhn Number", "4242 4242 4242 4241"),
            ("Non-secret Env", "APP_ENV=production\nPORT=8080"),
            ("Normal Russian Text", "Встреча завтра в 14:30, договор № 2026-15"),
            ("Template Placeholder", "OPENAI_API_KEY=$MY_KEY_VAR"),
            ("Quoted Template Placeholder", "DB_PASSWORD=\"$DB_PASS_ENV\""),
            ("Quoted Braced Template Placeholder", "API_KEY=\"${MY_KEY}\"")
        ]
        for (label, sample) in allowedSamples {
            assertTrue(!PrivacyFilter.containsBlockedSecret(sample), "NV-7 non-secret '\(label)' MUST NOT be blocked")
        }

        // 7c. App Store & direct versions of Proton Pass, Enpass, 1Password, Bitwarden, Apple Passwords
        let ignoredApps = [
            "me.proton.pass.macos",
            "me.proton.pass.electron",
            "me.proton.pass.mac",
            "ch.protonmail.pass.macos",
            "in.sinew.Enpass-Desktop",
            "in.sinew.Enpass-Desktop-Website",
            "com.enpass.Enpass",
            "com.1password.1password-mas",
            "com.bitwarden.desktop.mas",
            "com.apple.Passwords"
        ]
        for bid in ignoredApps {
            assertTrue(PrivacyFilter.shouldIgnoreSourceApp(bundleIdentifier: bid), "NV-7 password manager '\(bid)' MUST be ignored")
        }

        // 7d. 1.5s grace window after closing/deactivating a password manager!
        var fakeNow = Date(timeIntervalSince1970: 1_800_700_000)
        let activeApp: (name: String?, bundleID: String?) = ("Safari", "com.apple.Safari")
        let fakePB = FakeSystemPasteboard()
        let store = ClipboardStore(
            customDirectory: dir,
            overrideKey: testKey,
            pasteboard: fakePB,
            frontmostAppProvider: { activeApp },
            nowProvider: { fakeNow }
        )

        // Password manager deactivates at t = 0
        store.noteExternalAppDeactivated(bundleIdentifier: "me.proton.pass.macos")

        // At t = 0.8s (within 1.5s grace window), copy must be IGNORED even though Safari is now frontmost
        fakeNow = fakeNow.addingTimeInterval(0.8)
        fakePB.simulateExternalCopy(types: [.string], strings: [.string: "PasswordCopiedRightBeforeClose"])
        store.checkPasteboard()
        assertTrue(store.items.isEmpty, "NV-7 copy within 1.5s after closing password manager MUST be ignored")

        // At t = 2.0s (after grace window), normal copy from Safari must be CAPTURED
        fakeNow = fakeNow.addingTimeInterval(1.2)
        fakePB.simulateExternalCopy(types: [.string], strings: [.string: "Normal text after grace window"])
        store.checkPasteboard()
        assertTrue(store.items.count == 1 && store.items[0].inlineText == "Normal text after grace window", "NV-7 normal copy after grace window MUST be captured")
    }

    // ============================================================
    // Feature Regression Suites (T-074 / DEC-026):
    // 1) PasteQueue (FIFO / LIFO / PrivacyFilter / delete cleanup)
    // 2) URLSanitizer (tracking removal, functional params, restore, default OFF)
    // 3) TextTransformer (all 9 Unicode transforms)
    // 4) LocalOCRService (on-device Vision OCR + blank/corrupt/secret guards)
    // ============================================================

    static func testV1_PasteQueue(testKey: SymmetricKey) {
        let dir = URL(fileURLWithPath: "/tmp/cliphistory_queue_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fakeNow = Date(timeIntervalSince1970: 1_800_800_000)
        let activeApp: (name: String?, bundleID: String?) = ("Notes", "com.apple.Notes")
        let fakePB = FakeSystemPasteboard()
        let store = ClipboardStore(
            customDirectory: dir,
            overrideKey: testKey,
            pasteboard: fakePB,
            frontmostAppProvider: { activeApp },
            nowProvider: { fakeNow }
        )

        assertTrue(!store.pasteQueue.isRecording && store.pasteQueue.isEmpty, "Queue must start idle and empty")
        assertTrue(store.pasteQueue.order == .fifo, "Queue must default to FIFO")

        // Recording OFF -> copy does NOT enqueue
        fakePB.simulateExternalCopy(types: [.string], strings: [.string: "NotQueuedItem"])
        store.checkPasteboard()
        assertTrue(store.items.count == 1 && store.pasteQueue.isEmpty, "Copy while recording is OFF must not enqueue")

        // Recording ON (FIFO) -> 3 normal items enqueued in order; secrets NEVER enqueued!
        store.pasteQueue.setRecording(true)
        fakePB.simulateExternalCopy(types: [.string], strings: [.string: "QueueFirst"])
        store.checkPasteboard()
        fakePB.simulateExternalCopy(types: [.string], strings: [.string: "4242 4242 4242 4242"]) // Visa secret!
        store.checkPasteboard()
        fakePB.simulateExternalCopy(types: [.string], strings: [.string: "sk-ant-api03-secretkeyneverqueue1234567890"])
        store.checkPasteboard()
        fakePB.simulateExternalCopy(types: [.string], strings: [.string: "QueueSecond"])
        store.checkPasteboard()
        fakePB.simulateExternalCopy(types: [.string], strings: [.string: "QueueThird"])
        store.checkPasteboard()

        assertTrue(store.pasteQueue.count == 3, "Only 3 allowed items should enter queue (secrets skipped), got \(store.pasteQueue.count)")
        let firstQueued = store.dequeueNextQueuedItem()
        let secondQueued = store.dequeueNextQueuedItem()
        let thirdQueued = store.dequeueNextQueuedItem()
        assertTrue(firstQueued?.inlineText == "QueueFirst", "FIFO #1 must be QueueFirst")
        assertTrue(secondQueued?.inlineText == "QueueSecond", "FIFO #2 must be QueueSecond")
        assertTrue(thirdQueued?.inlineText == "QueueThird", "FIFO #3 must be QueueThird")
        assertTrue(store.pasteQueue.isEmpty, "Queue must be empty after 3 dequeues")
        assertTrue(!store.pasteQueue.isRecording, "Recording indicator must auto-disable when queue empties")
        assertTrue(store.dequeueNextQueuedItem() == nil, "Dequeue on empty queue must return nil")

        // LIFO order test
        store.pasteQueue.setOrder(.lifo)
        store.pasteQueue.setRecording(true)
        store.insertText("LIFO-1", sourceAppName: "Notes", date: fakeNow)
        store.insertText("LIFO-2", sourceAppName: "Notes", date: fakeNow)
        store.insertText("LIFO-3", sourceAppName: "Notes", date: fakeNow)
        assertTrue(store.pasteQueue.count == 3, "LIFO queue should have 3 items")
        assertTrue(store.dequeueNextQueuedItem()?.inlineText == "LIFO-3", "LIFO #1 must be LIFO-3")
        assertTrue(store.dequeueNextQueuedItem()?.inlineText == "LIFO-2", "LIFO #2 must be LIFO-2")
        assertTrue(store.dequeueNextQueuedItem()?.inlineText == "LIFO-1", "LIFO #3 must be LIFO-1")
        assertTrue(!store.pasteQueue.isRecording, "LIFO recording must auto-disable when emptied")

        // Cleanup on deleteItem, clearUnpinned, and clearAll
        store.pasteQueue.setOrder(.fifo)
        store.pasteQueue.setRecording(true)
        store.insertText("KeepPinnedInQueue", sourceAppName: "Notes", date: fakeNow)
        let pinnedItem = store.items.first(where: { $0.inlineText == "KeepPinnedInQueue" })!
        store.togglePin(pinnedItem)
        store.insertText("DeleteMeFromQueue", sourceAppName: "Notes", date: fakeNow)
        let deleteItem = store.items.first(where: { $0.inlineText == "DeleteMeFromQueue" })!
        store.insertText("ClearUnpinnedFromQueue", sourceAppName: "Notes", date: fakeNow)
        assertTrue(store.pasteQueue.count == 3, "Queue should contain 3 items before cleanup")

        store.deleteItem(deleteItem, allowUndo: false)
        assertTrue(store.pasteQueue.count == 2 && !store.pasteQueue.contains(deleteItem.id), "deleteItem must purge item from pasteQueue")

        store.clearUnpinned()
        assertTrue(store.pasteQueue.count == 1 && store.pasteQueue.contains(pinnedItem.id), "clearUnpinned must purge unpinned items from pasteQueue")

        store.clearAll()
        assertTrue(store.items.isEmpty && store.pasteQueue.isEmpty && !store.pasteQueue.isRecording, "clearAll must empty store and pasteQueue")
    }

    static func testV1_URLSanitizer(testKey: SymmetricKey) {
        // Default OFF in AppSettingsModel (isolated UserDefaults suite so user prefs are untouched!)
        let suiteName = "test.nulva.clipboard.settings.\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: suiteName)!
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }
        let testSettings = AppSettingsModel(defaults: isolatedDefaults)
        assertTrue(testSettings.autoCleanTrackingURLs == false, "autoCleanTrackingURLs MUST default to false")

        // 1. Standard tracking parameters (utm_*, fbclid, gclid, etc.) + preserving functional params & #fragment
        let dirtyArticle = "https://example.com/news?id=42&utm_source=newsletter&UTM_MEDIUM=email&fbclid=IwAR123&gclid=Cj0KCQ&page=3&sort=asc&mc_cid=abc&wickedid=99#comments"
        let resArticle = URLSanitizer.clean(dirtyArticle)
        assertTrue(resArticle != nil, "Dirty article URL must be cleaned")
        assertTrue(resArticle!.cleanedURL == "https://example.com/news?id=42&page=3&sort=asc#comments", "Functional params & #fragment must be preserved, got \(resArticle!.cleanedURL)")
        assertTrue(resArticle!.removedCount == 6, "Expected 6 removed params, got \(resArticle!.removedCount)")

        // 2. YouTube si & feature stripped while preserving v=, t=, list=, index=
        let dirtyYT = "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42s&list=PL123&index=2&si=AbCdEfGh123&feature=shared"
        let resYT = URLSanitizer.clean(dirtyYT)
        assertTrue(resYT != nil, "Dirty YouTube URL must be cleaned")
        assertTrue(resYT!.cleanedURL == "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42s&list=PL123&index=2", "YouTube v/t/list/index must stay intact, got \(resYT!.cleanedURL)")
        assertTrue(resYT!.removedCount == 2, "YouTube should remove si + feature")

        let dirtyYoutuBe = "https://youtu.be/dQw4w9WgXcQ?si=xyz987&t=90"
        let resYoutuBe = URLSanitizer.clean(dirtyYoutuBe)
        assertTrue(resYoutuBe?.cleanedURL == "https://youtu.be/dQw4w9WgXcQ?t=90", "youtu.be must strip si and keep t=")

        // 3. Spotify si stripped; unrelated host si MUST NOT be stripped!
        let dirtySpotify = "https://open.spotify.com/track/12345?si=abcdef123456"
        let resSpotify = URLSanitizer.clean(dirtySpotify)
        assertTrue(resSpotify?.cleanedURL == "https://open.spotify.com/track/12345", "Spotify si must be stripped with no trailing ?")
        assertTrue(URLSanitizer.clean("https://example.com/app?si=keepme&q=swift") == nil, "Non-YouTube/Spotify 'si' parameter must NOT be stripped")

        // 4. Non-URLs, mailto:, local paths, multi-line text, and already-clean URLs must remain untouched
        assertTrue(URLSanitizer.clean("Just normal text with utm_source=foo") == nil, "Plain text must not be touched")
        assertTrue(URLSanitizer.clean("https://example.com/?utm_source=x\nsecond line") == nil, "Multi-line text must not be touched")
        assertTrue(URLSanitizer.clean("mailto:test@example.com?utm_source=x") == nil, "mailto: must not be touched")
        assertTrue(URLSanitizer.clean("/tmp/file.txt?utm_source=x") == nil, "Local path must not be touched")
        assertTrue(URLSanitizer.clean("https://example.com/search?q=swift&lang=ru&hl=en&s=recent") == nil, "Clean URL must return nil")

        // 5. End-to-end store behavior: OFF by default + manual clean + restore + auto-clean ON with no polling loop
        let dir = URL(fileURLWithPath: "/tmp/cliphistory_url_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fakeNow = Date(timeIntervalSince1970: 1_800_850_000)
        let activeApp: (name: String?, bundleID: String?) = ("Safari", "com.apple.Safari")
        let fakePB = FakeSystemPasteboard()

        let store = ClipboardStore(
            customDirectory: dir,
            overrideKey: testKey,
            pasteboard: fakePB,
            frontmostAppProvider: { activeApp },
            nowProvider: { fakeNow }
        )
        assertTrue(store.autoCleanTrackingURLs == false, "ClipboardStore.autoCleanTrackingURLs must default to false")

        // With OFF: dirty URL with RTF/HTML sidecars stays untouched; manual clean strips sidecars & deletes files!
        let dirtyRTF = Data("{\\rtf1 https://youtu.be/dQw4w9WgXcQ?si=xyz987&t=90}".utf8)
        let dirtyHTML = Data("<a href=\"\(dirtyYoutuBe)\">Video</a>".utf8)
        fakePB.simulateExternalCopy(
            types: [.string, .rtf, .html],
            strings: [.string: dirtyYoutuBe],
            datas: [.rtf: dirtyRTF, .html: dirtyHTML]
        )
        store.checkPasteboard()
        store.flushStorageSync()
        assertTrue(store.items.count == 1 && store.items[0].inlineText == dirtyYoutuBe, "With autoClean OFF, URL must be stored unmodified")
        assertTrue(store.items[0].rtfFilename != nil && store.items[0].htmlFilename != nil, "Uncleaned rich URL should retain RTF/HTML sidecars")
        let oldRtfName = store.items[0].rtfFilename!
        let oldHtmlName = store.items[0].htmlFilename!
        assertTrue(store.items[0].canCleanTrackingURL, "Dirty URL item must offer 1-click clean")

        let cleanedItem = store.cleanTrackingURL(for: store.items[0])
        store.flushStorageSync()
        assertTrue(cleanedItem != nil && cleanedItem!.inlineText == "https://youtu.be/dQw4w9WgXcQ?t=90", "Manual clean must update item")
        assertTrue(cleanedItem!.originalURL == dirtyYoutuBe && cleanedItem!.cleanedTrackingCount == 1, "Manual clean must preserve originalURL and count")
        assertTrue(cleanedItem!.rtfFilename == nil && cleanedItem!.htmlFilename == nil, "Manual clean MUST drop RTF/HTML sidecars to prevent leaking trackers in <a href>")
        assertTrue(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("blobs/\(oldRtfName)").path), "Manual clean must delete old RTF sidecar file")
        assertTrue(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("blobs/\(oldHtmlName)").path), "Manual clean must delete old HTML sidecar file")
        assertTrue(fakePB.strings[.string] == "https://youtu.be/dQw4w9WgXcQ?t=90", "Manual clean must write cleaned URL to pasteboard")
        assertTrue(fakePB.availableTypes.contains(PrivacyFilter.internalMarkerType), "Manual clean pasteboard write must carry internalMarkerType")

        let restoredItem = store.restoreOriginalURL(for: cleanedItem!)
        assertTrue(restoredItem != nil && restoredItem!.inlineText == dirtyYoutuBe, "Restore must return exact original URL")
        assertTrue(restoredItem!.originalURL == nil && restoredItem!.cleanedTrackingCount == nil, "Restore must clear cleaned metadata")

        // With ON: auto-cleans on capture, drops RTF/HTML sidecars, writes clean URL back without polling loop, persists across reload
        store.autoCleanTrackingURLs = true
        let articleHTML = Data("<a href=\"\(dirtyArticle)\">Article</a>".utf8)
        fakePB.simulateExternalCopy(
            types: [.string, .rtf, .html],
            strings: [.string: dirtyArticle],
            datas: [.rtf: dirtyRTF, .html: articleHTML]
        )
        store.checkPasteboard()
        let autoItem = store.items[0]
        assertTrue(autoItem.inlineText == "https://example.com/news?id=42&page=3&sort=asc#comments", "Auto-clean must store clean URL")
        assertTrue(autoItem.originalURL == dirtyArticle && autoItem.cleanedTrackingCount == 6, "Auto-clean must store originalURL & count")
        assertTrue(autoItem.rtfFilename == nil && autoItem.htmlFilename == nil, "Auto-clean MUST drop RTF/HTML sidecars so rich paste never leaks trackers")
        assertTrue(fakePB.strings[.string] == autoItem.inlineText, "Auto-clean must update pasteboard with clean URL")
        let countBeforeRecheck = store.items.count
        store.checkPasteboard()
        assertTrue(store.items.count == countBeforeRecheck, "Auto-clean self-write guard must prevent polling loop")

        store.flushStorageSync()
        let reloaded = ClipboardStore(customDirectory: dir, overrideKey: testKey, disableSystemPasteboardAccess: true, nowProvider: { fakeNow })
        let persisted = reloaded.items.first(where: { $0.id == autoItem.id })
        assertTrue(persisted?.originalURL == dirtyArticle && persisted?.cleanedTrackingCount == 6, "Cleaned URL metadata must survive encrypted reload")
    }

    static func testV1_TextTransformer() -> Double {
        assertTrue(TextTransformer.transform("Привет, мир! hello", kind: .uppercase) == "ПРИВЕТ, МИР! HELLO", "UPPERCASE with Cyrillic")
        assertTrue(TextTransformer.transform("ПРИВЕТ, МИР! HELLO", kind: .lowercase) == "привет, мир! hello", "lowercase with Cyrillic")
        assertTrue(TextTransformer.transform("привет, мир! don't stop", kind: .titleCase) == "Привет, Мир! Don't Stop", "Title Case with Cyrillic & apostrophe")
        assertTrue(TextTransformer.transform("hello_world test", kind: .camelCase) == "helloWorldTest", "camelCase Latin")
        assertTrue(TextTransformer.transform("parseHTMLString", kind: .camelCase) == "parseHtmlString", "camelCase acronym")
        assertTrue(TextTransformer.transform("Привет, мир тест", kind: .camelCase) == "приветМирТест", "camelCase Cyrillic")
        assertTrue(TextTransformer.transform("helloWorld Test", kind: .snakeCase) == "hello_world_test", "snake_case Latin")
        assertTrue(TextTransformer.transform("ПриветМир тест", kind: .snakeCase) == "привет_мир_тест", "snake_case Cyrillic")
        assertTrue(TextTransformer.transform("helloWorld Test", kind: .kebabCase) == "hello-world-test", "kebab-case Latin")
        assertTrue(TextTransformer.transform("ПриветМир тест", kind: .kebabCase) == "привет-мир-тест", "kebab-case Cyrillic")

        // PDF line break unwrapping: joins broken lines + hyphenated wraps, preserves \n\n, lists, headings
        let pdfSample = """
        # Заголовок документа
        Первая строка текста,
        которая пере-
        неслась из PDF.

        Второй абзац
        с обычным переносом.
        - Первый пункт
        - Второй пункт
        • Третий пункт
        1. Четвёртый пункт
        """
        let unwrapped = TextTransformer.transform(pdfSample, kind: .unwrapPdfLineBreaks)
        let expectedUnwrapped = """
        # Заголовок документа
        Первая строка текста, которая перенеслась из PDF.

        Второй абзац с обычным переносом.
        - Первый пункт
        - Второй пункт
        • Третий пункт
        1. Четвёртый пункт
        """
        assertTrue(unwrapped == expectedUnwrapped, "unwrapPdfLineBreaks mismatch:\nGOT:\n\(unwrapped)\nEXPECTED:\n\(expectedUnwrapped)")

        // Markdown list & quote
        let mdList = TextTransformer.transform("Первый\n\n• Второй\nТретий", kind: .markdownList)
        assertTrue(mdList == "- Первый\n- Второй\n- Третий", "toMarkdownList mismatch: \(mdList)")

        let mdQuote = TextTransformer.transform("Строка 1\n\nСтрока 2", kind: .markdownQuote)
        assertTrue(mdQuote == "> Строка 1\n>\n> Строка 2", "toMarkdownQuote mismatch: \(mdQuote)")

        // O(N) performance regression test (Minor-1): 3,000-line PDF paragraph must finish in < 100 ms!
        let pdf3000Lines = (0..<3_000).map { i in
            i.isMultiple(of: 3)
                ? "Длинная строка документа номер \(i) с пере-"
                : "носом текста для проверки скорости \(i),"
        }.joined(separator: "\n")
        let tPdfStart = CFAbsoluteTimeGetCurrent()
        let unwrapped3000 = TextTransformer.transform(pdf3000Lines, kind: .unwrapPdfLineBreaks)
        let pdf3000Ms = (CFAbsoluteTimeGetCurrent() - tPdfStart) * 1000.0
        assertTrue(!unwrapped3000.contains("\n"), "3,000-line single PDF paragraph must unwrap into one line")
        assertTrue(unwrapped3000.contains("переносом"), "3,000-line PDF unwrap must join hyphenated words")
        assertTrue(pdf3000Ms < 100.0, "3,000-line PDF unwrap must run in O(N) < 100ms, took \(String(format: "%.2f", pdf3000Ms))ms")
        return pdf3000Ms
    }

    static func testV1_LocalOCRService(testKey: SymmetricKey) {
        // 1. Direct Vision OCR on synthetically rendered high-contrast PNG ("NULVA TEST 2026")
        let textPNG = makeTextPNG("NULVA TEST 2026", width: 640, height: 160, fontSize: 48)
        let ocrResult = LocalOCRService.recognizeText(from: textPNG)
        let upperOCR = ocrResult.text.uppercased()
        assertTrue(!ocrResult.isEmpty, "Vision OCR must recognize text from crisp high-contrast PNG")
        assertTrue(upperOCR.contains("NULVA") && upperOCR.contains("2026"), "Vision OCR expected 'NULVA' & '2026', got '\(ocrResult.text)'")

        // 2. Blank white image -> empty result
        let blankWhite = makeTinyPNG(width: 240, height: 120, color: .white)
        let blankOCR = LocalOCRService.recognizeText(from: blankWhite)
        assertTrue(blankOCR.isEmpty, "Blank white image must return empty OCR result, got '\(blankOCR.text)'")

        // 3. Corrupted bytes, empty data, and PNG bomb header -> empty result without crash
        assertTrue(LocalOCRService.recognizeText(from: Data()).isEmpty, "Empty data OCR must return empty")
        assertTrue(LocalOCRService.recognizeText(from: Data("corrupted-not-png".utf8)).isEmpty, "Corrupted bytes OCR must return empty")
        assertTrue(LocalOCRService.recognizeText(from: makeFakeBombPNGHeader(width: 30_000, height: 30_000)).isEmpty, "PNG bomb OCR must return empty safely")

        // 4. End-to-end ClipboardStore.extractTextViaOCR with FakeSystemPasteboard (zero NSPasteboard.general!)
        let dir = URL(fileURLWithPath: "/tmp/cliphistory_ocr_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fakeNow = Date(timeIntervalSince1970: 1_800_900_000)
        let fakePB = FakeSystemPasteboard()
        let store = ClipboardStore(
            customDirectory: dir,
            overrideKey: testKey,
            pasteboard: fakePB,
            nowProvider: { fakeNow }
        )

        store.insertImage(pngData: textPNG, width: 640, height: 160, sourceAppName: "Preview", date: fakeNow)
        store.flushStorageSync()
        let imgItem = store.items.first(where: { $0.kind == .image })!

        var ocrOutcome: OCRActionOutcome? = nil
        store.extractTextViaOCR(for: imgItem) { outcome in
            ocrOutcome = outcome
        }
        assertTrue(waitUntil(timeout: 10.0) { ocrOutcome != nil }, "extractTextViaOCR must complete asynchronously")
        if case .copied(let extracted) = ocrOutcome {
            assertTrue(extracted.uppercased().contains("NULVA"), "Store OCR must extract NULVA text, got '\(extracted)'")
            assertTrue(fakePB.strings[.string] == extracted, "Store OCR must copy extracted text to FakeSystemPasteboard")
            assertTrue(fakePB.availableTypes.contains(PrivacyFilter.internalMarkerType), "Store OCR pasteboard copy must carry internalMarkerType")
            assertTrue(store.items.contains(where: { $0.kind == .text && $0.inlineText == extracted }), "Non-secret OCR text must be saved to history")
        } else {
            assertTrue(false, "Expected .copied outcome for NULVA TEST 2026 image, got \(String(describing: ocrOutcome))")
        }

        // 5. Secret image (Luhn Visa card) -> PrivacyFilter blocks saving to history while copying with internalMarkerType!
        let cardPNG = makeTextPNG("4242 4242 4242 4242", width: 720, height: 160, fontSize: 46)
        store.insertImage(pngData: cardPNG, width: 720, height: 160, sourceAppName: "Preview", date: fakeNow)
        store.flushStorageSync()
        let cardImgItem = store.items.first(where: { $0.kind == .image && $0.id != imgItem.id })!
        let textCountBeforeCardOCR = store.items.filter { $0.kind == .text }.count

        var cardOutcome: OCRActionOutcome? = nil
        store.extractTextViaOCR(for: cardImgItem) { outcome in
            cardOutcome = outcome
        }
        assertTrue(waitUntil(timeout: 10.0) { cardOutcome != nil }, "Secret image OCR must complete asynchronously")
        if case .copiedSecretNotSaved(let chars) = cardOutcome {
            assertTrue(chars >= 16, "Secret OCR should report recognized character count")
            assertTrue(store.items.filter { $0.kind == .text }.count == textCountBeforeCardOCR, "Secret OCR text MUST NOT be saved to history")
            assertTrue(fakePB.availableTypes.contains(PrivacyFilter.internalMarkerType), "Secret OCR pasteboard copy must carry internalMarkerType")
            assertTrue(
                fakePB.availableTypes.contains(NSPasteboard.PasteboardType("org.nspasteboard.TransientType")),
                "Secret OCR pasteboard copy MUST carry org.nspasteboard.TransientType for other clipboard managers"
            )
        } else {
            assertTrue(false, "Expected .copiedSecretNotSaved for Visa card screenshot, got \(String(describing: cardOutcome))")
        }
    }

    static func testT174_HideContentsRevealRules(testKey: SymmetricKey) {
        let dir = URL(fileURLWithPath: "/tmp/cliphistory_t174_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fakeNow = Date(timeIntervalSince1970: 1_800_900_000)
        let store = ClipboardStore(
            customDirectory: dir,
            overrideKey: testKey,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )
        store.insertText("Alpha invoice 1001", sourceAppName: "Notes", date: fakeNow.addingTimeInterval(-30), sequence: 1)
        store.insertText("Beta contract 2002", sourceAppName: "Mail", date: fakeNow.addingTimeInterval(-20), sequence: 2)
        store.insertText("Gamma alpha delivery 3003", sourceAppName: "Safari", date: fakeNow.addingTimeInterval(-10), sequence: 3)

        var fakePointer = NSPoint(x: 200, y: 300)
        let nav = PopupNavigationModel(pointerLocationProvider: { fakePointer })
        nav.bind(to: store)

        // Rule 1: Window opens -> ALL rows are masked with dots, INCLUDING the selected row (index 0).
        nav.prepareForOpen(pointerLocation: fakePointer)
        assertTrue(nav.filteredItems.count == 3, "T174 setup must have 3 items")
        assertTrue(nav.selectedIndex == 0, "T174 selectedIndex starts at 0")
        let row0 = nav.filteredItems[0].id
        let row1 = nav.filteredItems[1].id
        let row2 = nav.filteredItems[2].id
        assertTrue(nav.isContentMasked(for: row0, hideContents: true), "T174 Rule 1: selected row 0 MUST be masked immediately after open")
        assertTrue(nav.isContentMasked(for: row1, hideContents: true), "T174 Rule 1: row 1 MUST be masked immediately after open")
        assertTrue(nav.isContentMasked(for: row2, hideContents: true), "T174 Rule 1: row 2 MUST be masked immediately after open")
        assertTrue(!nav.isContentMasked(for: row0, hideContents: false), "T174 normal mode (hideContents=false) never masks rows")

        // Rule 2: Window opens under a stationary pointer -> row stays masked until pointer actually moves.
        nav.setHoveredItem(row0, isHovering: true, pointerLocation: fakePointer)
        assertTrue(nav.isContentMasked(for: row0, hideContents: true), "T174 Rule 2: stationary pointer over row 0 MUST NOT reveal it")
        fakePointer = NSPoint(x: 200.5, y: 300.5) // < 2 pt sub-threshold jitter
        nav.handlePointerMoved(to: fakePointer)
        assertTrue(nav.isContentMasked(for: row0, hideContents: true), "T174 Rule 2: tiny sub-2pt jitter MUST NOT unlock hover")
        fakePointer = NSPoint(x: 206, y: 300) // deliberate move >= 2 pt
        nav.handlePointerMoved(to: fakePointer)
        assertTrue(!nav.isContentMasked(for: row0, hideContents: true), "T174 Rule 2: row 0 MUST reveal once user moves pointer onto it")
        assertTrue(nav.isContentMasked(for: row1, hideContents: true), "T174 Rule 2: non-hovered row 1 stays masked")
        nav.setHoveredItem(row0, isHovering: false)
        assertTrue(nav.isContentMasked(for: row0, hideContents: true), "T174 Rule 2: row 0 masks again when pointer leaves")

        // Rule 3: User navigates with Down / Up arrow keys -> targeted row reveals, previous row masks again.
        nav.moveSelectionByArrow(delta: 1)
        assertTrue(nav.selectedIndex == 1, "T174 Rule 3: Down arrow moves selection to row 1")
        assertTrue(!nav.isContentMasked(for: row1, hideContents: true), "T174 Rule 3: Down arrow MUST reveal row 1")
        assertTrue(nav.isContentMasked(for: row0, hideContents: true), "T174 Rule 3: row 0 stays masked after Down arrow")
        // Same-value TextField binding re-assignment (e.g. on focus) MUST NOT wipe selection or arrow reveal!
        nav.searchQuery = ""
        assertTrue(nav.selectedIndex == 1 && !nav.isContentMasked(for: row1, hideContents: true), "T174 Rule 3: no-op searchQuery='' assignment must preserve arrow reveal")
        nav.moveSelectionByArrow(delta: -1)
        assertTrue(nav.selectedIndex == 0, "T174 Rule 3: Up arrow moves selection back to row 0")
        assertTrue(!nav.isContentMasked(for: row0, hideContents: true), "T174 Rule 3: Up arrow MUST reveal row 0")
        assertTrue(nav.isContentMasked(for: row1, hideContents: true), "T174 Rule 3: row 1 masks again after leaving via Up arrow")

        // Rule 4: Close and reopen window -> everything is masked again (even selected row and stationary pointer).
        nav.handleDidHide()
        nav.prepareForOpen(pointerLocation: fakePointer)
        assertTrue(nav.selectedIndex == 0, "T174 Rule 4: reopen resets selectedIndex to 0")
        assertTrue(nav.isContentMasked(for: row0, hideContents: true), "T174 Rule 4: row 0 MUST be masked again after reopen")
        assertTrue(nav.isContentMasked(for: row1, hideContents: true), "T174 Rule 4: row 1 MUST be masked again after reopen")
        assertTrue(nav.isContentMasked(for: row2, hideContents: true), "T174 Rule 4: row 2 MUST be masked again after reopen")
        nav.setHoveredItem(row0, isHovering: true, pointerLocation: fakePointer)
        assertTrue(nav.isContentMasked(for: row0, hideContents: true), "T174 Rule 4: stationary pointer after reopen still keeps row 0 masked")

        // Rule 5: Search results stay masked until hovered (after pointer move) or navigated with arrows.
        nav.moveSelectionByArrow(delta: 1)
        assertTrue(!nav.isContentMasked(for: row1, hideContents: true), "T174 Rule 5 precondition: row 1 revealed before search")
        nav.searchQuery = "alpha"
        nav.flushPendingSearchIfNeeded()
        assertTrue(nav.filteredItems.count == 2, "T174 Rule 5: 'alpha' matches 2 items")
        let match0 = nav.filteredItems[0].id
        let match1 = nav.filteredItems[1].id
        assertTrue(nav.isContentMasked(for: match0, hideContents: true), "T174 Rule 5: first search match MUST start masked")
        assertTrue(nav.isContentMasked(for: match1, hideContents: true), "T174 Rule 5: second search match MUST start masked")
        nav.setHoveredItem(match0, isHovering: true, pointerLocation: fakePointer)
        assertTrue(nav.isContentMasked(for: match0, hideContents: true), "T174 Rule 5: stationary pointer over search match MUST stay masked")
        fakePointer = NSPoint(x: 240, y: 310)
        nav.setHoveredItem(match1, isHovering: true, pointerLocation: fakePointer)
        assertTrue(!nav.isContentMasked(for: match1, hideContents: true), "T174 Rule 5: moving pointer onto search match reveals it")
        nav.setHoveredItem(match1, isHovering: false)
        assertTrue(nav.isContentMasked(for: match1, hideContents: true), "T174 Rule 5: leaving search match masks it again")
        nav.moveSelectionByArrow(delta: 1)
        assertTrue(!nav.isContentMasked(for: match1, hideContents: true), "T174 Rule 5: Down arrow reveals matched row in search results")
    }

    static func testStage2_NeutralIdentityAndKeychainMigration() {
        // 1. Neutral public identifiers (Stage 2)
        assertTrue(
            CryptoStorage.keychainService == "com.getnulva.clipboard.encryption",
            "Stage 2 CryptoStorage.keychainService must be com.getnulva.clipboard.encryption, got \(CryptoStorage.keychainService)"
        )
        assertTrue(
            PrivacyFilter.internalMarkerType.rawValue == "com.getnulva.clipboard.internal",
            "Stage 2 PrivacyFilter.internalMarkerType must be com.getnulva.clipboard.internal, got \(PrivacyFilter.internalMarkerType.rawValue)"
        )
        assertTrue(
            PrivacyFilter.ignoredPasteboardTypes.contains(PrivacyFilter.internalMarkerType),
            "Stage 2 internalMarkerType must remain in ignoredPasteboardTypes"
        )
        assertTrue(
            CryptoStorage.legacyKeychainServiceEnvKey == "NULVA_CLIPBOARD_LEGACY_KEYCHAIN_SERVICE",
            "Stage 2 env key must be NULVA_CLIPBOARD_LEGACY_KEYCHAIN_SERVICE"
        )
        assertTrue(
            CryptoStorage.environmentLegacyKeychainService(environment: [:]) == nil,
            "Empty env must yield nil legacy keychain service"
        )
        assertTrue(
            CryptoStorage.environmentLegacyKeychainService(environment: ["NULVA_CLIPBOARD_LEGACY_KEYCHAIN_SERVICE": "   \n "]) == nil,
            "Whitespace-only env must yield nil legacy keychain service"
        )
        assertTrue(
            CryptoStorage.environmentLegacyKeychainService(
                environment: ["NULVA_CLIPBOARD_LEGACY_KEYCHAIN_SERVICE": " com.example.legacy.encryption "]
            ) == "com.example.legacy.encryption",
            "Env helper must trim and return non-empty legacy keychain service"
        )

        // Verify neutral NSError domain from CryptoStorage
        let errDir = URL(fileURLWithPath: "/tmp/nulva_stage2_err_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: errDir) }
        let errCrypto = CryptoStorage(baseDirectory: errDir, overrideKey: SymmetricKey(size: .bits256))
        do {
            _ = try errCrypto.decrypt(Data("BAD".utf8))
            assertTrue(false, "Decrypting invalid blob must throw")
        } catch let err as NSError {
            assertTrue(err.domain == "NulvaClipboardCrypto", "CryptoStorage error domain must be NulvaClipboardCrypto, got \(err.domain)")
        }

        let legacyService = "com.example.legacy.encryption"
        let primaryService = CryptoStorage.keychainService
        let fakeNow = Date(timeIntervalSince1970: 1_801_200_000)

        // 2. Successful one-time migration: moves key from legacy -> com.getnulva.clipboard.encryption,
        //    deletes legacy entry, and decrypts existing metadata.enc 1:1.
        let dirA = URL(fileURLWithPath: "/tmp/nulva_stage2_mig_ok_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dirA) }
        let mockKC = MockKeychainProvider()

        let legacyStore = ClipboardStore(
            customDirectory: dirA,
            keychainProvider: mockKC,
            keychainService: legacyService,
            legacyKeychainService: nil,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )
        assertTrue(!legacyStore.isKeychainLocked, "Stage 2 legacy store must unlock cleanly")
        legacyStore.insertText("STAGE2_PINNED_HISTORY_1_TO_1", sourceAppName: "Notes", date: fakeNow)
        legacyStore.togglePin(legacyStore.items[0])
        legacyStore.insertText("STAGE2_RECENT_HISTORY_1_TO_1", sourceAppName: "Safari", date: fakeNow.addingTimeInterval(10))
        legacyStore.flushStorageSync()

        assertTrue(
            FileManager.default.fileExists(atPath: dirA.appendingPathComponent("metadata.enc").path),
            "Stage 2 metadata.enc must exist before migration"
        )
        assertTrue(
            mockKC.readKey(service: legacyService, account: CryptoStorage.keychainAccount).status == errSecSuccess,
            "Stage 2 legacy key must exist before migration"
        )
        assertTrue(
            mockKC.readKey(service: primaryService, account: CryptoStorage.keychainAccount).status == errSecItemNotFound,
            "Stage 2 primary key must not exist before migration"
        )

        let migratedStore = ClipboardStore(
            customDirectory: dirA,
            keychainProvider: mockKC,
            keychainService: primaryService,
            legacyKeychainService: legacyService,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )
        assertTrue(!migratedStore.isKeychainLocked, "Stage 2 migrated store must unlock without locking")
        assertTrue(migratedStore.items.count == 2, "Stage 2 migration must preserve all 2 history items, got \(migratedStore.items.count)")
        assertTrue(
            migratedStore.items.contains(where: { $0.isPinned && $0.inlineText == "STAGE2_PINNED_HISTORY_1_TO_1" }),
            "Stage 2 migration must decrypt pinned metadata.enc item 1:1"
        )
        assertTrue(
            migratedStore.items.contains(where: { !$0.isPinned && $0.inlineText == "STAGE2_RECENT_HISTORY_1_TO_1" }),
            "Stage 2 migration must decrypt recent metadata.enc item 1:1"
        )
        assertTrue(
            mockKC.readKey(service: primaryService, account: CryptoStorage.keychainAccount).status == errSecSuccess,
            "Stage 2 migration must save key under com.getnulva.clipboard.encryption"
        )
        assertTrue(
            mockKC.readKey(service: legacyService, account: CryptoStorage.keychainAccount).status == errSecItemNotFound,
            "Stage 2 migration must delete legacy key after successful save"
        )

        // 3. Already-migrated key MUST NOT read or delete legacy service
        let decoyKeyData = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        _ = mockKC.saveKey(decoyKeyData, service: legacyService, account: CryptoStorage.keychainAccount)
        let deletesBefore = mockKC.deleteCallCount
        let alreadyMigratedStore = ClipboardStore(
            customDirectory: dirA,
            keychainProvider: mockKC,
            keychainService: primaryService,
            legacyKeychainService: legacyService,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )
        assertTrue(!alreadyMigratedStore.isKeychainLocked, "Already-migrated store must unlock using primary key")
        assertTrue(alreadyMigratedStore.items.count == 2, "Already-migrated store must still read all items")
        assertTrue(mockKC.deleteCallCount == deletesBefore, "Already-migrated key MUST NOT delete legacy entry")
        assertTrue(
            mockKC.readKey(service: legacyService, account: CryptoStorage.keychainAccount).data == decoyKeyData,
            "Already-migrated key MUST leave legacy entry completely untouched"
        )

        // 4. Save failure during migration MUST leave legacy key intact and never lose history
        let dirB = URL(fileURLWithPath: "/tmp/nulva_stage2_mig_fail_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dirB) }
        let failKC = MockKeychainProvider()

        let legacyStoreB = ClipboardStore(
            customDirectory: dirB,
            keychainProvider: failKC,
            keychainService: legacyService,
            legacyKeychainService: nil,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )
        legacyStoreB.insertText("STAGE2_SURVIVES_SAVE_ERROR", sourceAppName: "Notes", date: fakeNow)
        legacyStoreB.togglePin(legacyStoreB.items[0])
        legacyStoreB.flushStorageSync()

        // 4a. Non-auth save failure (errSecIO): keeps working with legacy key and MUST NOT delete legacy key
        failKC.forcedSaveStatus = errSecIO
        let ioFailStore = ClipboardStore(
            customDirectory: dirB,
            keychainProvider: failKC,
            keychainService: primaryService,
            legacyKeychainService: legacyService,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )
        assertTrue(!ioFailStore.isKeychainLocked, "Stage 2 non-auth save error should keep legacy key usable")
        assertTrue(
            ioFailStore.items.contains(where: { $0.isPinned && $0.inlineText == "STAGE2_SURVIVES_SAVE_ERROR" }),
            "Stage 2 history must remain readable when primary save fails with errSecIO"
        )
        assertTrue(failKC.deleteCallCount == 0, "Stage 2 save failure MUST NOT delete legacy key")
        assertTrue(
            failKC.readKey(service: legacyService, account: CryptoStorage.keychainAccount).status == errSecSuccess,
            "Stage 2 legacy key MUST remain intact after save error"
        )

        // 4b. Auth-denied save failure (errSecAuthFailed): locks safely, keeps legacy key intact,
        //     and retryKeychainUnlock() completes migration once Keychain allows saving!
        failKC.forcedSaveStatus = errSecAuthFailed
        let authFailStore = ClipboardStore(
            customDirectory: dirB,
            keychainProvider: failKC,
            keychainService: primaryService,
            legacyKeychainService: legacyService,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )
        assertTrue(authFailStore.isKeychainLocked, "Stage 2 errSecAuthFailed during migration save must lock safely")
        assertTrue(failKC.deleteCallCount == 0, "Stage 2 errSecAuthFailed MUST NOT delete legacy key")
        assertTrue(
            failKC.readKey(service: legacyService, account: CryptoStorage.keychainAccount).status == errSecSuccess,
            "Stage 2 legacy key MUST remain intact after errSecAuthFailed"
        )

        failKC.forcedSaveStatus = nil
        authFailStore.retryKeychainUnlock()
        assertTrue(!authFailStore.isKeychainLocked, "Stage 2 retryKeychainUnlock must complete migration after Keychain recovers")
        assertTrue(
            authFailStore.items.contains(where: { $0.isPinned && $0.inlineText == "STAGE2_SURVIVES_SAVE_ERROR" }),
            "Stage 2 history must survive retryKeychainUnlock migration"
        )
        assertTrue(
            failKC.readKey(service: primaryService, account: CryptoStorage.keychainAccount).status == errSecSuccess,
            "Stage 2 primary key must exist after retryKeychainUnlock"
        )
        assertTrue(
            failKC.readKey(service: legacyService, account: CryptoStorage.keychainAccount).status == errSecItemNotFound,
            "Stage 2 legacy key must be deleted only after retryKeychainUnlock succeeds"
        )

        // 5. errSecDuplicateItem on save during migration -> cleans up legacy key safely
        let dirC = URL(fileURLWithPath: "/tmp/nulva_stage2_mig_dup_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dirC) }
        let dupKC = MockKeychainProvider()
        let legacyKeyDataC = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        _ = dupKC.saveKey(legacyKeyDataC, service: legacyService, account: CryptoStorage.keychainAccount)
        dupKC.forcedSaveStatus = errSecDuplicateItem
        let dupCrypto = CryptoStorage(
            baseDirectory: dirC,
            keychainProvider: dupKC,
            keychainService: primaryService,
            legacyKeychainService: legacyService
        )
        assertTrue(!dupCrypto.isKeyAccessBlocked && dupCrypto.isKeychainBacked, "Stage 2 errSecDuplicateItem migration must succeed")
        assertTrue(
            dupKC.readKey(service: legacyService, account: CryptoStorage.keychainAccount).status == errSecItemNotFound,
            "Stage 2 errSecDuplicateItem must clean up legacy key"
        )
    }

    static func main() {
        let tempDir = URL(fileURLWithPath: "/tmp/cliphistory_v21_tests_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let testKey = SymmetricKey(size: .bits256)
        var fakeNow = Date(timeIntervalSince1970: 1_800_000_000)

        // CRITICAL (closes НВ-6): disableSystemPasteboardAccess: true so tests NEVER touch real NSPasteboard.general!
        let store = ClipboardStore(
            customDirectory: tempDir,
            overrideKey: testKey,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )

        // ============================================================
        // 1. Security: Encryption at rest, POSIX 0700/0600, Time Machine & Spotlight, SafeFileName
        // ============================================================
        let dirAttrs = try? FileManager.default.attributesOfItem(atPath: tempDir.path)
        let dirPerm = (dirAttrs?[.posixPermissions] as? NSNumber)?.intValue ?? 0
        assertTrue(dirPerm == 0o700, "Base directory must have 0700 permissions")

        let noIndex = tempDir.appendingPathComponent(".metadata_never_index")
        assertTrue(FileManager.default.fileExists(atPath: noIndex.path), ".metadata_never_index must exist")

        let resolvedTemp = tempDir.resolvingSymlinksInPath()
        let resVals = try? resolvedTemp.resourceValues(forKeys: [.isExcludedFromBackupKey])
        let xattrSize = getxattr(resolvedTemp.path, "com.apple.metadata:com_apple_backup_excludeItem", nil, 0, 0, 0)
        assertTrue(resVals?.isExcludedFromBackup == true || xattrSize > 0, "Storage directory must be excluded from Time Machine")

        assertTrue(SafeFileName.validatedUUIDFilename("../../etc/passwd", ext: "png.enc") == nil, "Path traversal must be rejected")
        let goodUUID = "\(UUID().uuidString).jpg.enc"
        assertTrue(SafeFileName.validatedUUIDFilename(goodUUID, allowedExtensions: ["png.enc", "jpg.enc"]) == goodUUID, "Valid UUID jpg.enc must pass")

        let secretPhrase = "ОченьСекретнаяФразаДляШифрования991"
        store.insertText(secretPhrase, sourceAppName: "Notes", date: fakeNow)
        store.flushStorageSync()

        let metaURL = tempDir.appendingPathComponent("metadata.enc")
        let metaBytes = (try? Data(contentsOf: metaURL)) ?? Data()
        assertTrue(metaBytes.count > 20, "metadata.enc must be written")
        assertTrue(metaBytes.range(of: Data(secretPhrase.utf8)) == nil, "Plaintext MUST NOT appear on disk")
        let metaPerm = ((try? FileManager.default.attributesOfItem(atPath: metaURL.path))?[.posixPermissions] as? NSNumber)?.intValue ?? 0
        assertTrue(metaPerm == 0o600, "metadata.enc must have 0600 permissions")

        // ============================================================
        // 2. Expanded Privacy Filter (closes НВ-7 & З-2!)
        // ============================================================
        let blockedSamples: [(String, String)] = [
            ("Visa", "4242 4242 4242 4242"),
            ("NBSP Visa", "4242\u{00A0}4242\u{00A0}4242\u{00A0}4242"),
            ("Uzcard Luhn", "8600 0000 0000 0007"),
            ("Maestro Luhn", "5018 0000 0000 0009"),
            ("JCB Luhn", "3528 0000 0000 0007"),
            ("PGP Private Key", "-----BEGIN PGP PRIVATE KEY BLOCK-----\nabc\n-----END PGP PRIVATE KEY BLOCK-----"),
            ("SSH Private Key", "-----BEGIN OPENSSH PRIVATE KEY-----\nabc\n-----END OPENSSH PRIVATE KEY-----"),
            ("Anthropic Key", "sk-ant-api03-abcdefghijklmnopqrstuvwxyz123456"),
            ("Telegram Bot Token", "123456789:ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghi"),
            ("Env Secret", "OPENAI_API_KEY=super_secret_token_99887766"),
            ("GitHub Token", "ghp_1234567890abcdefghijklmnop123456")
        ]
        let countBeforePrivacy = store.items.count
        for (label, sample) in blockedSamples {
            store.insertText(sample, sourceAppName: "Browser", date: fakeNow)
            assertTrue(store.items.count == countBeforePrivacy, "Secret '\(label)' MUST be blocked")
        }

        // Year "2026" is NOT an expiring OTP; "482910" IS an expiring OTP and expires after 60s!
        assertTrue(!PrivacyFilter.isLikelyOneTimeCode("2026"), "Calendar year 2026 must NOT expire in 60s")
        assertTrue(PrivacyFilter.isLikelyOneTimeCode("482910"), "6-digit code must be flagged as OTP")
        store.insertText("482910", sourceAppName: "Messages", date: fakeNow)
        fakeNow = fakeNow.addingTimeInterval(65)
        store.pruneExpiredAndExcess(saveIfChanged: true)
        assertTrue(!store.items.contains(where: { $0.inlineText == "482910" }), "OTP code must auto-expire after 60s")
        assertTrue(PrivacyFilter.shouldIgnoreSourceApp(bundleIdentifier: "me.proton.pass.macos"), "Proton Pass MAS must be ignored")
        assertTrue(PrivacyFilter.shouldIgnoreSourceApp(bundleIdentifier: "in.sinew.Enpass-Desktop"), "Enpass MAS must be ignored")

        // Terminal pastejacking guard (strips trailing \n and normalizes bare \r)
        let cmdWithCR = "echo ok\rls -la\r\n\n"
        let sanitizedTerm = PrivacyFilter.sanitizeForTerminalIfNeeded(cmdWithCR, targetBundleID: "com.apple.Terminal")
        assertTrue(!sanitizedTerm.hasSuffix("\n") && !sanitizedTerm.contains("\r"), "Terminal paste must strip trailing newlines and raw CR")

        // ============================================================
        // 3. Office / Finder / Notes / Web blob: / EXIF / Retina 2x / Telegram folders (closes НВ-5 & НВ-10!)
        // ============================================================
        let tinyPNG = makeTinyPNG(width: 48, height: 32, color: .systemGreen)
        let retinaTIFF = makeRetina2xTIFF(pixelWidth: 100, pixelHeight: 80)

        // 3a. Excel -> .text
        let excelPB = MockPasteboard(
            availableTypes: [.tiff, .tabularText, .string],
            strings: [.tabularText: "Сумма\t1000", .string: "Сумма\t1000"],
            datas: [.tiff: retinaTIFF]
        )
        store.captureFromPasteboard(excelPB, sourceAppName: "Microsoft Excel", sourceBundleID: "com.microsoft.Excel")
        assertTrue(store.items[0].kind == .text && store.loadFullText(for: store.items[0]) == "Сумма\t1000", "Excel must save as .text")

        // 3b. Apple Notes inline image (flat-rtfd + U+FFFC + PNG) -> MUST save as .image!
        let notesImgPB = MockPasteboard(
            availableTypes: [NSPasteboard.PasteboardType("com.apple.flat-rtfd"), .string, .png],
            strings: [.string: "\u{FFFC}"],
            datas: [.png: tinyPNG]
        )
        let imgBeforeNotes = store.items.filter { $0.kind == .image }.count
        store.captureFromPasteboard(notesImgPB, sourceAppName: "Notes", sourceBundleID: "com.apple.Notes")
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        assertTrue(store.items.filter { $0.kind == .image }.count == imgBeforeNotes + 1, "Apple Notes inline image (flat-rtfd + U+FFFC) must capture as .image")

        // 3c. Web blob: URL + PNG -> MUST save as .image!
        let blobImgPB = MockPasteboard(
            availableTypes: [.string, .png],
            strings: [.string: "blob:https://web.telegram.org/550e8400-e29b-41d4-a716-446655440000"],
            datas: [.png: makeTinyPNG(width: 52, height: 40, color: .systemRed)]
        )
        let imgBeforeBlob = store.items.filter { $0.kind == .image }.count
        store.captureFromPasteboard(blobImgPB, sourceAppName: "Chrome", sourceBundleID: "com.google.Chrome")
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        assertTrue(store.items.filter { $0.kind == .image }.count == imgBeforeBlob + 1, "Web blob: URL + PNG must capture as .image")

        // 3d. Real Finder folder inside Telegram Desktop MUST save as .files, NOT image! (closes НВ-10!)
        let tgFolder = tempDir.appendingPathComponent("Telegram Desktop", isDirectory: true)
        try! FileManager.default.createDirectory(at: tgFolder, withIntermediateDirectories: true)
        assertTrue(!ClipboardStore.isTemporaryMessengerCacheFile(tgFolder), "Real folder must NEVER be treated as Telegram cache image")
        let finderFolderPB = MockPasteboard(
            availableTypes: [.fileURL, .tiff],
            datas: [.tiff: retinaTIFF],
            fileURLs: [tgFolder]
        )
        store.captureFromPasteboard(finderFolderPB, sourceAppName: "Finder", sourceBundleID: "com.apple.finder")
        assertTrue(store.items[0].kind == .files, "Finder folder in Telegram Desktop must capture as .files")

        // 3e. EXIF Orientation 6 (vertical iPhone JPEG 60x40 -> MUST bake upright to 40x60!) (closes НВ-5!)
        let portraitJPEG = makeOpaqueJPEG(width: 60, height: 40, orientation: 6)
        let portraitBundle = ClipboardStore.safeDecodeAndThumb(rawData: portraitJPEG, isAlreadyPNG: false)
        assertTrue(portraitBundle != nil, "Portrait EXIF-6 JPEG must decode")
        assertTrue(portraitBundle!.width == 40 && portraitBundle!.height == 60, "EXIF-6 60x40 photo MUST bake upright to 40x60, got \(portraitBundle!.width)x\(portraitBundle!.height)")
        // Verify compact JPEG thumbnail for opaque image (starts with 0xFF 0xD8, closes М-1!)
        assertTrue(portraitBundle!.thumbData.prefix(2) == Data([0xFF, 0xD8]), "Opaque image thumbnail should be compact JPEG")

        // 3f. Retina 2x TIFF (144 DPI) -> output PNG MUST preserve 144 DPI! (closes НВ-5!)
        let retinaBundle = ClipboardStore.safeDecodeAndThumb(rawData: retinaTIFF, isAlreadyPNG: false)
        assertTrue(retinaBundle != nil, "Retina 2x TIFF must decode")
        let outSrc = CGImageSourceCreateWithData(retinaBundle!.imageData as CFData, nil)!
        let outProps = CGImageSourceCopyPropertiesAtIndex(outSrc, 0, nil) as! [CFString: Any]
        let outDPI = (outProps[kCGImagePropertyDPIWidth] as? Double) ?? 0
        assertTrue(outDPI > 130 && outDPI < 160, "Retina 2x TIFF MUST preserve ~144 DPI in PNG, got \(outDPI)")

        // ============================================================
        // 4. PDF Bomb & PNG Bomb Protection (closes 🔴 НВ-3!)
        // ============================================================
        let bombPNG = makeFakeBombPNGHeader(width: 30_000, height: 30_000)
        assertTrue(ClipboardStore.safeDecodeAndThumb(rawData: bombPNG, isAlreadyPNG: true) == nil, "30000x30000 PNG bomb must be rejected")

        let bombPDF = makePDFBombData()
        assertTrue(ClipboardStore.safeRenderPDF(bombPDF) == nil, "1e20x1e20 PDF bomb MUST return nil safely instead of SIGTRAP crash!")

        // ============================================================
        // 5. Keychain Denied Protection & Corruption Backup Safety (closes 🔴 НВ-4 & 🟡 НВ-6!)
        // ============================================================
        store.insertText("ВЕЧНЫЙ ЗАКРЕП #1", sourceAppName: "Notes", date: fakeNow)
        store.togglePin(store.items[0])
        store.flushStorageSync()
        store.insertText("Вторая запись после закрепа", sourceAppName: "Notes", date: fakeNow)
        store.flushStorageSync()

        // 5a. Simulate Keychain denied -> MUST lock cleanly without creating .local_key or touching metadata.enc!
        let lockedStore = ClipboardStore(
            customDirectory: tempDir,
            simulateKeychainDenied: true,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )
        assertTrue(lockedStore.isKeychainLocked == true, "Simulated Keychain denial must set isKeychainLocked = true")
        assertTrue(!FileManager.default.fileExists(atPath: tempDir.appendingPathComponent(".local_key").path), "Keychain denial must NEVER silently create .local_key")
        lockedStore.insertText("Попытка записи при блокировке", sourceAppName: "Test", date: fakeNow)
        lockedStore.flushStorageSync()

        // 5b. Corrupt metadata.enc keeping magic prefix "CLPH01" -> MUST recover from metadata.prev.enc AND keep metadata.prev.enc healthy!
        var corruptedWithMagic = Data("CLPH01".utf8)
        corruptedWithMagic.append(Data(repeating: 0xAA, count: 64))
        try! corruptedWithMagic.write(to: metaURL)

        let recoveredStore = ClipboardStore(
            customDirectory: tempDir,
            overrideKey: testKey,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )
        assertTrue(recoveredStore.items.contains(where: { $0.isPinned && $0.inlineText == "ВЕЧНЫЙ ЗАКРЕП #1" }), "Pinned item MUST survive corrupted CLPH01 metadata.enc!")
        recoveredStore.flushStorageSync()

        // Verify metadata.prev.enc is STILL valid & decryptable (was NOT overwritten by corrupted metadata.enc!)
        let verifyCrypto = CryptoStorage(baseDirectory: tempDir, overrideKey: testKey)
        let prevPlain = try? verifyCrypto.readDecrypted(from: tempDir.appendingPathComponent("metadata.prev.enc"))
        assertTrue(prevPlain != nil, "metadata.prev.enc MUST remain healthy & decryptable after recovery!")

        // 5c. Explicit deletion MUST purge deleted item from BOTH metadata.enc AND metadata.prev.enc! (closes 🟡 НВ-6!)
        recoveredStore.insertText("ВременныйСекретДляУдаления777", sourceAppName: "Notes", date: fakeNow)
        recoveredStore.flushStorageSync()
        let delItem = recoveredStore.items.first(where: { $0.inlineText == "ВременныйСекретДляУдаления777" })!
        recoveredStore.deleteItem(delItem, allowUndo: false)
        recoveredStore.flushStorageSync()
        let prevAfterDelete = (try? verifyCrypto.readDecrypted(from: tempDir.appendingPathComponent("metadata.prev.enc"))) ?? Data()
        assertTrue(prevAfterDelete.range(of: Data("ВременныйСекретДляУдаления777".utf8)) == nil, "Deleted item MUST also be purged from metadata.prev.enc")

        // ============================================================
        // 6. RTL / UTF-8 BOM / Deep Search Beyond 8 KB / Invisible Chars / CRLF Lines (closes НВ-9, НВ-10, М-4!)
        // ============================================================
        assertTrue(TextSearch.isPrimaryRTL("\u{FEFF}Привет, мир!") == false, "Russian file with UTF-8 BOM U+FEFF MUST be LTR, NOT RTL!")
        assertTrue(TextSearch.isPrimaryRTL("שלום עולם!\nשורה שנייה") == true, "Multi-line Hebrew must be RTL")
        assertTrue(ClipboardStore.countLines("one\r\ntwo\r\nthree") == 3, "CRLF line count must be 3")

        // Soft hyphen & zero-width space & stray % before URL
        recoveredStore.insertText("Скидка 50% на https://ru.wikipedia.org/wiki/%D0%91%D1%83%D1%84%D0%B5%D1%80 и сло\u{00AD}во\u{200B}тест", sourceAppName: "Safari", date: fakeNow)
        let foundPercentURL = PopupNavigationModel.runFilter(items: recoveredStore.items, tab: .all, query: "буфер словотест")
        assertTrue(!foundPercentURL.isEmpty, "Search must decode URL after stray '50%' and ignore soft-hyphen & ZWSP")

        // Deep search beyond 8 KB (needle at ~200 KB into a large blob!)
        let deepDoc = String(repeating: "Обычный абзац договора без совпадений. ", count: 3500) + " ТАЙНАЯ_ИГЛА_НА_50_СТРАНИЦЕ"
        recoveredStore.insertText(deepDoc, sourceAppName: "Word", date: fakeNow)
        recoveredStore.flushStorageSync()
        let deepHits = PopupNavigationModel.runFilter(
            items: recoveredStore.items,
            tab: .all,
            query: "тайная_игла_на_50_странице",
            deepBlobReader: { item in recoveredStore.readBlobTextForBackgroundSearch(item) }
        )
        assertTrue(deepHits.count == 1, "Deep search MUST find words far beyond the first 8,192 chars!")

        // ============================================================
        // 7. Quick Look Async & Monotonic Capture Order (closes 🔴 НВ-2 & 🟢 М-2!)
        // ============================================================
        let qlExp = DispatchSemaphore(value: 0)
        var qlLoadedLen = 0
        let tQLStart = CFAbsoluteTimeGetCurrent()
        recoveredStore.loadQuickLookTextAsync(for: deepHits[0], maxChars: 50_000) { payload in
            qlLoadedLen = payload.text.count
            qlExp.signal()
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        let qlMs = (CFAbsoluteTimeGetCurrent() - tQLStart) * 1000.0
        assertTrue(qlLoadedLen == 50_000, "Async Quick Look must return capped preview cleanly, got \(qlLoadedLen)")

        // Monotonic captureSequence order: seq 100 inserted AFTER seq 101 stays BELOW seq 101!
        let seqDir = URL(fileURLWithPath: "/tmp/cliphistory_seq_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: seqDir) }
        let seqStore = ClipboardStore(customDirectory: seqDir, overrideKey: testKey, disableSystemPasteboardAccess: true, nowProvider: { fakeNow })
        seqStore.insertText("Новее (seq 101)", sourceAppName: "Notes", date: fakeNow, sequence: 101)
        seqStore.insertText("Старше, но доехало позже (seq 100)", sourceAppName: "Preview", date: fakeNow, sequence: 100)
        assertTrue(seqStore.items[0].inlineText == "Новее (seq 101)", "Monotonic captureSequence must keep newer copy at top!")

        // ============================================================
        // 8. STRESS TEST: 300 Large Texts (60 MB) + Instant clearUnpinned() (< 50 ms, was 82.8s! closes 🔴 НВ-1!)
        // ============================================================
        let stressDir = URL(fileURLWithPath: "/tmp/cliphistory_stress21_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: stressDir) }
        let stressStore = ClipboardStore(
            customDirectory: stressDir,
            overrideKey: testKey,
            disableSystemPasteboardAccess: true,
            nowProvider: { fakeNow }
        )

        let chunk = String(repeating: "Договор поставки оборудования и услуг 2026. ", count: 2500) // ~200 KB UTF-8
        for i in 0..<305 {
            stressStore.insertText("ДОК-\(i) " + chunk, sourceAppName: "Word", date: fakeNow.addingTimeInterval(Double(i)))
        }
        stressStore.flushStorageSync()

        let tSearchStart = CFAbsoluteTimeGetCurrent()
        let hits = PopupNavigationModel.runFilter(items: stressStore.items, tab: .all, query: "док-150")
        let searchMs = (CFAbsoluteTimeGetCurrent() - tSearchStart) * 1000.0
        assertTrue(hits.count == 1 && searchMs < 50.0, "Stress search on 300 large texts must be <50ms, took \(String(format: "%.1f", searchMs))ms")

        let tSingleStart = CFAbsoluteTimeGetCurrent()
        stressStore.insertText("Короткая заметка", sourceAppName: "Notes", date: fakeNow.addingTimeInterval(400))
        let singleMs = (CFAbsoluteTimeGetCurrent() - tSingleStart) * 1000.0
        assertTrue(singleMs < 20.0, "Single copy UI latency must be <20ms, took \(String(format: "%.1f", singleMs))ms")

        // Measure clearUnpinned() on 300 large items (was 82,800 ms!)
        let tClearStart = CFAbsoluteTimeGetCurrent()
        stressStore.clearUnpinned()
        let clearMs = (CFAbsoluteTimeGetCurrent() - tClearStart) * 1000.0
        assertTrue(stressStore.items.isEmpty && clearMs < 50.0, "clearUnpinned() on 300 items must be <50ms, took \(String(format: "%.1f", clearMs))ms")

        // Layout-aware V keycode lookup
        let vKey = PasteService.virtualKeyCodeForPasteV()
        assertTrue(vKey < 128, "Virtual keycode for 'v' must be valid")

        // Onboarding & EN/RU localization switching via Localization.swift
        let prevLangOverride = AppLanguage.overrideCode
        defer { AppLanguage.overrideCode = prevLangOverride }
        AppLanguage.overrideCode = "en"
        assertTrue(!AppLanguage.isRussian, "AppLanguage.overrideCode='en' must switch to English")
        assertTrue(L10n.onboardingBetaBadge == "Open Beta" && !L10n.onboardingStep1Button.isEmpty && !L10n.onboardingStep2Button.isEmpty, "EN onboarding strings must be populated")
        assertTrue(L10n.hideOnScreenShare == "Ask macOS to hide this window (may not work)", "EN screen-sharing label must be honest")
        assertTrue(L10n.hideContents == "Hide contents", "EN hideContents label must match")
        assertTrue(L10n.hiddenContentVoiceOverLabel == "Hidden content", "EN hiddenContentVoiceOverLabel must match")
        AppLanguage.overrideCode = "ru"
        assertTrue(AppLanguage.isRussian, "AppLanguage.overrideCode='ru' must switch to Russian")
        assertTrue(L10n.onboardingBetaBadge == "Открытая бета" && !L10n.onboardingStep1Button.isEmpty && !L10n.onboardingStep2Button.isEmpty, "RU onboarding strings must be populated")
        assertTrue(L10n.hideOnScreenShare == "Просить macOS скрывать окно (может не сработать)", "RU screen-sharing label must be honest")
        assertTrue(L10n.hideContents == "Скрыть тексты", "RU hideContents label must match")
        assertTrue(L10n.hiddenContentVoiceOverLabel == "Содержимое скрыто", "RU hiddenContentVoiceOverLabel must match")
        AppLanguage.overrideCode = prevLangOverride

        // Hide contents setting persistence & T174 reveal rules (rules 1-5)
        let hideSuiteName = "com.getnulva.clipboard.test.hideContents.\(UUID().uuidString)"
        let hideDefaults = UserDefaults(suiteName: hideSuiteName)!
        defer { hideDefaults.removePersistentDomain(forName: hideSuiteName) }
        let settings1 = AppSettingsModel(defaults: hideDefaults)
        assertTrue(settings1.hideContents == false, "hideContents must default to false")
        settings1.hideContents = true
        let settings2 = AppSettingsModel(defaults: hideDefaults)
        assertTrue(settings2.hideContents == true, "hideContents=true must persist across app restarts")
        settings2.hideContents = false
        let settings3 = AppSettingsModel(defaults: hideDefaults)
        assertTrue(settings3.hideContents == false, "hideContents=false must persist across app restarts")

        assertTrue(!ClipContentMasking.shouldMask(hideContents: false, isHovered: false, pointerMoveRequired: true, isKeyboardRevealed: false), "Masking OFF never hides rows")
        assertTrue(ClipContentMasking.shouldMask(hideContents: true, isHovered: false, pointerMoveRequired: true, isKeyboardRevealed: false), "Masking ON hides unrevealed rows")
        assertTrue(ClipContentMasking.shouldMask(hideContents: true, isHovered: true, pointerMoveRequired: true, isKeyboardRevealed: false), "Stationary pointer on open MUST NOT reveal hovered row")
        assertTrue(!ClipContentMasking.shouldMask(hideContents: true, isHovered: true, pointerMoveRequired: false, isKeyboardRevealed: false), "Hovered row reveals once pointer has moved")
        assertTrue(!ClipContentMasking.shouldMask(hideContents: true, isHovered: false, pointerMoveRequired: true, isKeyboardRevealed: true), "Keyboard arrow navigation reveals targeted row")

        testT174_HideContentsRevealRules(testKey: testKey)

        // Dedicated Stage 1 regression suites (NV-1, NV-2, NV-3, NV-4, NV-6, NV-7)
        let nv1ClearMs = testNV1_ClearUnpinnedAndGiantTextNoFreeze(testKey: testKey)
        let nv2ImgMs = testNV2_QuickLookLargeTextAnd8KImageDownsampling(testKey: testKey)
        testNV3_PDFBombProtection(testKey: testKey)
        testNV4_KeychainDenialAndBackupProtection()
        testNV6_SystemPasteboardCleanupAndZeroSecretResidue(testKey: testKey)
        testNV7_PrivacyFilterAllCasesAndGraceWindow(testKey: testKey)

        // Dedicated T-074 v1.0/v1.1 Feature Suites (PasteQueue, URLSanitizer, TextTransformer, LocalOCRService)
        testV1_PasteQueue(testKey: testKey)
        testV1_URLSanitizer(testKey: testKey)
        let pdf3000Ms = testV1_TextTransformer()
        testV1_LocalOCRService(testKey: testKey)

        // Dedicated Stage 2 Neutral Identity & One-Time Keychain Migration Suite
        testStage2_NeutralIdentityAndKeychainMigration()

        print(String(
            format: "ALL_V21_TESTS_PASSED (%d checks | search 300x200KB: %.1fms | single copy: %.2fms | clearUnpinned(300+4.5MB PB): %.2fms | asyncQL 8K: %.1fms | asyncQL text: %.1fms | unwrapPDF 3000 lines: %.2fms)",
            passedChecks,
            searchMs,
            singleMs,
            nv1ClearMs,
            nv2ImgMs,
            qlMs,
            pdf3000Ms
        ))
    }
}
