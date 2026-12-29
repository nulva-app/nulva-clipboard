import AppKit
import Combine
import ServiceManagement
import SwiftUI

final class AppSettingsModel: ObservableObject {
    private static let hideScreenShareKey = "hideFromScreenSharing"
    static let hideContentsKey = "hideContents"
    private static let themeModeKey = "appThemeMode"
    static let autoCleanTrackingURLsKey = "autoCleanTrackingURLs"

    private let defaults: UserDefaults

    @Published var hideFromScreenSharing: Bool {
        didSet {
            defaults.set(hideFromScreenSharing, forKey: Self.hideScreenShareKey)
            onScreenSharingSettingChanged?(hideFromScreenSharing)
        }
    }

    @Published var hideContents: Bool {
        didSet {
            defaults.set(hideContents, forKey: Self.hideContentsKey)
        }
    }

    @Published var themeMode: AppThemeMode {
        didSet {
            defaults.set(themeMode.rawValue, forKey: Self.themeModeKey)
            onThemeModeChanged?(themeMode)
        }
    }

    /// Strictly OFF by default per privacy/safety policy (33 §2).
    @Published var autoCleanTrackingURLs: Bool {
        didSet {
            defaults.set(autoCleanTrackingURLs, forKey: Self.autoCleanTrackingURLsKey)
            onAutoCleanTrackingURLsChanged?(autoCleanTrackingURLs)
        }
    }

    @Published private(set) var launchAtLoginEnabled: Bool = false
    @Published var launchAtLoginError: String? = nil
    @Published var languageRevision: Int = 0

    var onScreenSharingSettingChanged: ((Bool) -> Void)?
    var onThemeModeChanged: ((AppThemeMode) -> Void)?
    var onAutoCleanTrackingURLsChanged: ((Bool) -> Void)?
    var onLanguageChanged: (() -> Void)?

    func setLanguageOverride(_ code: String?) {
        AppLanguage.overrideCode = code
        languageRevision += 1
        onLanguageChanged?()
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if defaults.object(forKey: Self.hideScreenShareKey) == nil {
            self.hideFromScreenSharing = true
        } else {
            self.hideFromScreenSharing = defaults.bool(forKey: Self.hideScreenShareKey)
        }

        if defaults.object(forKey: Self.hideContentsKey) == nil {
            self.hideContents = false
        } else {
            self.hideContents = defaults.bool(forKey: Self.hideContentsKey)
        }

        if let rawTheme = defaults.string(forKey: Self.themeModeKey),
           let parsed = AppThemeMode(rawValue: rawTheme) {
            self.themeMode = parsed
        } else {
            self.themeMode = .system
        }

        if defaults.object(forKey: Self.autoCleanTrackingURLsKey) == nil {
            self.autoCleanTrackingURLs = false
        } else {
            self.autoCleanTrackingURLs = defaults.bool(forKey: Self.autoCleanTrackingURLsKey)
        }

        refreshLaunchAtLoginStatus()
    }

    func refreshLaunchAtLoginStatus() {
        launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
    }

    func toggleLaunchAtLogin() {
        launchAtLoginError = nil
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval {
                    SMAppService.openSystemSettingsLoginItems()
                }
            }
            refreshLaunchAtLoginStatus()
        } catch {
            refreshLaunchAtLoginStatus()
            if SMAppService.mainApp.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            } else {
                launchAtLoginError = AppLanguage.isRussian
                    ? "Переместите приложение в папку «Программы», чтобы включить автозапуск."
                    : "Move the app into Applications to enable Launch at Login."
            }
        }
    }
}

enum ClipContentMasking {
    static let pointerMoveThresholdPt: CGFloat = 2.0

    static func shouldMask(
        hideContents: Bool,
        isHovered: Bool,
        pointerMoveRequired: Bool,
        isKeyboardRevealed: Bool
    ) -> Bool {
        guard hideContents else { return false }
        if isKeyboardRevealed { return false }
        if isHovered && !pointerMoveRequired { return false }
        return true
    }

    static func hasPointerMoved(from origin: NSPoint, to current: NSPoint, threshold: CGFloat = pointerMoveThresholdPt) -> Bool {
        hypot(current.x - origin.x, current.y - origin.y) >= threshold
    }
}

