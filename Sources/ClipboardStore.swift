import AppKit
import Combine
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

protocol PasteboardReadable {
    var availableTypes: [NSPasteboard.PasteboardType] { get }
    func readFileURLs() -> [URL]
    func readString(forType type: NSPasteboard.PasteboardType) -> String?
    func readData(forType type: NSPasteboard.PasteboardType) -> Data?
}

protocol SystemPasteboardControlling: PasteboardReadable {
    var changeCount: Int { get }
    @discardableResult func clearContents() -> Int
    @discardableResult func setString(_ string: String, forType dataType: NSPasteboard.PasteboardType) -> Bool
    @discardableResult func setData(_ data: Data?, forType dataType: NSPasteboard.PasteboardType) -> Bool
    @discardableResult func writeObjects(_ objects: [NSPasteboardWriting]) -> Bool
}

extension NSPasteboard: SystemPasteboardControlling {
    var availableTypes: [NSPasteboard.PasteboardType] {
        self.types ?? []
    }

    func readFileURLs() -> [URL] {
        (self.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    func readString(forType type: NSPasteboard.PasteboardType) -> String? {
        self.string(forType: type)
    }

    func readData(forType type: NSPasteboard.PasteboardType) -> Data? {
        self.data(forType: type)
    }
}

struct DeletedItemUndoRecord {
    let item: ClipItem
    let originalIndex: Int
    let textBlobData: Data?
    let rtfData: Data?
    let htmlData: Data?
    let imageData: Data?
    let thumbData: Data?
}

struct QuickLookTextPayload {
    let text: String
    let totalChars: Int
    let wasPreviewCapped: Bool
}

enum OCRActionOutcome: Equatable {
    case copied(text: String)
    case copiedSecretNotSaved(charCount: Int)
    case noTextFound
}

final class ClipboardStore: ObservableObject {
    @Published private(set) var items: [ClipItem] = []
    @Published private(set) var pasteboardAccessState: PasteboardAccessState = .allowed
    @Published private(set) var isKeychainLocked: Bool = false
    @Published private(set) var pausedUntil: Date? = nil
    @Published private(set) var canUndoDelete: Bool = false
    @Published private(set) var statusToast: String? = nil
    @Published var autoCleanTrackingURLs: Bool = false
    @Published var allowUniversalClipboard: Bool {
        didSet {
            UserDefaults.standard.set(allowUniversalClipboard, forKey: Self.universalClipboardKey)
        }
    }

    let pasteQueue: PasteQueue

    let maxUnpinnedItems: Int = 300
    let retentionInterval: TimeInterval = 3 * 24 * 60 * 60       // 3 days
    let maxUnpinnedMediaDiskBytes: Int = 500 * 1024 * 1024       // 500 MB quota (images + thumbs!)
    let maxStoredTextBytes: Int = 5 * 1024 * 1024                // 5 MB UTF-8 cap
    let inlineTextThresholdBytes: Int = 8 * 1024                 // 8 KB inline threshold
    let asyncTextThresholdBytes: Int = 256 * 1024                // Offload >256 KB text processing to background (НВ-1)
    let maxRichSidecarBytes: Int = 512 * 1024                    // 512 KB RTF/HTML cap
    let maxImageInputBytes: Int = 50 * 1024 * 1024               // 50 MB raw input guard
    let maxStoredImageBytes: Int = 30 * 1024 * 1024              // 30 MB stored image cap
    let maxImageDimension: Int = 16_384                          // PNG bomb dimension guard
    let maxImagePixels: Int = 64_000_000                         // 64 MP decompression guard

    private static let universalClipboardKey = "allowUniversalClipboard"
    private static let allowedImageExtensions = ["png.enc", "jpg.enc"]

    private let baseDirectory: URL
    private let imagesDirectory: URL
    private let thumbsDirectory: URL
    private let blobsDirectory: URL
    private let metadataFileURL: URL
    private let metadataBackupURL: URL
    private let legacyHistoryURL: URL

    private var crypto: CryptoStorage
    private let overrideKey: SymmetricKey?
    private let keychainProvider: KeychainKeyProviding
    private let keychainService: String
    private let legacyKeychainService: String?
    private let pasteboard: SystemPasteboardControlling?
    private let disableSystemPasteboardAccess: Bool
    private let frontmostAppProvider: () -> (name: String?, bundleID: String?)
    private let nowProvider: () -> Date

    private let workerQueue = DispatchQueue(label: "com.getnulva.clipboard.worker", qos: .userInitiated)
    private let storageQueue = DispatchQueue(label: "com.getnulva.clipboard.storage", qos: .utility)

    private var pollTimer: Timer?
    private var cleanupTimer: Timer?
    private var undoExpireTimer: Timer?
    private var pauseTimer: Timer?
    private var statusToastTimer: Timer?
    private var appNapActivity: NSObjectProtocol?
    private var workspaceObservers: [NSObjectProtocol] = []

    private var lastChangeCount: Int = 0
    private var lastCapturedHash: String?
    private var lastExternalAppName: String?
    private var lastExternalBundleID: String?
    private var lastIgnoredAppDeactivatedAt: Date?
    private var captureCounter: UInt64 = 0
    private var pendingUndo: DeletedItemUndoRecord?
    private var pendingSaveWorkItem: DispatchWorkItem?
    private var hasPendingMetadataSave: Bool = false
    private var pendingSyncBackupNow: Bool = false
    private var pendingPreserveBackup: Bool = false
    private var hadUnrecoveredCorruption: Bool = false

    private let thumbnailCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 120
        c.totalCostLimit = 32 * 1024 * 1024 // 32 MB strict RAM cap
        return c
    }()

    private static let bitmapImageTypes: [NSPasteboard.PasteboardType] = [
        .png,
        .tiff,
        NSPasteboard.PasteboardType("public.jpeg"),
        NSPasteboard.PasteboardType("org.webmproject.webp"),
        NSPasteboard.PasteboardType("public.heic"),
        NSPasteboard.PasteboardType("public.avif")
    ]

    // Note: com.apple.flat-rtfd intentionally REMOVED so inline images from Apple Notes are captured properly (closes НВ-5!)
    private static let officeDominantTypes: Set<NSPasteboard.PasteboardType> = [
        .tabularText,
        NSPasteboard.PasteboardType("com.microsoft.excel.biff12"),
        NSPasteboard.PasteboardType("com.microsoft.excel.biff8"),
        NSPasteboard.PasteboardType("com.microsoft.Object-Descriptor"),
        NSPasteboard.PasteboardType("com.microsoft.Link-Source-Descriptor"),
        NSPasteboard.PasteboardType("com.microsoft.word.doc"),
        NSPasteboard.PasteboardType("com.microsoft.powerpoint.slide"),
        NSPasteboard.PasteboardType("com.apple.iWork.TSPNativeData"),
        NSPasteboard.PasteboardType("com.apple.iWork.TSPNativeMetadata"),
        NSPasteboard.PasteboardType("org.openxmlformats.spreadsheetml.sheet"),
        NSPasteboard.PasteboardType("org.openxmlformats.wordprocessingml.document")
    ]

    private static let vectorAppBundleIDs: Set<String> = [
        "com.apple.iWork.Keynote",
        "com.apple.Preview",
        "com.figma.Desktop",
        "com.bohemiancoding.sketch3",
        "com.adobe.illustrator"
    ]

    var isPaused: Bool {
        guard let until = pausedUntil else { return false }
        return nowProvider() < until
    }

    init(
        customDirectory: URL? = nil,
        overrideKey: SymmetricKey? = nil,
        simulateKeychainDenied: Bool = false,
        keychainProvider: KeychainKeyProviding = SystemKeychainProvider(),
        keychainService: String = CryptoStorage.keychainService,
        legacyKeychainService: String? = CryptoStorage.environmentLegacyKeychainService(),
        pasteboard: SystemPasteboardControlling? = nil,
        disableSystemPasteboardAccess: Bool = false,
        frontmostAppProvider: (() -> (name: String?, bundleID: String?))? = nil,
        nowProvider: @escaping () -> Date = { Date() },
        pasteQueue: PasteQueue = PasteQueue(),
        autoCleanTrackingURLs: Bool = false
    ) {
        let fm = FileManager.default
        self.pasteQueue = pasteQueue
        self.autoCleanTrackingURLs = autoCleanTrackingURLs
        if let customDirectory {
            self.baseDirectory = customDirectory
        } else {
            let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.baseDirectory = appSupport.appendingPathComponent("ClipHistory", isDirectory: true)
        }
        self.imagesDirectory = baseDirectory.appendingPathComponent("images", isDirectory: true)
        self.thumbsDirectory = baseDirectory.appendingPathComponent("thumbs", isDirectory: true)
        self.blobsDirectory = baseDirectory.appendingPathComponent("blobs", isDirectory: true)
        self.metadataFileURL = baseDirectory.appendingPathComponent("metadata.enc")
        self.metadataBackupURL = baseDirectory.appendingPathComponent("metadata.prev.enc")
        self.legacyHistoryURL = baseDirectory.appendingPathComponent("history.json")
        self.overrideKey = overrideKey
        self.keychainProvider = keychainProvider
        self.keychainService = keychainService
        self.legacyKeychainService = legacyKeychainService
        if let pasteboard {
            self.pasteboard = pasteboard
            self.disableSystemPasteboardAccess = false
        } else if disableSystemPasteboardAccess {
            self.pasteboard = nil
            self.disableSystemPasteboardAccess = true
        } else {
            self.pasteboard = NSPasteboard.general
            self.disableSystemPasteboardAccess = false
        }
        self.frontmostAppProvider = frontmostAppProvider ?? {
            let front = NSWorkspace.shared.frontmostApplication
            return (front?.localizedName, front?.bundleIdentifier)
        }
        self.nowProvider = nowProvider
        self.allowUniversalClipboard = UserDefaults.standard.bool(forKey: Self.universalClipboardKey)
        self.lastChangeCount = self.pasteboard?.changeCount ?? 0

        CryptoStorage.hardenDirectory(baseDirectory)
        CryptoStorage.hardenSubdirectory(imagesDirectory)
        CryptoStorage.hardenSubdirectory(thumbsDirectory)
        CryptoStorage.hardenSubdirectory(blobsDirectory)

        let initializedCrypto = CryptoStorage(
            baseDirectory: baseDirectory,
            overrideKey: overrideKey,
            simulateKeychainDenied: simulateKeychainDenied,
            keychainProvider: keychainProvider,
            keychainService: keychainService,
            legacyKeychainService: legacyKeychainService
        )
        self.crypto = initializedCrypto
        self.isKeychainLocked = initializedCrypto.isKeyAccessBlocked

        if initializedCrypto.isKeyAccessBlocked {
            // Protect existing encrypted history completely! Do NOT overwrite or delete anything!
            self.hadUnrecoveredCorruption = true
        } else {
            loadFromDiskWithRecovery()
            let maxSeq = items.compactMap(\.captureSequence).max() ?? 0
            captureCounter = max(maxSeq, UInt64(items.count))
            pruneExpiredAndExcess(saveIfChanged: true)
            if !hadUnrecoveredCorruption {
                cleanupOrphanFilesAsync()
            }
        }
    }

    func retryKeychainUnlock() {
        let retried = CryptoStorage(
            baseDirectory: baseDirectory,
            overrideKey: overrideKey,
            keychainProvider: keychainProvider,
            keychainService: keychainService,
            legacyKeychainService: legacyKeychainService
        )
        guard !retried.isKeyAccessBlocked else {
            isKeychainLocked = true
            return
        }
        crypto = retried
        isKeychainLocked = false
        hadUnrecoveredCorruption = false
        loadFromDiskWithRecovery()
        let maxSeq = items.compactMap(\.captureSequence).max() ?? 0
        captureCounter = max(maxSeq, UInt64(items.count))
        pruneExpiredAndExcess(saveIfChanged: true)
        if !hadUnrecoveredCorruption {
            cleanupOrphanFilesAsync()
        }
    }

    // MARK: - Monitoring Lifecycle

    func startMonitoring() {
        guard let pb = pasteboard, !disableSystemPasteboardAccess else { return }
        lastChangeCount = pb.changeCount
        updateTrackedFrontmostApp(NSWorkspace.shared.frontmostApplication)
        refreshPasteboardAccessState()

        if appNapActivity == nil {
            appNapActivity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep],
                reason: "Monitor clipboard changes"
            )
        }