final class PopupNavigationModel: ObservableObject {
    @Published var searchQuery: String = "" {
        didSet {
            guard searchQuery != oldValue else { return }
            guard isPanelVisible else { return }
            lockRevealStateForListChange()
            scheduleFilterUpdate(debounced: !searchQuery.isEmpty, resetSelection: true)
        }
    }
    @Published var selectedTab: FilterTab = .all {
        didSet {
            guard selectedTab != oldValue else { return }
            selectedIndex = 0
            guard isPanelVisible else { return }
            lockRevealStateForListChange()
            scheduleFilterUpdate(debounced: false, resetSelection: true)
        }
    }
    @Published var selectedIndex: Int = 0
    @Published private(set) var filteredItems: [ClipItem] = []
    @Published private(set) var keyboardRevealedItemID: UUID? = nil
    @Published private(set) var hoveredItemID: UUID? = nil
    @Published private(set) var pointerMoveRequiredForHover: Bool = true
    @Published var focusTrigger: Int = 0
    @Published var scrollResetTrigger: Int = 0
    @Published var previewItem: ClipItem? = nil
    @Published var pendingPinnedDeleteItem: ClipItem? = nil
    @Published var isConfirmingClearAll: Bool = false
    @Published var dismissedBanners: Set<String> = []

    private(set) var isPanelVisible: Bool = false

    private let filterQueue = DispatchQueue(label: "com.getnulva.clipboard.search", qos: .userInteractive)
    private var filterWorkItem: DispatchWorkItem?
    private var hasPendingFilter: Bool = false
    private var filterGeneration: Int = 0
    private var lastHideDate: Date?
    private var pointerOriginAtLock: NSPoint?
    private let pointerLocationProvider: () -> NSPoint
    private var storeCancellable: AnyCancellable?
    private weak var store: ClipboardStore?

    init(pointerLocationProvider: @escaping () -> NSPoint = { NSEvent.mouseLocation }) {
        self.pointerLocationProvider = pointerLocationProvider
    }

    func bind(to store: ClipboardStore) {
        self.store = store
        storeCancellable = store.$items
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.isPanelVisible else { return }
                // Preserve selectedIndex when pinning/deleting in the middle of the list! (closes 🟡 НВ-8 & В-3!)
                self.scheduleFilterUpdate(debounced: false, resetSelection: false)
            }
    }

    func prepareForOpen(pointerLocation: NSPoint? = nil) {
        isPanelVisible = true
        previewItem = nil
        pendingPinnedDeleteItem = nil
        isConfirmingClearAll = false
        searchQuery = ""

        if selectedTab == .pinned, let lastHide = lastHideDate, Date().timeIntervalSince(lastHide) <= 120 {
            // keep pinned tab
        } else {
            selectedTab = .all
        }

        selectedIndex = 0
        lockRevealStateForListChange(pointerLocation: pointerLocation)
        computeFilteredImmediate(resetSelection: true, includeDeepBlobs: false)
        scrollResetTrigger += 1
        focusTrigger += 1
    }

    func handleDidHide() {
        isPanelVisible = false
        lastHideDate = Date()
        filterWorkItem?.cancel()
        filterWorkItem = nil
        hasPendingFilter = false
        previewItem = nil
        pendingPinnedDeleteItem = nil
        isConfirmingClearAll = false
        keyboardRevealedItemID = nil
        hoveredItemID = nil
        pointerMoveRequiredForHover = true
        pointerOriginAtLock = nil
        if !searchQuery.isEmpty {
            searchQuery = ""
        }
    }

    func lockRevealStateForListChange(pointerLocation: NSPoint? = nil) {
        keyboardRevealedItemID = nil
        hoveredItemID = nil
        pointerMoveRequiredForHover = true
        pointerOriginAtLock = pointerLocation ?? pointerLocationProvider()
    }

    func handlePointerMoved(to location: NSPoint) {
        guard pointerMoveRequiredForHover else { return }
        guard let origin = pointerOriginAtLock else {
            pointerOriginAtLock = location
            return
        }
        if ClipContentMasking.hasPointerMoved(from: origin, to: location) {
            pointerMoveRequiredForHover = false
        }
    }

    func setHoveredItem(_ itemID: UUID, isHovering: Bool, pointerLocation: NSPoint? = nil) {
        if isHovering {
            if let location = pointerLocation {
                handlePointerMoved(to: location)
            }
            if hoveredItemID != itemID {
                hoveredItemID = itemID
            }
        } else if hoveredItemID == itemID {
            hoveredItemID = nil
        }
    }

    func moveSelectionByArrow(delta: Int) {
        flushPendingSearchIfNeeded()
        guard !filteredItems.isEmpty else {
            keyboardRevealedItemID = nil
            return
        }
        let nextIndex = min(max(selectedIndex + delta, 0), filteredItems.count - 1)
        selectedIndex = nextIndex
        keyboardRevealedItemID = filteredItems[nextIndex].id
    }

    func isContentMasked(for itemID: UUID, hideContents: Bool) -> Bool {
        ClipContentMasking.shouldMask(
            hideContents: hideContents,
            isHovered: hoveredItemID == itemID,
            pointerMoveRequired: pointerMoveRequiredForHover,
            isKeyboardRevealed: keyboardRevealedItemID == itemID
        )
    }

    /// Synchronizes any pending debounced search RIGHT BEFORE instant Enter so typing + Enter (<100ms)
    /// ALWAYS pastes the matching filtered item, NEVER a stale one! (closes 🟡 НВ-8!)
    func flushPendingSearchIfNeeded() {
        guard hasPendingFilter else { return }
        filterWorkItem?.cancel()
        filterWorkItem = nil
        hasPendingFilter = false
        filterGeneration += 1
        computeFilteredImmediate(resetSelection: true, includeDeepBlobs: false)
    }

    func clampSelection() {
        let count = filteredItems.count
        if count == 0 {
            selectedIndex = 0
        } else if selectedIndex >= count {
            selectedIndex = count - 1
        }
    }

    private func computeFilteredImmediate(resetSelection: Bool, includeDeepBlobs: Bool) {
        guard let store else {
            filteredItems = []
            return
        }
        let result = Self.runFilter(
            items: store.items,
            tab: selectedTab,
            query: searchQuery,
            deepBlobReader: includeDeepBlobs ? { item in store.readBlobTextForBackgroundSearch(item) } : nil
        )
        filteredItems = result
        if resetSelection {
            selectedIndex = 0
        } else {
            clampSelection()
        }
    }

    private func scheduleFilterUpdate(debounced: Bool, resetSelection: Bool) {
        filterWorkItem?.cancel()
        filterWorkItem = nil
        hasPendingFilter = false
        guard let store else {
            filteredItems = []
            return
        }
        let allItems = store.items
        let tab = selectedTab
        let query = searchQuery

        if !debounced || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            filterGeneration += 1
            filteredItems = Self.runFilter(items: allItems, tab: tab, query: query, deepBlobReader: nil)
            if resetSelection {
                selectedIndex = 0
            } else {
                clampSelection()
            }
            return
        }

        hasPendingFilter = true
        filterGeneration += 1
        let gen = filterGeneration
        let work = DispatchWorkItem { [weak self, weak store] in
            guard let store else { return }
            let result = Self.runFilter(
                items: allItems,
                tab: tab,
                query: query,
                deepBlobReader: { item in store.readBlobTextForBackgroundSearch(item) }
            )
            DispatchQueue.main.async {
                guard let self, self.isPanelVisible, self.filterGeneration == gen else { return }
                self.hasPendingFilter = false
                self.filteredItems = result
                if resetSelection {
                    self.selectedIndex = 0
                } else {
                    self.clampSelection()
                }
            }
        }
        filterWorkItem = work
        filterQueue.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    static func runFilter(
        items: [ClipItem],
        tab: FilterTab,
        query: String,
        deepBlobReader: ((ClipItem) -> String?)? = nil
    ) -> [ClipItem] {
        let base: [ClipItem]
        switch tab {
        case .all:
            base = items
        case .pinned:
            base = items.filter { $0.isPinned }
        case .images:
            base = items.filter { $0.kind == .image }
        case .files:
            base = items.filter { $0.kind == .files }
        }

        let tokens = TextSearch.normalizeQueryTokens(query)
        guard !tokens.isEmpty else { return base }

        return base.filter { item in
            if TextSearch.matches(
                searchableText: item.searchableIndex,
                sourceAppName: item.sourceAppName,
                queryTokens: tokens
            ) {
                return true
            }
            // Deep search beyond first 8 KB for large text blobs on background queue (closes К-4 & НВ-10!)
            if let reader = deepBlobReader, item.textBlobFilename != nil, let full = reader(item) {
                return TextSearch.matchesDeepBlob(full, queryTokens: tokens)
            }
            return false
        }
    }
}