        pollTimer?.invalidate()
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            self?.checkPasteboard()
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer

        cleanupTimer?.invalidate()
        let cleaner = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            self?.pruneExpiredAndExcess(saveIfChanged: true)
        }
        cleaner.tolerance = 10
        RunLoop.main.add(cleaner, forMode: .common)
        cleanupTimer = cleaner

        let wsCenter = NSWorkspace.shared.notificationCenter
        let actObs = wsCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                self?.updateTrackedFrontmostApp(app)
            }
        }
        let deactObs = wsCenter.addObserver(
            forName: NSWorkspace.didDeactivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self else { return }
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               PrivacyFilter.shouldIgnoreSourceApp(bundleIdentifier: app.bundleIdentifier) {
                self.lastIgnoredAppDeactivatedAt = self.nowProvider()
            }
        }
        let wakeObs = wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.pruneExpiredAndExcess(saveIfChanged: true)
            self?.refreshPasteboardAccessState()
            self?.checkPasteboard()
        }
        workspaceObservers = [actObs, deactObs, wakeObs]
    }

    func stopMonitoring() {
        pollTimer?.invalidate()
        pollTimer = nil
        cleanupTimer?.invalidate()
        cleanupTimer = nil
        pauseTimer?.invalidate()
        pauseTimer = nil
        statusToastTimer?.invalidate()
        statusToastTimer = nil
        if let act = appNapActivity {
            ProcessInfo.processInfo.endActivity(act)
            appNapActivity = nil
        }
        let wsCenter = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            wsCenter.removeObserver(obs)
        }
        workspaceObservers.removeAll()
        flushStorageSync()
    }

    func showStatusToast(_ message: String, duration: TimeInterval = 3.5) {
        statusToastTimer?.invalidate()
        statusToast = message
        let timer = Timer(timeInterval: duration, repeats: false) { [weak self] _ in
            self?.statusToast = nil
            self?.statusToastTimer = nil
        }
        RunLoop.main.add(timer, forMode: .common)
        statusToastTimer = timer
    }

    func clearStatusToast() {
        statusToastTimer?.invalidate()
        statusToastTimer = nil
        statusToast = nil
    }

    func pauseFor15Minutes() {
        let until = nowProvider().addingTimeInterval(15 * 60)
        pausedUntil = until
        pauseTimer?.invalidate()
        let t = Timer(timeInterval: 15 * 60, repeats: false) { [weak self] _ in
            self?.resumeCapture()
        }
        RunLoop.main.add(t, forMode: .common)
        pauseTimer = t
    }

    func resumeCapture() {
        pauseTimer?.invalidate()
        pauseTimer = nil
        statusToastTimer?.invalidate()
        statusToastTimer = nil
        pausedUntil = nil
        if let pb = pasteboard, !disableSystemPasteboardAccess {
            lastChangeCount = pb.changeCount
        }
    }

    func refreshPasteboardAccessState() {
        guard !disableSystemPasteboardAccess, pasteboard is NSPasteboard else {
            pasteboardAccessState = .allowed
            return
        }
        if #available(macOS 15.4, *) {
            switch NSPasteboard.general.accessBehavior {
            case .alwaysAllow:
                pasteboardAccessState = .allowed
            case .alwaysDeny:
                pasteboardAccessState = .denied
            case .ask:
                pasteboardAccessState = .ask
            case .default:
                pasteboardAccessState = .allowed
            @unknown default:
                pasteboardAccessState = .allowed
            }
        } else {
            pasteboardAccessState = .allowed
        }
    }

    func openPasteboardPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard") {
            NSWorkspace.shared.open(url)
        } else if let fallback = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy") {
            NSWorkspace.shared.open(fallback)
        }
    }

    private func updateTrackedFrontmostApp(_ app: NSRunningApplication?) {
        guard let app, app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        if PrivacyFilter.shouldIgnoreSourceApp(bundleIdentifier: lastExternalBundleID),
           !PrivacyFilter.shouldIgnoreSourceApp(bundleIdentifier: app.bundleIdentifier) {
            lastIgnoredAppDeactivatedAt = nowProvider()
        }
        lastExternalAppName = app.localizedName
        lastExternalBundleID = app.bundleIdentifier
    }

    func noteExternalAppDeactivated(bundleIdentifier: String?) {
        if PrivacyFilter.shouldIgnoreSourceApp(bundleIdentifier: bundleIdentifier) {
            lastIgnoredAppDeactivatedAt = nowProvider()
        }
    }

    private func isInsidePasswordManagerGraceWindow() -> Bool {
        guard let deactivated = lastIgnoredAppDeactivatedAt else { return false }
        let elapsed = nowProvider().timeIntervalSince(deactivated)
        return elapsed >= 0 && elapsed < 1.5
    }

    // MARK: - Pasteboard Polling & Smart Capture

    func checkPasteboard() {
        guard let pb = pasteboard, !disableSystemPasteboardAccess, !isKeychainLocked else { return }
        let currentCount = pb.changeCount
        guard currentCount != lastChangeCount else { return }
        lastChangeCount = currentCount

        // Reset lastCapturedHash immediately on any external clipboard change so deleting an older item
        // NEVER wipes a skipped password/secret from the live system pasteboard.
        lastCapturedHash = nil

        if isPaused { return }

        refreshPasteboardAccessState()
        // In .denied or .ask mode, avoid spamming programmatic reads in background.
        if pasteboardAccessState == .denied || pasteboardAccessState == .ask {
            return
        }

        let frontInfo = frontmostAppProvider()
        let sourceBundleID: String?
        let sourceAppName: String?
        if let bid = frontInfo.bundleID, bid != Bundle.main.bundleIdentifier {
            if PrivacyFilter.shouldIgnoreSourceApp(bundleIdentifier: lastExternalBundleID),
               !PrivacyFilter.shouldIgnoreSourceApp(bundleIdentifier: bid) {
                lastIgnoredAppDeactivatedAt = nowProvider()
            }
            sourceBundleID = bid
            sourceAppName = frontInfo.name
            lastExternalBundleID = bid
            lastExternalAppName = frontInfo.name
        } else {
            sourceBundleID = lastExternalBundleID
            sourceAppName = lastExternalAppName
        }

        if PrivacyFilter.shouldIgnoreSourceApp(bundleIdentifier: sourceBundleID) || isInsidePasswordManagerGraceWindow() {
            return
        }

        captureFromPasteboard(pb, sourceAppName: sourceAppName, sourceBundleID: sourceBundleID)
    }

    private func nextCaptureSequence() -> UInt64 {
        captureCounter += 1
        return captureCounter
    }

    func captureFromPasteboard(_ pb: PasteboardReadable, sourceAppName: String?, sourceBundleID: String? = nil) {
        guard !isKeychainLocked else { return }
        // Clear tracked hash up front so skipped secrets / ignored apps never leave stale hash pointing at an older item.
        lastCapturedHash = nil
        let types = pb.availableTypes
        guard !types.isEmpty else { return }

        if PrivacyFilter.shouldIgnorePasteboard(types: types, allowUniversalClipboard: allowUniversalClipboard) {
            return
        }
        if PrivacyFilter.shouldIgnoreSourceApp(bundleIdentifier: sourceBundleID) || isInsidePasswordManagerGraceWindow() {
            return
        }

        let seq = nextCaptureSequence()
        let hasDirectBitmap = types.contains(where: { Self.bitmapImageTypes.contains($0) })

        // 1. Finder files / folders (.fileURL) — NEVER treat real folders as Telegram cache! (closes НВ-10 & К-3!)
        if types.contains(.fileURL) {
            let urls = pb.readFileURLs()
            if !urls.isEmpty {
                if urls.count == 1, hasDirectBitmap, Self.isTemporaryMessengerCacheFile(urls[0]) {
                    if let rawImage = Self.extractRawImagePayload(from: pb, maxBytes: maxImageInputBytes) {
                        processImagePayloadAsync(rawImage, sourceAppName: sourceAppName, sequence: seq)
                        return
                    }
                }
                let paths = urls.map { $0.path }
                insertFiles(paths, sourceAppName: sourceAppName, sequence: seq)
                return
            }
        }

        // 2. Office / Tabular / Rich Text vs Bitmap / Vector Image priority (closes К-1 & НВ-5!)
        let hasOfficeType = types.contains(where: { Self.officeDominantTypes.contains($0) })
        let hasRTFOrHTML = types.contains(.rtf) || types.contains(.html)
        let firstTextIndex = types.firstIndex(of: .string)
        let firstBitmapIndex = types.firstIndex(where: { Self.bitmapImageTypes.contains($0) })
        let firstPDFIndex = types.firstIndex(of: .pdf)

        let plainString = pb.readString(forType: .string)
        // O(1) scan ignoring whitespace and Apple Notes Object Replacement Characters (U+FFFC/U+FFFD)
        // without copying giant 10-100 MB strings on the main thread.
        let hasNonEmptyString = Self.hasMeaningfulText(plainString)

        // 2a. Vector PDF preference for Keynote / Preview / Figma when no text & no PNG (closes НВ-5 & В-6!)
        let isVectorApp = sourceBundleID.map { Self.vectorAppBundleIDs.contains($0) } ?? false
        if !hasNonEmptyString, !hasOfficeType, !types.contains(.png), let pdfIdx = firstPDFIndex {
            let pdfBeforeTiff = (firstBitmapIndex == nil) || (pdfIdx < firstBitmapIndex!)
            if (isVectorApp || pdfBeforeTiff), let pdfData = pb.readData(forType: .pdf), pdfData.count <= maxImageInputBytes {
                processPDFPayloadAsync(pdfData, sourceAppName: sourceAppName, sequence: seq)
                return
            }
        }

        // 2b. Bitmap image wins when no office types exist AND either no meaningful text OR bare http/blob/data:image URL
        let shouldPreferImage: Bool = {
            guard hasDirectBitmap else { return false }
            if hasOfficeType { return false }
            if !hasNonEmptyString { return true }
            if !types.contains(.rtf), let s = plainString, ClipItem.isBareWebOrImageURL(s) {
                return true
            }
            if let imgIdx = firstBitmapIndex, let txtIdx = firstTextIndex, imgIdx < txtIdx, !hasRTFOrHTML {
                return true
            }
            return false
        }()

        if shouldPreferImage, let rawImage = Self.extractRawImagePayload(from: pb, maxBytes: maxImageInputBytes) {
            processImagePayloadAsync(rawImage, sourceAppName: sourceAppName, sequence: seq)
            return
        }

        // 3. Text (plain + optional RTF/HTML sidecar) — offload giant texts (>256 KB) off main thread! (closes НВ-1!)
        if hasNonEmptyString, let rawText = plainString {
            let rtfData = hasRTFOrHTML ? pb.readData(forType: .rtf).flatMap { $0.count <= maxRichSidecarBytes ? $0 : nil } : nil
            let htmlData = hasRTFOrHTML ? pb.readData(forType: .html).flatMap { $0.count <= maxRichSidecarBytes ? $0 : nil } : nil
            if rawText.utf8.count > asyncTextThresholdBytes {
                processLargeTextAsync(rawText, rtfData: rtfData, htmlData: htmlData, sourceAppName: sourceAppName, sequence: seq)
            } else {
                insertText(
                    rawText,
                    rtfData: rtfData,
                    htmlData: htmlData,
                    sourceAppName: sourceAppName,
                    sequence: seq,
                    syncCleanedURLToPasteboard: true
                )
            }
            return
        }

        // 4. Fallback: RTF / URL without .string
        if let rtfData = pb.readData(forType: .rtf),
           let attr = NSAttributedString(rtf: rtfData, documentAttributes: nil) {
            let extracted = attr.string
            let cleanExtracted = extracted
                .replacingOccurrences(of: "\u{FFFC}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanExtracted.isEmpty {
                insertText(
                    extracted,
                    rtfData: rtfData.count <= maxRichSidecarBytes ? rtfData : nil,
                    htmlData: nil,
                    sourceAppName: sourceAppName,
                    sequence: seq,
                    syncCleanedURLToPasteboard: true
                )
                return
            }
        }
        if let urlStr = pb.readString(forType: .URL), !urlStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            insertText(urlStr, sourceAppName: sourceAppName, sequence: seq, syncCleanedURLToPasteboard: true)
            return
        }

        // 5. Fallback: Bitmap image or Vector PDF
        if let rawImage = Self.extractRawImagePayload(from: pb, maxBytes: maxImageInputBytes) {
            processImagePayloadAsync(rawImage, sourceAppName: sourceAppName, sequence: seq)
            return
        }
        if let pdfData = pb.readData(forType: .pdf), pdfData.count <= maxImageInputBytes {
            processPDFPayloadAsync(pdfData, sourceAppName: sourceAppName, sequence: seq)
        }
    }

    // MARK: - Insert Text (Sync for <= 256 KB, Async on workerQueue for > 256 KB)

    private struct PreparedTextPayload {
        let storedText: String
        let hash: String
        let wasTruncated: Bool
        let originalBytes: Int
        let preview: String
        let searchIdx: String
        let lineCount: Int
        let charCount: Int
        let isLink: Bool
        let isRTL: Bool
        let isOTP: Bool
        let originalURL: String?
        let cleanedTrackingCount: Int?
    }

    private static func prepareTextPayload(
        _ text: String,
        maxStoredTextBytes: Int,
        autoCleanTrackingURLs: Bool = false
    ) -> PreparedTextPayload? {
        guard hasMeaningfulText(text, ignoreObjectReplacement: false) else { return nil }
        if PrivacyFilter.containsBlockedSecret(text) { return nil }

        var effectiveText = text
        var originalURL: String? = nil
        var cleanedTrackingCount: Int? = nil

        if autoCleanTrackingURLs, let cleanResult = URLSanitizer.clean(text) {
            effectiveText = cleanResult.cleanedURL
            originalURL = cleanResult.originalURL
            cleanedTrackingCount = cleanResult.removedCount
        }

        let normalizedForDedup = TextSearch.normalizeForDeduplication(effectiveText)
        let hash = HashHelper.sha256(normalizedForDedup)
        let truncated = TextSearch.truncateUTF8(effectiveText, maxBytes: maxStoredTextBytes)
        let storedText = truncated.result

        return PreparedTextPayload(
            storedText: storedText,
            hash: hash,
            wasTruncated: truncated.wasTruncated,
            originalBytes: truncated.originalBytes,
            preview: makePreviewText(storedText),
            searchIdx: TextSearch.normalizeForSearch(storedText),
            lineCount: countLines(storedText),
            charCount: storedText.count,
            isLink: ClipItem.detectLink(storedText),
            isRTL: TextSearch.isPrimaryRTL(storedText),
            isOTP: PrivacyFilter.isLikelyOneTimeCode(storedText),
            originalURL: originalURL,
            cleanedTrackingCount: cleanedTrackingCount
        )
    }

    private func processLargeTextAsync(
        _ text: String,
        rtfData: Data?,
        htmlData: Data?,
        sourceAppName: String?,
        sequence: UInt64
    ) {
        let captureDate = nowProvider()
        let maxBytes = maxStoredTextBytes
        workerQueue.async { [weak self] in
            let prepared = autoreleasepool {
                Self.prepareTextPayload(text, maxStoredTextBytes: maxBytes, autoCleanTrackingURLs: false)
            }
            guard let prepared else {
                DispatchQueue.main.async {
                    self?.lastCapturedHash = nil
                }
                return
            }
            DispatchQueue.main.async {
                self?.commitPreparedText(
                    prepared,
                    rtfData: rtfData,
                    htmlData: htmlData,
                    sourceAppName: sourceAppName,
                    date: captureDate,
                    sequence: sequence,
                    syncCleanedURLToPasteboard: false
                )
            }
        }
    }

    func insertText(
        _ text: String,
        rtfData: Data? = nil,
        htmlData: Data? = nil,
        sourceAppName: String?,
        date: Date? = nil,
        sequence: UInt64? = nil,
        syncCleanedURLToPasteboard: Bool = false
    ) {
        guard !isKeychainLocked else { return }
        guard let prepared = Self.prepareTextPayload(
            text,
            maxStoredTextBytes: maxStoredTextBytes,
            autoCleanTrackingURLs: autoCleanTrackingURLs
        ) else {
            lastCapturedHash = nil
            return
        }
        let seq = sequence ?? nextCaptureSequence()
        commitPreparedText(
            prepared,
            rtfData: rtfData,
            htmlData: htmlData,
            sourceAppName: sourceAppName,
            date: date ?? nowProvider(),
            sequence: seq,
            syncCleanedURLToPasteboard: syncCleanedURLToPasteboard
        )
    }

    private func commitPreparedText(
        _ prepared: PreparedTextPayload,
        rtfData: Data?,
        htmlData: Data?,
        sourceAppName: String?,
        date: Date,
        sequence: UInt64,
        syncCleanedURLToPasteboard: Bool
    ) {
        guard !isKeychainLocked else { return }
        lastCapturedHash = prepared.hash

        if let existingIdx = items.firstIndex(where: { $0.kind == .text && $0.contentHash == prepared.hash }) {
            var updated = items.remove(at: existingIdx)
            updated.createdAt = date
            updated.captureSequence = sequence
            if let sourceAppName, !sourceAppName.isEmpty {
                updated.sourceAppName = sourceAppName
            }
            let wasURLCleaned = (prepared.cleanedTrackingCount ?? 0) > 0
            if let orig = prepared.originalURL, let count = prepared.cleanedTrackingCount {
                updated.originalURL = orig
                updated.cleanedTrackingCount = count
            }
            if updated.isOneTimeCode && !updated.isPinned {
                updated.expiresAt = date.addingTimeInterval(60)
            }
            if wasURLCleaned {
                // Drop RTF/HTML sidecars on cleaned URLs so rich <a href> never leaks stripped trackers.
                if let oldRtf = SafeFileName.validatedUUIDFilename(updated.rtfFilename, ext: "rtf.enc") {
                    removeSingleFileAsync(oldRtf, in: blobsDirectory)
                }
                updated.rtfFilename = nil
                if let oldHtml = SafeFileName.validatedUUIDFilename(updated.htmlFilename, ext: "html.enc") {
                    removeSingleFileAsync(oldHtml, in: blobsDirectory)
                }
                updated.htmlFilename = nil
            } else {
                // Refresh RTF/HTML formatting on duplicate re-copy (closes З-3!)
                if let rtfData, !rtfData.isEmpty {
                    let oldRtf = SafeFileName.validatedUUIDFilename(updated.rtfFilename, ext: "rtf.enc")
                    let fname = SafeFileName.makeUUIDFilename(id: UUID(), ext: "rtf.enc")
                    updated.rtfFilename = fname
                    writeEncryptedBlobAsync(rtfData, filename: fname, in: blobsDirectory)
                    if let oldRtf { removeSingleFileAsync(oldRtf, in: blobsDirectory) }
                }
                if let htmlData, !htmlData.isEmpty {
                    let oldHtml = SafeFileName.validatedUUIDFilename(updated.htmlFilename, ext: "html.enc")
                    let fname = SafeFileName.makeUUIDFilename(id: UUID(), ext: "html.enc")
                    updated.htmlFilename = fname
                    writeEncryptedBlobAsync(htmlData, filename: fname, in: blobsDirectory)
                    if let oldHtml { removeSingleFileAsync(oldHtml, in: blobsDirectory) }
                }
            }
            insertOrderedBySequence(updated)
            if pasteQueue.isRecording {
                pasteQueue.enqueue(updated.id)
            }
            if syncCleanedURLToPasteboard && prepared.cleanedTrackingCount != nil {
                writeTextToPasteboardWithSelfWriteGuard(prepared.storedText, contentHash: prepared.hash)
            }
            scheduleSaveMetadata()
            return
        }

        let id = UUID()
        let storedBytes = prepared.storedText.utf8.count
        var inlineText: String? = nil
        var blobFilename: String? = nil

        if storedBytes <= inlineTextThresholdBytes {
            inlineText = prepared.storedText
        } else {
            let fname = SafeFileName.makeUUIDFilename(id: id, ext: "txt.enc")
            blobFilename = fname
            let blobBytes = Data(prepared.storedText.utf8)
            writeEncryptedBlobAsync(blobBytes, filename: fname, in: blobsDirectory)
        }

        let wasURLCleaned = (prepared.cleanedTrackingCount ?? 0) > 0

        var rtfFilename: String? = nil
        if !wasURLCleaned, let rtfData, !rtfData.isEmpty {
            let fname = SafeFileName.makeUUIDFilename(id: UUID(), ext: "rtf.enc")
            rtfFilename = fname
            writeEncryptedBlobAsync(rtfData, filename: fname, in: blobsDirectory)
        }

        var htmlFilename: String? = nil
        if !wasURLCleaned, let htmlData, !htmlData.isEmpty {
            let fname = SafeFileName.makeUUIDFilename(id: UUID(), ext: "html.enc")
            htmlFilename = fname
            writeEncryptedBlobAsync(htmlData, filename: fname, in: blobsDirectory)
        }

        let expiresAt: Date? = prepared.isOTP ? date.addingTimeInterval(60) : nil

        let newItem = ClipItem(
            id: id,
            kind: .text,
            previewText: prepared.preview,
            searchableIndex: prepared.searchIdx,
            inlineText: inlineText,
            textBlobFilename: blobFilename,
            rtfFilename: rtfFilename,
            htmlFilename: htmlFilename,
            imageFilename: nil,
            thumbFilename: nil,
            imageWidth: nil,
            imageHeight: nil,
            imageByteSize: nil,
            thumbByteSize: nil,
            imageFormat: nil,
            filePaths: nil,
            charCount: prepared.charCount,
            lineCount: prepared.lineCount,
            isLink: prepared.isLink,
            isRTL: prepared.isRTL,
            isTruncated: prepared.wasTruncated,
            originalByteCount: prepared.wasTruncated ? prepared.originalBytes : nil,
            isOneTimeCode: prepared.isOTP,
            expiresAt: expiresAt,
            sourceAppName: sourceAppName,
            createdAt: date,
            captureSequence: sequence,
            isPinned: false,
            contentHash: prepared.hash,
            sourcePayloadHash: nil,
            originalURL: prepared.originalURL,
            cleanedTrackingCount: prepared.cleanedTrackingCount
        )

        insertOrderedBySequence(newItem)
        if pasteQueue.isRecording {
            pasteQueue.enqueue(newItem.id)
        }
        if syncCleanedURLToPasteboard && prepared.cleanedTrackingCount != nil {
            writeTextToPasteboardWithSelfWriteGuard(prepared.storedText, contentHash: prepared.hash)
        }
        pruneExpiredAndExcess(saveIfChanged: false)
        scheduleSaveMetadata()
    }

    // MARK: - Insert Finder Files

    func insertFiles(_ paths: [String], sourceAppName: String?, date: Date? = nil, sequence: UInt64? = nil) {
        guard !isKeychainLocked else { return }
        let cleaned = paths.filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { return }

        let itemDate = date ?? nowProvider()
        let seq = sequence ?? nextCaptureSequence()
        let canonicalKey = cleaned.map { $0.precomposedStringWithCanonicalMapping }.joined(separator: "\n")
        let hash = HashHelper.sha256("FILES:" + canonicalKey)
        lastCapturedHash = hash

        if let existingIdx = items.firstIndex(where: { $0.kind == .files && $0.contentHash == hash }) {
            var updated = items.remove(at: existingIdx)
            updated.createdAt = itemDate
            updated.captureSequence = seq
            if let sourceAppName, !sourceAppName.isEmpty {
                updated.sourceAppName = sourceAppName
            }
            insertOrderedBySequence(updated)
            if pasteQueue.isRecording {
                pasteQueue.enqueue(updated.id)
            }
            scheduleSaveMetadata()
            return
        }

        let displayNames = cleaned.map { URL(fileURLWithPath: $0).lastPathComponent }
        let preview: String
        if displayNames.count == 1 {
            preview = displayNames[0]
        } else {
            let head = displayNames.prefix(3).joined(separator: ", ")
            preview = displayNames.count > 3 ? "\(head) (+\(displayNames.count - 3))" : head
        }

        let searchText = TextSearch.normalizeForSearch(displayNames.joined(separator: " ") + " " + cleaned.joined(separator: " "))

        let newItem = ClipItem(
            id: UUID(),
            kind: .files,
            previewText: preview,
            searchableIndex: searchText,
            inlineText: nil,
            textBlobFilename: nil,
            rtfFilename: nil,
            htmlFilename: nil,
            imageFilename: nil,
            thumbFilename: nil,
            imageWidth: nil,
            imageHeight: nil,
            imageByteSize: nil,
            thumbByteSize: nil,
            imageFormat: nil,
            filePaths: cleaned,
            charCount: nil,
            lineCount: nil,
            isLink: false,
            isRTL: TextSearch.isPrimaryRTL(preview),
            isTruncated: false,
            originalByteCount: nil,
            isOneTimeCode: false,
            expiresAt: nil,
            sourceAppName: sourceAppName,
            createdAt: itemDate,
            captureSequence: seq,
            isPinned: false,
            contentHash: hash
        )

        insertOrderedBySequence(newItem)
        if pasteQueue.isRecording {
            pasteQueue.enqueue(newItem.id)
        }
        pruneExpiredAndExcess(saveIfChanged: false)
        scheduleSaveMetadata()
    }

    // MARK: - Insert Image (EXIF Upright + Retina 2x DPI + 8K JPEG Fallback + Compact JPEG Thumbs)

    struct DecodedImageBundle {
        let imageData: Data
        let format: String        // "png" or "jpeg"
        let thumbData: Data
        let width: Int
        let height: Int
    }

    /// Validates header BEFORE decoding pixels (PNG bomb guard), bakes EXIF orientation upright (iPhone portrait!),
    /// preserves Retina 2x DPI (144 DPI TIFF screenshots!), falls back to 0.90 JPEG for huge noisy 8K photos,
    /// and creates compact thumbnails (JPEG 0.82 for opaque, PNG for transparent). (closes К-5, НВ-5, М-1!)
    static func safeDecodeAndThumb(
        rawData: Data,
        isAlreadyPNG: Bool,
        maxDimension: Int = 16_384,
        maxPixels: Int = 64_000_000,
        maxStoredImageBytes: Int = 30 * 1024 * 1024
    ) -> DecodedImageBundle? {
        autoreleasepool {
            guard let source = CGImageSourceCreateWithData(rawData as CFData, nil) else {
                return nil
            }
            guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let rawW = props[kCGImagePropertyPixelWidth] as? Int,
                  let rawH = props[kCGImagePropertyPixelHeight] as? Int else {
                return nil
            }

            // Decompression bomb guard BEFORE full pixel allocation!
            guard rawW > 0, rawH > 0,
                  rawW <= maxDimension, rawH <= maxDimension,
                  rawW * rawH <= maxPixels else {
                return nil
            }

            let orientation = (props[kCGImagePropertyOrientation] as? Int)
                ?? ((props[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFOrientation] as? Int)
                ?? 1
            let hasAlpha = (props[kCGImagePropertyHasAlpha] as? Bool) ?? false

            // Extract DPI (preserves 144 DPI Retina 2x screenshots from TIFF/PNG — closes НВ-5!)
            let tiffDict = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
            var dpiX = (props[kCGImagePropertyDPIWidth] as? Double)
                ?? (tiffDict?[kCGImagePropertyTIFFXResolution] as? Double)
            var dpiY = (props[kCGImagePropertyDPIHeight] as? Double)
                ?? (tiffDict?[kCGImagePropertyTIFFYResolution] as? Double)

            if (dpiX == nil || dpiY == nil), let rep = NSBitmapImageRep(data: rawData),
               rep.pixelsWide > 0, rep.pixelsHigh > 0, rep.size.width > 0, rep.size.height > 0 {
                let inferredX = (Double(rep.pixelsWide) / Double(rep.size.width)) * 72.0
                let inferredY = (Double(rep.pixelsHigh) / Double(rep.size.height)) * 72.0
                if dpiX == nil && inferredX > 75 && inferredX < 600 { dpiX = inferredX }
                if dpiY == nil && inferredY > 75 && inferredY < 600 { dpiY = inferredY }
            }

            var outProps: [CFString: Any] = [kCGImagePropertyOrientation: 1]
            if let dpiX, dpiX > 1, dpiX < 2000 { outProps[kCGImagePropertyDPIWidth] = dpiX }
            if let dpiY, dpiY > 1, dpiY < 2000 { outProps[kCGImagePropertyDPIHeight] = dpiY }

            // Swapped dimensions for EXIF 5,6,7,8 (90°/270° rotated vertical iPhone photos)
            let isTransposed = (orientation >= 5 && orientation <= 8)
            let uprightW = isTransposed ? rawH : rawW
            let uprightH = isTransposed ? rawW : rawH

            let finalData: Data
            let finalFormat: String

            if isAlreadyPNG && orientation == 1 && rawData.count <= maxStoredImageBytes {
                finalData = rawData
                finalFormat = "png"
            } else {
                // Bake EXIF orientation upright while preserving Display P3 color profile!
                let fullCG: CGImage?
                if orientation != 1 {
                    let uprightOpts: [CFString: Any] = [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: max(rawW, rawH),
                        kCGImageSourceShouldCache: false
                    ]
                    fullCG = CGImageSourceCreateThumbnailAtIndex(source, 0, uprightOpts as CFDictionary)
                } else {
                    let decodeOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
                    fullCG = CGImageSourceCreateImageAtIndex(source, 0, decodeOpts as CFDictionary)
                }
                guard let cgImg = fullCG else { return nil }

                // For large opaque non-PNG photos (e.g. noisy 8K JPEG), save crisp 0.90 JPEG directly
                // instead of blowing up into a 40 MB PNG and dropping the photo! (closes К-5 & М-1!)
                let pixelCount = uprightW * uprightH
                let preferJPEGForLargePhoto = !isAlreadyPNG && !hasAlpha && pixelCount > 8_000_000

                if preferJPEGForLargePhoto {
                    var jpgProps = outProps
                    jpgProps[kCGImageDestinationLossyCompressionQuality] = 0.90
                    guard let jpg = encodeCGImage(cgImg, uti: UTType.jpeg.identifier, properties: jpgProps),
                          jpg.count <= maxStoredImageBytes else {
                        return nil
                    }
                    finalData = jpg
                    finalFormat = "jpeg"
                } else if let png = encodeCGImage(cgImg, uti: UTType.png.identifier, properties: outProps),
                          png.count <= maxStoredImageBytes {
                    finalData = png
                    finalFormat = "png"
                } else {
                    // Fallback: if PNG exceeded 30 MB limit, save as high-quality JPEG so user doesn't lose photo
                    var jpgProps = outProps
                    jpgProps[kCGImageDestinationLossyCompressionQuality] = 0.90
                    guard let jpg = encodeCGImage(cgImg, uti: UTType.jpeg.identifier, properties: jpgProps),
                          jpg.count <= maxStoredImageBytes else {
                        return nil
                    }
                    finalData = jpg
                    finalFormat = "jpeg"
                }
            }

            // Generate compact thumbnail (<= 760px, EXIF upright, JPEG 0.82 when opaque -> 7x smaller thumbs/! closes М-1!)
            let thumbOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 760,
                kCGImageSourceShouldCacheImmediately: true
            ]
            guard let thumbCG = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
                return nil
            }

            let thumbData: Data?
            if hasAlpha {
                thumbData = encodeCGImage(thumbCG, uti: UTType.png.identifier, properties: [:])
            } else {
                thumbData = encodeCGImage(
                    thumbCG,
                    uti: UTType.jpeg.identifier,
                    properties: [kCGImageDestinationLossyCompressionQuality: 0.82]
                )
            }
            guard let validThumb = thumbData else { return nil }

            return DecodedImageBundle(
                imageData: finalData,
                format: finalFormat,
                thumbData: validThumb,
                width: uprightW,
                height: uprightH
            )
        }
    }

    private static func encodeCGImage(_ image: CGImage, uti: String, properties: [CFString: Any]) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, uti as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, properties.isEmpty ? nil : properties as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    /// Safely renders a PDF vector snippet to 2x Retina PNG with strict CGPDFDocument & overflow guards BEFORE Int conversion.
    static func safeRenderPDF(_ pdfData: Data, maxInputBytes: Int = 50 * 1024 * 1024, maxPages: Int = 500) -> Data? {
        guard !pdfData.isEmpty, pdfData.count <= maxInputBytes else { return nil }
        return autoreleasepool {
            guard let provider = CGDataProvider(data: pdfData as CFData),
                  let cgDoc = CGPDFDocument(provider),
                  cgDoc.isUnlocked else {
                return nil
            }
            let pageCount = cgDoc.numberOfPages
            guard pageCount >= 1, pageCount <= maxPages,
                  let firstPage = cgDoc.page(at: 1) else {
                return nil
            }

            let mediaBox = firstPage.getBoxRect(.mediaBox)
            let cropBox = firstPage.getBoxRect(.cropBox)
            guard mediaBox.origin.x.isFinite, mediaBox.origin.y.isFinite,
                  mediaBox.width.isFinite, mediaBox.height.isFinite,
                  mediaBox.width >= 1.0, mediaBox.height >= 1.0,
                  mediaBox.width <= 16_384.0, mediaBox.height <= 16_384.0,
                  cropBox.origin.x.isFinite, cropBox.origin.y.isFinite,
                  cropBox.width.isFinite, cropBox.height.isFinite,
                  cropBox.width <= 16_384.0, cropBox.height <= 16_384.0 else {
                return nil
            }

            guard let pdfRep = NSPDFImageRep(data: pdfData) else { return nil }
            guard pdfRep.pageCount >= 1, pdfRep.pageCount <= maxPages else { return nil }
            let bounds = pdfRep.bounds
            // Strict finite & dimension bounds check BEFORE any multiplication or Int cast (prevents SIGTRAP PDF bomb).
            guard bounds.origin.x.isFinite, bounds.origin.y.isFinite,
                  bounds.width.isFinite, bounds.height.isFinite,
                  bounds.width >= 1.0, bounds.height >= 1.0,
                  bounds.width <= 16_384.0, bounds.height <= 16_384.0 else {
                return nil
            }

            let scale: CGFloat = 2.0
            let maxPx: CGFloat = 4096.0
            var targetW = bounds.width * scale
            var targetH = bounds.height * scale
            guard targetW.isFinite, targetH.isFinite, targetW > 0, targetH > 0 else { return nil }
            let maxSide = max(targetW, targetH)
            if maxSide > maxPx {
                let ratio = maxPx / maxSide
                targetW *= ratio
                targetH *= ratio
            }

            guard targetW.isFinite, targetH.isFinite else { return nil }
            let w = Int(targetW.rounded())
            let h = Int(targetH.rounded())
            guard w >= 1, h >= 1, w <= 4096, h <= 4096 else { return nil }

            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: w,
                pixelsHigh: h,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ) else { return nil }

            rep.size = NSSize(width: CGFloat(w) / scale, height: CGFloat(h) / scale)
            guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = ctx
            pdfRep.draw(in: NSRect(x: 0, y: 0, width: rep.size.width, height: rep.size.height))
            return rep.representation(using: .png, properties: [:])
        }
    }

    private func processImagePayloadAsync(_ payload: (data: Data, isPNG: Bool), sourceAppName: String?, sequence: UInt64) {
        let captureDate = nowProvider()
        let maxDim = maxImageDimension
        let maxPix = maxImagePixels
        let maxBytes = maxStoredImageBytes

        workerQueue.async { [weak self] in
            let rawHash = HashHelper.sha256(payload.data)
            guard let bundle = Self.safeDecodeAndThumb(
                rawData: payload.data,
                isAlreadyPNG: payload.isPNG,
                maxDimension: maxDim,
                maxPixels: maxPix,
                maxStoredImageBytes: maxBytes
            ) else { return }

            DispatchQueue.main.async {
                self?.insertImageBundle(
                    bundle,
                    sourcePayloadHash: rawHash,
                    sourceAppName: sourceAppName,
                    date: captureDate,
                    sequence: sequence
                )
            }
        }
    }

    private func processPDFPayloadAsync(_ pdfData: Data, sourceAppName: String?, sequence: UInt64) {
        let captureDate = nowProvider()
        let maxIn = maxImageInputBytes
        workerQueue.async { [weak self] in
            let rawHash = HashHelper.sha256(pdfData)
            guard let pngData = Self.safeRenderPDF(pdfData, maxInputBytes: maxIn),
                  let bundle = Self.safeDecodeAndThumb(rawData: pngData, isAlreadyPNG: true) else {
                return
            }

            DispatchQueue.main.async {
                self?.insertImageBundle(
                    bundle,
                    sourcePayloadHash: rawHash,
                    sourceAppName: sourceAppName,
                    date: captureDate,
                    sequence: sequence
                )
            }
        }
    }

    func insertImage(pngData: Data, width: Int, height: Int, sourceAppName: String?, date: Date? = nil, sequence: UInt64? = nil) {
        guard !isKeychainLocked else { return }
        let rawHash = HashHelper.sha256(pngData)
        guard let bundle = Self.safeDecodeAndThumb(
            rawData: pngData,
            isAlreadyPNG: true,
            maxDimension: maxImageDimension,
            maxPixels: maxImagePixels,
            maxStoredImageBytes: maxStoredImageBytes
        ) else { return }
        insertImageBundle(
            bundle,
            sourcePayloadHash: rawHash,
            sourceAppName: sourceAppName,
            date: date,
            sequence: sequence ?? nextCaptureSequence()
        )
    }

    private func insertImageBundle(
        _ bundle: DecodedImageBundle,
        sourcePayloadHash: String? = nil,
        sourceAppName: String?,
        date: Date?,
        sequence: UInt64
    ) {
        guard !isKeychainLocked else { return }
        let itemDate = date ?? nowProvider()
        let hash = HashHelper.sha256(bundle.imageData)
        lastCapturedHash = hash

        if let existingIdx = items.firstIndex(where: { $0.kind == .image && $0.contentHash == hash }) {
            var updated = items.remove(at: existingIdx)
            updated.createdAt = itemDate
            updated.captureSequence = sequence
            if let sourcePayloadHash {
                updated.sourcePayloadHash = sourcePayloadHash
            }
            if let sourceAppName, !sourceAppName.isEmpty {
                updated.sourceAppName = sourceAppName
            }
            insertOrderedBySequence(updated)
            if pasteQueue.isRecording {
                pasteQueue.enqueue(updated.id)
            }
            scheduleSaveMetadata()
            return
        }

        let id = UUID()
        let ext = bundle.format == "jpeg" ? "jpg.enc" : "png.enc"
        let imgFilename = SafeFileName.makeUUIDFilename(id: id, ext: ext)
        let thumbFilename = SafeFileName.makeUUIDFilename(id: id, ext: "thumb.enc")

        writeEncryptedBlobAsync(bundle.imageData, filename: imgFilename, in: imagesDirectory)
        writeEncryptedBlobAsync(bundle.thumbData, filename: thumbFilename, in: thumbsDirectory)

        let label = "\(L10n.imageDefaultLabel) \(bundle.width)×\(bundle.height)"
        // Include both Latin x and Cyrillic х dimension forms so searching "1920x1080" or "1920х1080" matches (closes В-5!)
        let searchText = TextSearch.normalizeForSearch("\(label) \(bundle.width)x\(bundle.height) \(bundle.width)х\(bundle.height)")

        let newItem = ClipItem(
            id: id,
            kind: .image,
            previewText: label,
            searchableIndex: searchText,
            inlineText: nil,
            textBlobFilename: nil,
            rtfFilename: nil,
            htmlFilename: nil,
            imageFilename: imgFilename,
            thumbFilename: thumbFilename,
            imageWidth: bundle.width,
            imageHeight: bundle.height,
            imageByteSize: bundle.imageData.count,
            thumbByteSize: bundle.thumbData.count,
            imageFormat: bundle.format,
            filePaths: nil,
            charCount: nil,
            lineCount: nil,
            isLink: false,
            isRTL: false,
            isTruncated: false,
            originalByteCount: nil,
            isOneTimeCode: false,
            expiresAt: nil,
            sourceAppName: sourceAppName,
            createdAt: itemDate,
            captureSequence: sequence,
            isPinned: false,
            contentHash: hash,
            sourcePayloadHash: sourcePayloadHash
        )

        insertOrderedBySequence(newItem)
        if pasteQueue.isRecording {
            pasteQueue.enqueue(newItem.id)
        }
        pruneExpiredAndExcess(saveIfChanged: false)
        scheduleSaveMetadata()
    }

    /// Maintains strict capture order so slower async image/large-text decodes NEVER jump ahead of newer copies! (closes М-2!)
    private func insertOrderedBySequence(_ item: ClipItem) {
        let newSeq = item.captureSequence ?? 0
        if let insertIdx = items.firstIndex(where: { ($0.captureSequence ?? 0) <= newSeq }) {
            items.insert(item, at: insertIdx)
        } else {
            items.append(item)
        }
    }

    // MARK: - On-Demand Reading & Async Quick Look (closes 🔴 НВ-2 & НВ-10)

    func cachedThumbnail(for item: ClipItem) -> NSImage? {
        guard item.kind == .image,
              let fname = SafeFileName.validatedUUIDFilename(item.thumbFilename, ext: "thumb.enc") else {
            return nil
        }
        return thumbnailCache.object(forKey: fname as NSString)
    }

    func loadThumbnailAsync(for item: ClipItem, completion: @escaping (NSImage?) -> Void) {
        guard item.kind == .image else {
            completion(nil)
            return
        }
        guard let fname = SafeFileName.validatedUUIDFilename(item.thumbFilename, ext: "thumb.enc") else {
            completion(nil)
            return
        }
        if let cached = thumbnailCache.object(forKey: fname as NSString) {
            completion(cached)
            return
        }

        let thumbURL = thumbsDirectory.appendingPathComponent(fname)
        let cryptoRef = self.crypto
        storageQueue.async { [weak self] in
            let image: NSImage? = autoreleasepool {
                guard let decrypted = try? cryptoRef.readDecrypted(from: thumbURL),
                      let img = NSImage(data: decrypted) else {
                    return nil
                }
                let cost = max(1024, decrypted.count * 4)
                self?.thumbnailCache.setObject(img, forKey: fname as NSString, cost: cost)
                return img
            }
            DispatchQueue.main.async {
                completion(image)
            }
        }
    }

    /// Loads Quick Look text asynchronously off main thread with O(maxChars) prefix capping.
    func loadQuickLookTextAsync(for item: ClipItem, maxChars: Int = 50_000, completion: @escaping (QuickLookTextPayload) -> Void) {
        guard item.kind == .text else {
            completion(QuickLookTextPayload(text: item.previewText, totalChars: item.previewText.count, wasPreviewCapped: false))
            return
        }
        if let inline = item.inlineText {
            if let limitIdx = inline.index(inline.startIndex, offsetBy: maxChars, limitedBy: inline.endIndex),
               limitIdx < inline.endIndex {
                let total = item.charCount ?? inline.count
                completion(QuickLookTextPayload(text: String(inline[..<limitIdx]), totalChars: total, wasPreviewCapped: true))
            } else {
                let total = item.charCount ?? inline.count
                completion(QuickLookTextPayload(text: inline, totalChars: total, wasPreviewCapped: false))
            }
            return
        }
        guard let fname = SafeFileName.validatedUUIDFilename(item.textBlobFilename, ext: "txt.enc") else {
            completion(QuickLookTextPayload(text: item.previewText, totalChars: item.previewText.count, wasPreviewCapped: false))
            return
        }
        let url = blobsDirectory.appendingPathComponent(fname)
        let cryptoRef = self.crypto
        let fallback = item.previewText
        let cachedCharCount = item.charCount
        storageQueue.async {
            let payload: QuickLookTextPayload = autoreleasepool {
                guard let data = try? cryptoRef.readDecrypted(from: url),
                      let full = String(data: data, encoding: .utf8) else {
                    return QuickLookTextPayload(text: fallback, totalChars: fallback.count, wasPreviewCapped: false)
                }
                if let limitIdx = full.index(full.startIndex, offsetBy: maxChars, limitedBy: full.endIndex),
                   limitIdx < full.endIndex {
                    let display = String(full[..<limitIdx])
                    let total = cachedCharCount ?? full.count
                    return QuickLookTextPayload(text: display, totalChars: total, wasPreviewCapped: true)
                }
                let total = cachedCharCount ?? full.count
                return QuickLookTextPayload(text: full, totalChars: total, wasPreviewCapped: false)
            }
            DispatchQueue.main.async {
                completion(payload)
            }
        }
    }

    /// Loads a downsampled preview image (<= maxPixelSize) via ImageIO off main thread without decoding full 8K raster into RAM.
    func loadQuickLookImageAsync(for item: ClipItem, maxPixelSize: Int = 1200, completion: @escaping (NSImage?) -> Void) {
        guard item.kind == .image,
              let fname = SafeFileName.validatedUUIDFilename(item.imageFilename, allowedExtensions: Self.allowedImageExtensions) else {
            completion(nil)
            return
        }
        let url = imagesDirectory.appendingPathComponent(fname)
        let cryptoRef = self.crypto
        storageQueue.async {
            let image: NSImage? = autoreleasepool {
                let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
                guard let decrypted = try? cryptoRef.readDecrypted(from: url),
                      let src = CGImageSourceCreateWithData(decrypted as CFData, sourceOpts as CFDictionary) else {
                    return nil
                }
                let opts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                    kCGImageSourceShouldCache: false,
                    kCGImageSourceShouldCacheImmediately: true
                ]
                guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
                    return nil
                }
                return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
            DispatchQueue.main.async {
                completion(image)
            }
        }
    }

    func loadFullImage(for item: ClipItem) -> NSImage? {
        guard item.kind == .image,
              let fname = SafeFileName.validatedUUIDFilename(item.imageFilename, allowedExtensions: Self.allowedImageExtensions) else {
            return nil
        }
        flushStorageSync()
        let url = imagesDirectory.appendingPathComponent(fname)
        guard let data = try? crypto.readDecrypted(from: url) else { return nil }
        return NSImage(data: data)
    }

    func loadFullText(for item: ClipItem) -> String? {
        guard item.kind == .text else { return nil }
        if let inline = item.inlineText {
            return inline
        }
        guard let fname = SafeFileName.validatedUUIDFilename(item.textBlobFilename, ext: "txt.enc") else {
            return item.previewText
        }
        flushStorageSync()
        let url = blobsDirectory.appendingPathComponent(fname)
        guard let data = try? crypto.readDecrypted(from: url),
              let str = String(data: data, encoding: .utf8) else {
            return item.previewText
        }
        return str
    }

    /// Thread-safe helper invoked strictly on background `filterQueue` for deep search beyond 8 KB! (closes К-4 & НВ-10!)
    func readBlobTextForBackgroundSearch(_ item: ClipItem) -> String? {
        guard item.kind == .text, item.inlineText == nil,
              let fname = SafeFileName.validatedUUIDFilename(item.textBlobFilename, ext: "txt.enc") else {
            return nil
        }
        let url = blobsDirectory.appendingPathComponent(fname)
        guard let data = try? crypto.readDecrypted(from: url) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Copy Back to System Pasteboard

    @discardableResult
    func copyItemToSystemPasteboard(
        _ item: ClipItem,
        plainTextOnly: Bool = false,
        targetBundleID: String? = nil
    ) -> Bool {
        guard let pb = pasteboard, !disableSystemPasteboardAccess else { return true }

        switch item.kind {
        case .text:
            // Protect full original text if truncated AND still live on clipboard (UNLESS pasting into Terminal, which must sanitize!)
            if item.isTruncated,
               !PrivacyFilter.isTerminalApp(bundleIdentifier: targetBundleID),
               let live = pb.readString(forType: .string) {
                let liveHash = HashHelper.sha256(TextSearch.normalizeForDeduplication(live))
                if liveHash == item.contentHash {
                    return true
                }
            }

            guard let rawText = loadFullText(for: item) else { return false }
            let finalText = PrivacyFilter.sanitizeForTerminalIfNeeded(rawText, targetBundleID: targetBundleID)

            pb.clearContents()
            let ok = pb.setString(finalText, forType: .string)

            let allowRich = !plainTextOnly && !PrivacyFilter.isTerminalApp(bundleIdentifier: targetBundleID)
            if allowRich {
                if let rtfName = SafeFileName.validatedUUIDFilename(item.rtfFilename, ext: "rtf.enc") {
                    flushStorageSync()
                    if let rtf = try? crypto.readDecrypted(from: blobsDirectory.appendingPathComponent(rtfName)) {
                        pb.setData(rtf, forType: .rtf)
                    }
                }
                if let htmlName = SafeFileName.validatedUUIDFilename(item.htmlFilename, ext: "html.enc") {
                    flushStorageSync()
                    if let html = try? crypto.readDecrypted(from: blobsDirectory.appendingPathComponent(htmlName)) {
                        pb.setData(html, forType: .html)
                    }
                }
            }
            pb.setData(Data([1]), forType: PrivacyFilter.internalMarkerType)
            lastChangeCount = pb.changeCount
            lastCapturedHash = item.contentHash
            return ok

        case .image:
            guard let imgName = SafeFileName.validatedUUIDFilename(item.imageFilename, allowedExtensions: Self.allowedImageExtensions) else {
                return false
            }
            flushStorageSync()
            guard let imgData = try? crypto.readDecrypted(from: imagesDirectory.appendingPathComponent(imgName)) else {
                return false
            }
            pb.clearContents()
            let ok: Bool
            if item.imageFormat == "jpeg" || imgName.hasSuffix(".jpg.enc") {
                ok = pb.setData(imgData, forType: NSPasteboard.PasteboardType("public.jpeg"))
                if let img = NSImage(data: imgData), let tiff = img.tiffRepresentation {
                    pb.setData(tiff, forType: .tiff)
                }
            } else {
                ok = pb.setData(imgData, forType: .png)
                if let img = NSImage(data: imgData), let tiff = img.tiffRepresentation {
                    pb.setData(tiff, forType: .tiff)
                }
            }
            pb.setData(Data([1]), forType: PrivacyFilter.internalMarkerType)
            lastChangeCount = pb.changeCount
            lastCapturedHash = item.contentHash
            return ok

        case .files:
            guard let paths = item.filePaths, !paths.isEmpty else { return false }
            let urls = paths.map { NSURL(fileURLWithPath: $0) }
            pb.clearContents()
            let ok = pb.writeObjects(urls)
            pb.setData(Data([1]), forType: PrivacyFilter.internalMarkerType)
            lastChangeCount = pb.changeCount
            lastCapturedHash = item.contentHash
            return ok
        }
    }

    @discardableResult
    func copyPlainTextToSystemPasteboard(
        _ text: String,
        targetBundleID: String? = nil,
        markTransient: Bool = false
    ) -> Bool {
        guard let pb = pasteboard, !disableSystemPasteboardAccess else { return true }
        let finalText = PrivacyFilter.sanitizeForTerminalIfNeeded(text, targetBundleID: targetBundleID)
        pb.clearContents()
        let ok = pb.setString(finalText, forType: .string)
        pb.setData(Data([1]), forType: PrivacyFilter.internalMarkerType)
        if markTransient {
            pb.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        }
        lastChangeCount = pb.changeCount
        lastCapturedHash = nil
        return ok
    }

    private func writeTextToPasteboardWithSelfWriteGuard(_ text: String, contentHash: String) {
        guard let pb = pasteboard, !disableSystemPasteboardAccess else { return }
        pb.clearContents()
        _ = pb.setString(text, forType: .string)
        pb.setData(Data([1]), forType: PrivacyFilter.internalMarkerType)
        lastChangeCount = pb.changeCount
        lastCapturedHash = contentHash
    }

    // MARK: - Paste Queue Helpers

    func dequeueNextQueuedItem() -> ClipItem? {
        let validIDs = Set(items.map(\.id))
        guard let nextID = pasteQueue.dequeueNext(validIDs: validIDs) else {
            return nil
        }
        return items.first(where: { $0.id == nextID })
    }

    // MARK: - Manual URL Sanitizer & Restore

    @discardableResult
    func cleanTrackingURL(for item: ClipItem) -> ClipItem? {
        guard !isKeychainLocked,
              item.kind == .text,
              let idx = items.firstIndex(where: { $0.id == item.id }),
              let raw = loadFullText(for: items[idx]),
              let result = URLSanitizer.clean(raw) else {
            return nil
        }

        let cleaned = result.cleanedURL
        let newHash = HashHelper.sha256(TextSearch.normalizeForDeduplication(cleaned))

        var updated = items[idx]
        if let oldBlob = SafeFileName.validatedUUIDFilename(updated.textBlobFilename, ext: "txt.enc") {
            removeSingleFileAsync(oldBlob, in: blobsDirectory)
            updated.textBlobFilename = nil
        }
        // Strip RTF/HTML sidecars so rich apps (Word/Mail) cannot paste original <a href> with trackers.
        if let oldRtf = SafeFileName.validatedUUIDFilename(updated.rtfFilename, ext: "rtf.enc") {
            removeSingleFileAsync(oldRtf, in: blobsDirectory)
        }
        updated.rtfFilename = nil
        if let oldHtml = SafeFileName.validatedUUIDFilename(updated.htmlFilename, ext: "html.enc") {
            removeSingleFileAsync(oldHtml, in: blobsDirectory)
        }
        updated.htmlFilename = nil
        updated.inlineText = cleaned
        updated.previewText = Self.makePreviewText(cleaned)
        updated.searchableIndex = TextSearch.normalizeForSearch(cleaned)
        updated.charCount = cleaned.count
        updated.lineCount = Self.countLines(cleaned)
        updated.isLink = ClipItem.detectLink(cleaned)
        updated.isRTL = TextSearch.isPrimaryRTL(cleaned)
        updated.contentHash = newHash
        updated.originalURL = result.originalURL
        updated.cleanedTrackingCount = result.removedCount

        items[idx] = updated
        writeTextToPasteboardWithSelfWriteGuard(cleaned, contentHash: newHash)
        scheduleSaveMetadata()
        showStatusToast(L10n.urlCleanedStatus(count: result.removedCount))
        return updated
    }

    @discardableResult
    func restoreOriginalURL(for item: ClipItem) -> ClipItem? {
        guard !isKeychainLocked,
              item.kind == .text,
              let idx = items.firstIndex(where: { $0.id == item.id }),
              let orig = items[idx].originalURL, !orig.isEmpty else {
            return nil
        }

        let newHash = HashHelper.sha256(TextSearch.normalizeForDeduplication(orig))

        var updated = items[idx]
        if let oldBlob = SafeFileName.validatedUUIDFilename(updated.textBlobFilename, ext: "txt.enc") {
            removeSingleFileAsync(oldBlob, in: blobsDirectory)
            updated.textBlobFilename = nil
        }
        // Strip RTF/HTML sidecars so rich apps (Word/Mail) cannot paste original <a href> with trackers.
        if let oldRtf = SafeFileName.validatedUUIDFilename(updated.rtfFilename, ext: "rtf.enc") {
            removeSingleFileAsync(oldRtf, in: blobsDirectory)
        }
        updated.rtfFilename = nil
        if let oldHtml = SafeFileName.validatedUUIDFilename(updated.htmlFilename, ext: "html.enc") {
            removeSingleFileAsync(oldHtml, in: blobsDirectory)
        }
        updated.htmlFilename = nil
        updated.inlineText = orig
        updated.previewText = Self.makePreviewText(orig)
        updated.searchableIndex = TextSearch.normalizeForSearch(orig)
        updated.charCount = orig.count
        updated.lineCount = Self.countLines(orig)
        updated.isLink = ClipItem.detectLink(orig)
        updated.isRTL = TextSearch.isPrimaryRTL(orig)
        updated.contentHash = newHash
        updated.originalURL = nil
        updated.cleanedTrackingCount = nil

        items[idx] = updated
        writeTextToPasteboardWithSelfWriteGuard(orig, contentHash: newHash)
        scheduleSaveMetadata()
        showStatusToast(L10n.urlRestoredStatus)
        return updated
    }

    // MARK: - On-Device OCR (Apple Vision)

    func extractTextViaOCR(for item: ClipItem, completion: @escaping (OCRActionOutcome) -> Void) {
        guard item.kind == .image,
              let imgName = SafeFileName.validatedUUIDFilename(item.imageFilename, allowedExtensions: Self.allowedImageExtensions) else {
            showStatusToast(L10n.ocrNoTextStatus)
            completion(.noTextFound)
            return
        }

        let imgURL = imagesDirectory.appendingPathComponent(imgName)
        let cryptoRef = self.crypto
        let sourceApp = item.sourceAppName

        storageQueue.async { [weak self] in
            let decrypted = try? cryptoRef.readDecrypted(from: imgURL)
            guard let imageData = decrypted, !imageData.isEmpty else {
                DispatchQueue.main.async {
                    self?.showStatusToast(L10n.ocrNoTextStatus)
                    completion(.noTextFound)
                }
                return
            }

            DispatchQueue.global(qos: .userInitiated).async {
                let ocrResult = LocalOCRService.recognizeText(from: imageData)
                DispatchQueue.main.async {
                    guard let self else {
                        completion(.noTextFound)
                        return
                    }
                    guard !ocrResult.isEmpty else {
                        self.showStatusToast(L10n.ocrNoTextStatus)
                        completion(.noTextFound)
                        return
                    }

                    if PrivacyFilter.containsBlockedSecret(ocrResult.text) {
                        // Secret detected in image: copy to pasteboard with internal + TransientType markers, NEVER save to history!
                        self.copyPlainTextToSystemPasteboard(ocrResult.text, targetBundleID: nil, markTransient: true)
                        self.showStatusToast(L10n.ocrSecretNotSavedStatus(charCount: ocrResult.charCount))
                        completion(.copiedSecretNotSaved(charCount: ocrResult.charCount))
                        return
                    }

                    self.insertText(ocrResult.text, sourceAppName: sourceApp)
                    if let inserted = self.items.first(where: { $0.kind == .text && $0.inlineText == ocrResult.text }) {
                        self.copyItemToSystemPasteboard(inserted, plainTextOnly: true, targetBundleID: nil)
                    } else {
                        self.copyPlainTextToSystemPasteboard(ocrResult.text, targetBundleID: nil)
                    }
                    self.showStatusToast(L10n.ocrCopiedStatus(charCount: ocrResult.charCount))
                    completion(.copied(text: ocrResult.text))
                }
            }
        }
    }

    // MARK: - Pin / Delete / Undo / Clear (O(1) Clipboard Check — closes 🔴 НВ-1 & 🟡 НВ-6!)

    func togglePin(_ item: ClipItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].isPinned.toggle()
        if items[idx].isPinned {
            items[idx].expiresAt = nil
        }
        scheduleSaveMetadata()
    }

    func deleteItem(_ item: ClipItem, allowUndo: Bool = true) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }

        commitPendingUndoDeletion()

        let removed = items.remove(at: idx)
        pasteQueue.remove(removed.id)
        clearSystemClipboardIfAnyMatches([removed])

        if allowUndo {
            flushStorageSync()
            let validImgName = SafeFileName.validatedUUIDFilename(removed.imageFilename, allowedExtensions: Self.allowedImageExtensions)
            let undo = DeletedItemUndoRecord(
                item: removed,
                originalIndex: idx,
                textBlobData: readRawEncryptedFile(SafeFileName.validatedUUIDFilename(removed.textBlobFilename, ext: "txt.enc"), in: blobsDirectory),
                rtfData: readRawEncryptedFile(SafeFileName.validatedUUIDFilename(removed.rtfFilename, ext: "rtf.enc"), in: blobsDirectory),
                htmlData: readRawEncryptedFile(SafeFileName.validatedUUIDFilename(removed.htmlFilename, ext: "html.enc"), in: blobsDirectory),
                imageData: readRawEncryptedFile(validImgName, in: imagesDirectory),
                thumbData: readRawEncryptedFile(SafeFileName.validatedUUIDFilename(removed.thumbFilename, ext: "thumb.enc"), in: thumbsDirectory)
            )
            pendingUndo = undo
            canUndoDelete = true
            removeFilesForItem(removed)

            undoExpireTimer?.invalidate()
            let t = Timer(timeInterval: 6.0, repeats: false) { [weak self] _ in
                self?.commitPendingUndoDeletion()
            }
            RunLoop.main.add(t, forMode: .common)
            undoExpireTimer = t
        } else {
            removeFilesForItem(removed)
        }

        // Sync backup immediately so deleted secrets leave ZERO ghost copy in metadata.prev.enc! (closes НВ-6!)
        scheduleSaveMetadata(syncBackupNow: true)
    }

    @discardableResult
    func undoLastDelete() -> Bool {
        guard let undo = pendingUndo else { return false }
        undoExpireTimer?.invalidate()
        undoExpireTimer = nil
        pendingUndo = nil
        canUndoDelete = false

        restoreRawEncryptedFile(undo.textBlobData, name: SafeFileName.validatedUUIDFilename(undo.item.textBlobFilename, ext: "txt.enc"), in: blobsDirectory)
        restoreRawEncryptedFile(undo.rtfData, name: SafeFileName.validatedUUIDFilename(undo.item.rtfFilename, ext: "rtf.enc"), in: blobsDirectory)
        restoreRawEncryptedFile(undo.htmlData, name: SafeFileName.validatedUUIDFilename(undo.item.htmlFilename, ext: "html.enc"), in: blobsDirectory)
        restoreRawEncryptedFile(undo.imageData, name: SafeFileName.validatedUUIDFilename(undo.item.imageFilename, allowedExtensions: Self.allowedImageExtensions), in: imagesDirectory)
        restoreRawEncryptedFile(undo.thumbData, name: SafeFileName.validatedUUIDFilename(undo.item.thumbFilename, ext: "thumb.enc"), in: thumbsDirectory)

        let targetIdx = min(undo.originalIndex, items.count)
        items.insert(undo.item, at: targetIdx)
        scheduleSaveMetadata()
        return true
    }

    private func commitPendingUndoDeletion() {
        undoExpireTimer?.invalidate()
        undoExpireTimer = nil
        pendingUndo = nil
        canUndoDelete = false
    }

    /// O(1) pasteboard hash check — NEVER re-hashes NSPasteboard.general 300 times! (closes 🔴 НВ-1 82.8s freeze!)
    func clearUnpinned() {
        commitPendingUndoDeletion()
        let toRemove = items.filter { !$0.isPinned }
        guard !toRemove.isEmpty else { return }
        items.removeAll { !$0.isPinned }
        pasteQueue.prune(keeping: Set(items.map(\.id)))

        // Check system clipboard AT MOST ONCE for all 300 removed items combined!
        clearSystemClipboardIfAnyMatches(toRemove)

        for item in toRemove {
            removeFilesForItem(item)
        }
        // Also overwrite metadata.prev.enc cleanly so cleared secrets leave zero trace! (closes НВ-6!)
        scheduleSaveMetadata(syncBackupNow: true)
    }

    func clearAll() {
        commitPendingUndoDeletion()
        let toRemove = items
        pasteQueue.clear()
        guard !toRemove.isEmpty else { return }
        items.removeAll()
        clearSystemClipboardIfAnyMatches(toRemove)
        for item in toRemove {
            removeFilesForItem(item)
        }
        scheduleSaveMetadata(syncBackupNow: true)
    }

    /// Checks live system pasteboard AT MOST ONCE against a set of deleted items (text, image, and files).
    private func clearSystemClipboardIfAnyMatches(_ removedItems: [ClipItem]) {
        guard let pb = pasteboard, !disableSystemPasteboardAccess, !removedItems.isEmpty else { return }

        let removedHashes = Set(removedItems.map(\.contentHash))
        let removedRawHashes = Set(removedItems.compactMap(\.sourcePayloadHash))

        // Fast path: matches our tracked lastCapturedHash (0 pasteboard reads)
        if let last = lastCapturedHash, removedHashes.contains(last) {
            pb.clearContents()
            lastChangeCount = pb.changeCount
            lastCapturedHash = nil
            return
        }

        // Fallback (e.g. after app restart): inspect pasteboard AT MOST ONCE.
        if pasteboardAccessState == .denied || pasteboardAccessState == .ask {
            return
        }

        let liveTypes = pb.availableTypes
        // Never touch concealed/transient password manager pasteboard items.
        if liveTypes.contains(where: { PrivacyFilter.ignoredPasteboardTypes.contains($0) && $0 != PrivacyFilter.internalMarkerType }) {
            return
        }

        let hasRemovedText = removedItems.contains { $0.kind == .text }
        let hasRemovedImage = removedItems.contains { $0.kind == .image }
        let hasRemovedFiles = removedItems.contains { $0.kind == .files }

        if hasRemovedText,
           liveTypes.contains(.string),
           let liveStr = pb.readString(forType: .string),
           liveStr.utf8.count <= maxStoredTextBytes + 1024 * 1024 {
            let liveHash = HashHelper.sha256(TextSearch.normalizeForDeduplication(liveStr))
            if removedHashes.contains(liveHash) {
                pb.clearContents()
                lastChangeCount = pb.changeCount
                lastCapturedHash = nil
                return
            }
        }

        if hasRemovedImage, liveTypes.contains(where: { Self.bitmapImageTypes.contains($0) }) {
            if let rawPayload = Self.extractRawImagePayload(from: pb, maxBytes: maxImageInputBytes) {
                let rawHash = HashHelper.sha256(rawPayload.data)
                if removedHashes.contains(rawHash) || removedRawHashes.contains(rawHash) {
                    pb.clearContents()
                    lastChangeCount = pb.changeCount
                    lastCapturedHash = nil
                    return
                }
                // One-shot fallback for legacy items saved before sourcePayloadHash existed (e.g. TIFF/JPEG converted to PNG).
                if rawPayload.data.count <= 10 * 1024 * 1024,
                   let decoded = Self.safeDecodeAndThumb(
                       rawData: rawPayload.data,
                       isAlreadyPNG: rawPayload.isPNG,
                       maxDimension: maxImageDimension,
                       maxPixels: maxImagePixels,
                       maxStoredImageBytes: maxStoredImageBytes
                   ) {
                    let normalizedHash = HashHelper.sha256(decoded.imageData)
                    if removedHashes.contains(normalizedHash) {
                        pb.clearContents()
                        lastChangeCount = pb.changeCount
                        lastCapturedHash = nil
                        return
                    }
                }
            }
        }

        if hasRemovedFiles, liveTypes.contains(.fileURL) {
            let urls = pb.readFileURLs()
            if !urls.isEmpty {
                let canonicalKey = urls.map { $0.path.precomposedStringWithCanonicalMapping }.joined(separator: "\n")
                let liveHash = HashHelper.sha256("FILES:" + canonicalKey)
                if removedHashes.contains(liveHash) {
                    pb.clearContents()
                    lastChangeCount = pb.changeCount
                    lastCapturedHash = nil
                    return
                }
            }
        }
    }

    // MARK: - Retention, 2FA Expiry, 300-Item Cap & 500 MB Media Quota (Images + Thumbs!)

    func pruneExpiredAndExcess(now: Date? = nil, saveIfChanged: Bool) {
        guard !isKeychainLocked else { return }
        let referenceNow = now ?? nowProvider()
        let cutoff = referenceNow.addingTimeInterval(-retentionInterval)
        var kept: [ClipItem] = []
        var removed: [ClipItem] = []
        var unpinnedCount = 0
        var unpinnedMediaBytes = 0

        for item in items {
            if item.isPinned {
                kept.append(item)
                continue
            }
            if let exp = item.expiresAt, referenceNow >= exp {
                removed.append(item)
                continue
            }
            if item.createdAt < cutoff {
                removed.append(item)
                continue
            }
            if unpinnedCount >= maxUnpinnedItems {
                removed.append(item)
                continue
            }
            if item.kind == .image {
                let sz = item.totalMediaBytes
                if unpinnedMediaBytes + sz > maxUnpinnedMediaDiskBytes && unpinnedMediaBytes > 0 {
                    removed.append(item)
                    continue
                }
                unpinnedMediaBytes += sz
            }
            unpinnedCount += 1
            kept.append(item)
        }

        guard !removed.isEmpty else { return }
        let removedSensitiveExpiry = removed.contains { $0.expiresAt != nil }
        items = kept
        pasteQueue.prune(keeping: Set(kept.map(\.id)))
        for r in removed {
            removeFilesForItem(r)
        }
        if saveIfChanged {
            scheduleSaveMetadata(syncBackupNow: removedSensitiveExpiry)
        }
    }

    // MARK: - Encrypted Storage & Corruption-Proof Backup (closes 🔴 НВ-4!)

    func flushStorageSync() {
        guard !isKeychainLocked else { return }
        if let work = pendingSaveWorkItem {
            work.cancel()
            pendingSaveWorkItem = nil
        }
        if hasPendingMetadataSave {
            hasPendingMetadataSave = false
            let snapshot = items
            let syncBackup = pendingSyncBackupNow
            let preserveBackup = pendingPreserveBackup
            pendingSyncBackupNow = false
            pendingPreserveBackup = false
            let metaURL = metadataFileURL
            let backupURL = metadataBackupURL
            let cryptoRef = crypto
            storageQueue.sync {
                Self.encodeAndPersistMetadata(
                    snapshot,
                    to: metaURL,
                    backupURL: backupURL,
                    crypto: cryptoRef,
                    syncBackupNow: syncBackup,
                    preserveExistingBackup: preserveBackup
                )
            }
        }
        storageQueue.sync { }
    }

    private func scheduleSaveMetadata(syncBackupNow: Bool = false, preserveExistingBackup: Bool = false) {
        guard !isKeychainLocked else { return }
        hasPendingMetadataSave = true
        if syncBackupNow { pendingSyncBackupNow = true }
        if preserveExistingBackup { pendingPreserveBackup = true }
        pendingSaveWorkItem?.cancel()

        let metaURL = metadataFileURL
        let backupURL = metadataBackupURL
        let cryptoRef = crypto

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.hasPendingMetadataSave, !self.isKeychainLocked else { return }
            self.hasPendingMetadataSave = false
            self.pendingSaveWorkItem = nil
            let snapshot = self.items
            let syncBackup = self.pendingSyncBackupNow
            let preserveBackup = self.pendingPreserveBackup
            self.pendingSyncBackupNow = false
            self.pendingPreserveBackup = false
            self.storageQueue.async {
                Self.encodeAndPersistMetadata(
                    snapshot,
                    to: metaURL,
                    backupURL: backupURL,
                    crypto: cryptoRef,
                    syncBackupNow: syncBackup,
                    preserveExistingBackup: preserveBackup
                )
            }
        }
        pendingSaveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    private static func encodeAndPersistMetadata(
        _ itemsSnapshot: [ClipItem],
        to metaURL: URL,
        backupURL: URL,
        crypto: CryptoStorage,
        syncBackupNow: Bool,
        preserveExistingBackup: Bool
    ) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let jsonPlaintext = try? encoder.encode(itemsSnapshot) else { return }
        guard let newCiphertext = try? crypto.encrypt(jsonPlaintext) else { return }

        if syncBackupNow {
            // Explicit user deletion/clear: write clean post-deletion snapshot to BOTH files so deleted secrets vanish!
            try? CryptoStorage.writeAtomicRestricted(newCiphertext, to: metaURL)
            try? CryptoStorage.writeAtomicRestricted(newCiphertext, to: backupURL)
            return
        }

        if !preserveExistingBackup {
            // ONLY rotate metaURL -> backupURL after VERIFYING AES-GCM decryption & JSON decode! (closes 🔴 НВ-4!)
            let fm = FileManager.default
            if fm.fileExists(atPath: metaURL.path),
               let prevBytes = try? Data(contentsOf: metaURL),
               let verifiedPlain = try? crypto.decrypt(prevBytes) {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                if (try? decoder.decode([ClipItem].self, from: verifiedPlain)) != nil {
                    try? CryptoStorage.writeAtomicRestricted(prevBytes, to: backupURL)
                }
            }
        }

        try? CryptoStorage.writeAtomicRestricted(newCiphertext, to: metaURL)
    }

    private func writeEncryptedBlobAsync(_ plaintext: Data, filename: String, in directory: URL) {
        let dest = directory.appendingPathComponent(filename)
        let cryptoRef = self.crypto
        storageQueue.async {
            try? cryptoRef.writeEncrypted(plaintext, to: dest)
        }
    }

    private func removeSingleFileAsync(_ validFilename: String, in directory: URL) {
        let url = directory.appendingPathComponent(validFilename)
        storageQueue.async {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func removeFilesForItem(_ item: ClipItem) {
        var urlsToDelete: [URL] = []
        if let v = SafeFileName.validatedUUIDFilename(item.textBlobFilename, ext: "txt.enc") {
            urlsToDelete.append(blobsDirectory.appendingPathComponent(v))
        }
        if let v = SafeFileName.validatedUUIDFilename(item.rtfFilename, ext: "rtf.enc") {
            urlsToDelete.append(blobsDirectory.appendingPathComponent(v))
        }
        if let v = SafeFileName.validatedUUIDFilename(item.htmlFilename, ext: "html.enc") {
            urlsToDelete.append(blobsDirectory.appendingPathComponent(v))
        }
        if let v = SafeFileName.validatedUUIDFilename(item.imageFilename, allowedExtensions: Self.allowedImageExtensions) {
            urlsToDelete.append(imagesDirectory.appendingPathComponent(v))
        }
        if let v = SafeFileName.validatedUUIDFilename(item.thumbFilename, ext: "thumb.enc") {
            thumbnailCache.removeObject(forKey: v as NSString)
            urlsToDelete.append(thumbsDirectory.appendingPathComponent(v))
        }
        guard !urlsToDelete.isEmpty else { return }
        storageQueue.async {
            let fm = FileManager.default
            for url in urlsToDelete {
                try? fm.removeItem(at: url)
            }
        }
    }

    private func readRawEncryptedFile(_ validName: String?, in dir: URL) -> Data? {
        guard let validName else { return nil }
        return try? Data(contentsOf: dir.appendingPathComponent(validName))
    }

    private func restoreRawEncryptedFile(_ data: Data?, name: String?, in dir: URL) {
        guard let data, let name else { return }
        let dest = dir.appendingPathComponent(name)
        storageQueue.async {
            try? CryptoStorage.writeAtomicRestricted(data, to: dest)
        }
    }

    private func loadFromDiskWithRecovery() {
        let fm = FileManager.default
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if fm.fileExists(atPath: metadataFileURL.path) {
            if let decrypted = try? crypto.readDecrypted(from: metadataFileURL),
               let decoded = try? decoder.decode([ClipItem].self, from: decrypted) {
                self.items = decoded
                return
            }

            // Main file corrupted -> preserve backup copy (.corrupted.<ts>.bak) and recover from metadata.prev.enc.
            let ts = Int(nowProvider().timeIntervalSince1970)
            let corruptedURL = baseDirectory.appendingPathComponent("metadata.corrupted.\(ts).bak")
            if let rawCorrupted = try? Data(contentsOf: metadataFileURL) {
                try? CryptoStorage.writeAtomicRestricted(rawCorrupted, to: corruptedURL)
            }

            if fm.fileExists(atPath: metadataBackupURL.path),
               let decryptedBackup = try? crypto.readDecrypted(from: metadataBackupURL),
               let decodedBackup = try? decoder.decode([ClipItem].self, from: decryptedBackup) {
                self.items = decodedBackup
                // Immediately restore metadata.enc WITHOUT touching healthy metadata.prev.enc.
                scheduleSaveMetadata(preserveExistingBackup: true)
                return
            }
            hadUnrecoveredCorruption = true
            return
        }

        // Handle missing metadata.enc when a healthy metadata.prev.enc still exists on disk.
        if fm.fileExists(atPath: metadataBackupURL.path) {
            if let decryptedBackup = try? crypto.readDecrypted(from: metadataBackupURL),
               let decodedBackup = try? decoder.decode([ClipItem].self, from: decryptedBackup) {
                self.items = decodedBackup
                scheduleSaveMetadata(preserveExistingBackup: true)
                return
            }
            hadUnrecoveredCorruption = true
            return
        }

        if fm.fileExists(atPath: legacyHistoryURL.path) {
            migrateLegacyV1History()
        }
    }

    private struct LegacyClipItem: Codable {
        let id: UUID
        let kind: String
        let text: String?
        let imageFilename: String?
        let imageWidth: Int?
        let imageHeight: Int?
        let sourceAppName: String?
        let createdAt: Date
        let isPinned: Bool
        let contentHash: String
    }

    private func migrateLegacyV1History() {
        let fm = FileManager.default
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        guard let data = try? Data(contentsOf: legacyHistoryURL),
              let legacy = try? decoder.decode([LegacyClipItem].self, from: data) else {
            return
        }

        var migrated: [ClipItem] = []
        for (idx, old) in legacy.enumerated() {
            let seq = UInt64(legacy.count - idx)
            if old.kind == "text", let text = old.text, !PrivacyFilter.containsBlockedSecret(text) {
                let trunc = TextSearch.truncateUTF8(text, maxBytes: maxStoredTextBytes)
                var inline: String? = nil
                var blobName: String? = nil
                if trunc.result.utf8.count <= inlineTextThresholdBytes {
                    inline = trunc.result
                } else {
                    let fname = SafeFileName.makeUUIDFilename(id: old.id, ext: "txt.enc")
                    blobName = fname
                    try? crypto.writeEncrypted(Data(trunc.result.utf8), to: blobsDirectory.appendingPathComponent(fname))
                }
                migrated.append(ClipItem(
                    id: old.id,
                    kind: .text,
                    previewText: Self.makePreviewText(trunc.result),
                    searchableIndex: TextSearch.normalizeForSearch(trunc.result),
                    inlineText: inline,
                    textBlobFilename: blobName,
                    rtfFilename: nil,
                    htmlFilename: nil,
                    imageFilename: nil,
                    thumbFilename: nil,
                    imageWidth: nil,
                    imageHeight: nil,
                    imageByteSize: nil,
                    thumbByteSize: nil,
                    imageFormat: nil,
                    filePaths: nil,
                    charCount: trunc.result.count,
                    lineCount: Self.countLines(trunc.result),
                    isLink: ClipItem.detectLink(trunc.result),
                    isRTL: TextSearch.isPrimaryRTL(trunc.result),
                    isTruncated: trunc.wasTruncated,
                    originalByteCount: trunc.wasTruncated ? trunc.originalBytes : nil,
                    isOneTimeCode: false,
                    expiresAt: nil,
                    sourceAppName: old.sourceAppName,
                    createdAt: old.createdAt,
                    captureSequence: seq,
                    isPinned: old.isPinned,
                    contentHash: old.contentHash
                ))
            } else if old.kind == "image",
                      let oldName = SafeFileName.validatedUUIDFilename(old.imageFilename, ext: "png") {
                let oldURL = imagesDirectory.appendingPathComponent(oldName)
                if let png = try? Data(contentsOf: oldURL),
                   let bundle = Self.safeDecodeAndThumb(rawData: png, isAlreadyPNG: true) {
                    let ext = bundle.format == "jpeg" ? "jpg.enc" : "png.enc"
                    let newImg = SafeFileName.makeUUIDFilename(id: old.id, ext: ext)
                    let newThumb = SafeFileName.makeUUIDFilename(id: old.id, ext: "thumb.enc")
                    try? crypto.writeEncrypted(bundle.imageData, to: imagesDirectory.appendingPathComponent(newImg))
                    try? crypto.writeEncrypted(bundle.thumbData, to: thumbsDirectory.appendingPathComponent(newThumb))
                    try? fm.removeItem(at: oldURL)

                    let label = "\(L10n.imageDefaultLabel) \(bundle.width)×\(bundle.height)"
                    migrated.append(ClipItem(
                        id: old.id,
                        kind: .image,
                        previewText: label,
                        searchableIndex: TextSearch.normalizeForSearch("\(label) \(bundle.width)x\(bundle.height)"),
                        inlineText: nil,
                        textBlobFilename: nil,
                        rtfFilename: nil,
                        htmlFilename: nil,
                        imageFilename: newImg,
                        thumbFilename: newThumb,
                        imageWidth: bundle.width,
                        imageHeight: bundle.height,
                        imageByteSize: bundle.imageData.count,
                        thumbByteSize: bundle.thumbData.count,
                        imageFormat: bundle.format,
                        filePaths: nil,
                        charCount: nil,
                        lineCount: nil,
                        isLink: false,
                        isRTL: false,
                        isTruncated: false,
                        originalByteCount: nil,
                        isOneTimeCode: false,
                        expiresAt: nil,
                        sourceAppName: old.sourceAppName,
                        createdAt: old.createdAt,
                        captureSequence: seq,
                        isPinned: old.isPinned,
                        contentHash: old.contentHash
                    ))
                }
            }
        }

        self.items = migrated
        scheduleSaveMetadata(syncBackupNow: true)
        flushStorageSync()
        try? fm.removeItem(at: legacyHistoryURL)
    }

    private func cleanupOrphanFilesAsync() {
        let referencedImages = Set(items.compactMap { SafeFileName.validatedUUIDFilename($0.imageFilename, allowedExtensions: Self.allowedImageExtensions) })
        let referencedThumbs = Set(items.compactMap { SafeFileName.validatedUUIDFilename($0.thumbFilename, ext: "thumb.enc") })
        let referencedBlobs = Set(
            items.compactMap { SafeFileName.validatedUUIDFilename($0.textBlobFilename, ext: "txt.enc") } +
            items.compactMap { SafeFileName.validatedUUIDFilename($0.rtfFilename, ext: "rtf.enc") } +
            items.compactMap { SafeFileName.validatedUUIDFilename($0.htmlFilename, ext: "html.enc") }
        )

        let imgDir = imagesDirectory
        let thumbDir = thumbsDirectory
        let blobDir = blobsDirectory

        storageQueue.async {
            let fm = FileManager.default
            Self.removeOrphans(in: imgDir, keeping: referencedImages, fm: fm)
            Self.removeOrphans(in: thumbDir, keeping: referencedThumbs, fm: fm)
            Self.removeOrphans(in: blobDir, keeping: referencedBlobs, fm: fm)
        }
    }

    private static func removeOrphans(in dir: URL, keeping validNames: Set<String>, fm: FileManager) {
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
        for name in names where !name.hasPrefix(".") {
            if !validNames.contains(name) {
                try? fm.removeItem(at: dir.appendingPathComponent(name))
            }
        }
    }

    // MARK: - Helpers

    private static func extractRawImagePayload(from pb: PasteboardReadable, maxBytes: Int) -> (data: Data, isPNG: Bool)? {
        if let png = pb.readData(forType: .png), png.count <= maxBytes {
            return (png, true)
        }
        for type in bitmapImageTypes where type != .png {
            if let data = pb.readData(forType: type), data.count <= maxBytes {
                return (data, false)
            }
        }
        return nil
    }

    /// Detects extensionless temporary image cache files from Telegram/messengers,
    /// NEVER mistaking real Finder folders (e.g. ~/Downloads/Telegram Desktop or /tmp/myfolder) for a cache file! (closes К-3 & НВ-10!)
    static func isTemporaryMessengerCacheFile(_ url: URL) -> Bool {
        if url.hasDirectoryPath { return false }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            return false
        }
        guard url.pathExtension.isEmpty else { return false }
        let path = url.path.lowercased()
        // Only system temp/cache directories — NEVER ~/Downloads/Telegram Desktop!
        return path.hasPrefix("/var/folders/") ||
               path.hasPrefix("/private/var/folders/") ||
               path.contains("/library/caches/") ||
               path.contains("/group containers/") && path.contains("/cache")
    }

    /// O(1) scan on non-empty text (avoids copying multi-MB strings on the main thread).
    private static func hasMeaningfulText(_ text: String?, ignoreObjectReplacement: Bool = true) -> Bool {
        guard let text, !text.isEmpty else { return false }
        for scalar in text.unicodeScalars {
            if ignoreObjectReplacement && (scalar == "\u{FFFC}" || scalar == "\u{FFFD}") {
                continue
            }
            if !CharacterSet.whitespacesAndNewlines.contains(scalar) {
                return true
            }
        }
        return false
    }

    private static func makePreviewText(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .newlines)
        if trimmed.count > 600 {
            return String(trimmed.prefix(600)) + "…"
        }
        return trimmed
    }

    /// Correctly counts lines across LF, CRLF (Windows/Excel), and CR line endings! (closes М-4!)
    static func countLines(_ raw: String) -> Int {
        guard !raw.isEmpty else { return 0 }
        var count = 1
        var prevWasCR = false
        for scalar in raw.unicodeScalars {
            if scalar == "\r" {
                count += 1
                prevWasCR = true
            } else if scalar == "\n" {
                if !prevWasCR {
                    count += 1
                }
                prevWasCR = false
            } else {
                prevWasCR = false
            }
            if count >= 9999 { break }
        }
        return count
    }
}