final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(contentRect: NSRect, hideFromScreenSharing: Bool, themeMode: AppThemeMode) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.becomesKeyOnlyIfNeeded = false
        self.level = .popUpMenu
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        self.isMovableByWindowBackground = false
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = true
        self.hidesOnDeactivate = false
        self.acceptsMouseMovedEvents = true
        self.sharingType = hideFromScreenSharing ? .none : .readOnly
        applyThemeMode(themeMode)
    }

    func updateScreenSharingProtection(_ hide: Bool) {
        self.sharingType = hide ? .none : .readOnly
    }

    func applyThemeMode(_ mode: AppThemeMode) {
        switch mode {
        case .system:
            self.appearance = nil
        case .light:
            self.appearance = NSAppearance(named: .aqua)
        case .dark:
            self.appearance = NSAppearance(named: .darkAqua)
        }
    }

    func positionSmart(caretRect: NSRect?) {
        let width = frame.width
        let height = frame.height
        let margin: CGFloat = 12

        if let caret = caretRect, let screen = Self.screenContaining(point: caret.origin) {
            let visible = screen.visibleFrame
            var x = caret.minX
            var y: CGFloat

            if caret.minY - height - 10 >= visible.minY + margin {
                y = caret.minY - height - 10
            } else if caret.maxY + height + 10 <= visible.maxY - margin {
                y = caret.maxY + 10
            } else {
                if caret.maxX + width + 16 <= visible.maxX - margin {
                    x = caret.maxX + 16
                } else {
                    x = caret.minX - width - 16
                }
                y = caret.midY - (height / 2)
            }

            x = max(visible.minX + margin, min(x, visible.maxX - width - margin))
            y = max(visible.minY + margin, min(y, visible.maxY - height - margin))
            setFrameOrigin(NSPoint(x: round(x), y: round(y)))
            return
        }

        let mouse = NSEvent.mouseLocation
        guard let screen = Self.screenContaining(point: mouse) ?? NSScreen.main ?? NSScreen.screens.first else {
            return
        }
        let visible = screen.visibleFrame
        let gap: CGFloat = 18

        var x: CGFloat
        var y: CGFloat

        if mouse.y - height - gap >= visible.minY + margin {
            x = mouse.x - (width / 2)
            y = mouse.y - height - gap
        } else if mouse.y + height + gap <= visible.maxY - margin {
            x = mouse.x - (width / 2)
            y = mouse.y + gap
        } else {
            if mouse.x + width + gap <= visible.maxX - margin {
                x = mouse.x + gap
            } else {
                x = mouse.x - width - gap
            }
            y = mouse.y - (height / 2)
        }

        x = max(visible.minX + margin, min(x, visible.maxX - width - margin))
        y = max(visible.minY + margin, min(y, visible.maxY - height - margin))
        setFrameOrigin(NSPoint(x: round(x), y: round(y)))
    }

    private static func screenContaining(point: NSPoint) -> NSScreen? {
        if let exact = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(point) }) {
            return exact
        }
        return NSScreen.screens.min(by: { a, b in
            distanceSquared(from: point, to: a.frame) < distanceSquared(from: point, to: b.frame)
        })
    }

    private static func distanceSquared(from pt: NSPoint, to rect: NSRect) -> CGFloat {
        let dx = max(rect.minX - pt.x, 0, pt.x - rect.maxX)
        let dy = max(rect.minY - pt.y, 0, pt.y - rect.maxY)
        return dx * dx + dy * dy
    }
}

struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DraggableHeaderView()
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class DraggableHeaderView: NSView {
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}
