import AppKit
import Carbon
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = ClipboardStore()
    private let nav = PopupNavigationModel()
    private let hotKeyManager = HotKeyManager.shared
    private let pasteService = PasteService()
    private let settings = AppSettingsModel()

    private var statusItem: NSStatusItem?
    private var panel: PopupPanel?
    private var onboardingController: OnboardingWindowController?
    private var localKeyMonitor: Any?
    private var localMouseMoveMonitor: Any?
    private var globalClickMonitor: Any?
    private var panelResignObserver: NSObjectProtocol?
    private var menuBeginObserver: NSObjectProtocol?
    private var menuEndObserver: NSObjectProtocol?
    private var pauseCancellable: AnyCancellable?
    private var queueCancellable: AnyCancellable?
    private var isMenuTracking: Bool = false

    private static let initialWelcomeShownKey = "hasShownInitialWelcomeV2"
    private static let onboardingCompletedKey = "hasCompletedOnboardingV1"

    private static let digitKeyCodeMap: [UInt16: Int] = [
        UInt16(kVK_ANSI_1): 1, UInt16(kVK_ANSI_Keypad1): 1,
        UInt16(kVK_ANSI_2): 2, UInt16(kVK_ANSI_Keypad2): 2,
        UInt16(kVK_ANSI_3): 3, UInt16(kVK_ANSI_Keypad3): 3,
        UInt16(kVK_ANSI_4): 4, UInt16(kVK_ANSI_Keypad4): 4,
        UInt16(kVK_ANSI_5): 5, UInt16(kVK_ANSI_Keypad5): 5,
        UInt16(kVK_ANSI_6): 6, UInt16(kVK_ANSI_Keypad6): 6,
        UInt16(kVK_ANSI_7): 7, UInt16(kVK_ANSI_Keypad7): 7,
        UInt16(kVK_ANSI_8): 8, UInt16(kVK_ANSI_Keypad8): 8,
        UInt16(kVK_ANSI_9): 9, UInt16(kVK_ANSI_Keypad9): 9
    ]

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupHiddenEditMenu()
        nav.bind(to: store)
        setupStatusItem()
        setupPanel()
        setupKeyMonitor()

        settings.onScreenSharingSettingChanged = { [weak self] hide in
            self?.panel?.updateScreenSharingProtection(hide)
            self?.onboardingController?.updateScreenSharingProtection(hide)
        }
        settings.onThemeModeChanged = { [weak self] mode in
            self?.panel?.applyThemeMode(mode)
            self?.onboardingController?.updateThemeMode(mode)
        }
        settings.onLanguageChanged = { [weak self] in
            self?.updateStatusItemAppearance()
        }
        store.autoCleanTrackingURLs = settings.autoCleanTrackingURLs
        settings.onAutoCleanTrackingURLsChanged = { [weak self] enabled in
            self?.store.autoCleanTrackingURLs = enabled
        }

        // Update menu bar icon whenever pause state or paste queue changes (closes М-3!)
        pauseCancellable = store.$pausedUntil
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateStatusItemAppearance()
            }
        queueCancellable = store.pasteQueue.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.updateStatusItemAppearance()
                }
            }

        store.startMonitoring()

        hotKeyManager.onHotKeyPressed = { [weak self] in
            self?.togglePopup()
        }
        hotKeyManager.onQueueRecordTogglePressed = { [weak self] in
            self?.toggleQueueRecording()
        }
        hotKeyManager.onQueuePasteNextPressed = { [weak self] in
            self?.pasteNextFromQueue(fromPopup: false)
        }

        if !UserDefaults.standard.bool(forKey: Self.onboardingCompletedKey) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.showOnboarding()
            }
        } else if !UserDefaults.standard.bool(forKey: Self.initialWelcomeShownKey) {
            UserDefaults.standard.set(true, forKey: Self.initialWelcomeShownKey)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.showPopup()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPopup()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.stopMonitoring()
        pasteService.stopTrustPolling()
        onboardingController?.close()
        hotKeyManager.unregister()
        removeGlobalClickMonitor()
        removeLocalMouseMoveMonitor()
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let obs = panelResignObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let obs = menuBeginObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let obs = menuEndObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    private func setupHiddenEditMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L10n.quitApp, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.action = #selector(handleStatusBarClick(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
        updateStatusItemAppearance()
    }

    private func updateStatusItemAppearance() {
        guard let button = statusItem?.button else { return }
        let queue = store.pasteQueue
        if store.isPaused {
            let img = NSImage(systemSymbolName: "pause.circle", accessibilityDescription: L10n.appTitle)
            img?.isTemplate = true
            button.image = img
            button.title = ""
            button.appearsDisabled = true
            button.toolTip = L10n.pausedStatusTooltip
        } else if queue.isRecording {
            let img = NSImage(systemSymbolName: "record.circle", accessibilityDescription: L10n.appTitle)
            img?.isTemplate = true
            button.image = img
            button.title = " \(queue.count)"
            button.appearsDisabled = false
            button.toolTip = L10n.queueBarTitle(count: queue.count, order: queue.order, isRecording: true)
        } else if !queue.isEmpty {
            let img = NSImage(systemSymbolName: "list.number", accessibilityDescription: L10n.appTitle)
            img?.isTemplate = true
            button.image = img
            button.title = " \(queue.count)"
            button.appearsDisabled = false
            button.toolTip = L10n.queueBarTitle(count: queue.count, order: queue.order, isRecording: false)
        } else {
            let img = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: L10n.appTitle)
            img?.isTemplate = true
            button.image = img
            button.title = ""
            button.appearsDisabled = false
            button.toolTip = "\(L10n.appTitle) (\(hotKeyManager.currentPreset.shortBadge))"
        }
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopup()
            return
        }
        if event.type == .rightMouseUp {
            showStatusMenu()
        } else {
            togglePopup()
        }
    }

    private func showStatusMenu() {
        let menu = NSMenu()

        let openItem = NSMenuItem(
            title: "\(L10n.openClipboardMenu) (\(hotKeyManager.currentPreset.shortBadge))",
            action: #selector(openFromMenu),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)

        let pauseItem = NSMenuItem(
            title: store.isPaused ? L10n.resumeCapture : L10n.pause15Min,
            action: #selector(togglePauseFromMenu),
            keyEquivalent: ""
        )
        pauseItem.target = self
        menu.addItem(pauseItem)

        menu.addItem(.separator())

        let queue = store.pasteQueue
        let queueRecItem = NSMenuItem(
            title: queue.isRecording ? L10n.queueMenuStopRecord : L10n.queueMenuStartRecord,
            action: #selector(toggleQueueRecordingFromMenu),
            keyEquivalent: ""
        )
        queueRecItem.target = self
        menu.addItem(queueRecItem)

        let pasteNextItem = NSMenuItem(
            title: L10n.queueMenuPasteNext(count: queue.count, order: queue.order),
            action: #selector(pasteNextFromQueueMenu),
            keyEquivalent: ""
        )
        pasteNextItem.target = self
        pasteNextItem.isEnabled = !queue.isEmpty
        menu.addItem(pasteNextItem)

        let queueOrderItem = NSMenuItem(
            title: L10n.queueMenuOrderToggle(queue.order),
            action: #selector(toggleQueueOrderFromMenu),
            keyEquivalent: ""
        )
        queueOrderItem.target = self
        menu.addItem(queueOrderItem)

        if queue.isActive {
            let clearQueueItem = NSMenuItem(
                title: L10n.queueMenuClear,
                action: #selector(clearQueueFromMenu),
                keyEquivalent: ""
            )
            clearQueueItem.target = self
            menu.addItem(clearQueueItem)
        }

        menu.addItem(.separator())

        let clearItem = NSMenuItem(
            title: L10n.clearHistoryMenu,
            action: #selector(clearFromMenu),
            keyEquivalent: ""
        )
        clearItem.target = self
        menu.addItem(clearItem)

        let permissionsItem = NSMenuItem(
            title: L10n.permissionsWizardMenu,
            action: #selector(openOnboardingFromMenu),
            keyEquivalent: ""
        )
        permissionsItem.target = self
        menu.addItem(permissionsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: L10n.quitApp,
            action: #selector(quitFromMenu),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func openFromMenu() { showPopup() }
    @objc private func openOnboardingFromMenu() { showOnboarding() }
    @objc private func clearFromMenu() { store.clearUnpinned() }
    @objc private func quitFromMenu() { NSApp.terminate(nil) }
    @objc private func togglePauseFromMenu() {
        if store.isPaused {
            store.resumeCapture()
        } else {
            store.pauseFor15Minutes()
        }
    }
    @objc private func toggleQueueRecordingFromMenu() { toggleQueueRecording() }
    @objc private func pasteNextFromQueueMenu() { pasteNextFromQueue(fromPopup: false) }
    @objc private func toggleQueueOrderFromMenu() {
        store.pasteQueue.toggleOrder()
        updateStatusItemAppearance()
    }
    @objc private func clearQueueFromMenu() {
        store.pasteQueue.clear()
        updateStatusItemAppearance()
    }

    private func setupPanel() {
        let popupPanel = PopupPanel(
            contentRect: NSRect(x: 0, y: 0, width: 428, height: 546),
            hideFromScreenSharing: settings.hideFromScreenSharing,
            themeMode: settings.themeMode
        )
        let rootView = PopupView(
            store: store,
            pasteQueue: store.pasteQueue,
            nav: nav,
            hotKeyManager: hotKeyManager,
            pasteService: pasteService,
            settings: settings,
            onSelectItem: { [weak self] item, plainOnly in
                self?.pasteItem(item, plainTextOnly: plainOnly)
            },
            onCopyOnly: { [weak self] item in
                self?.copyItemWithoutPasting(item)
            },
            onPasteNextFromQueue: { [weak self] in
                self?.pasteNextFromQueue(fromPopup: true)
            },
            onTransformItem: { [weak self] item, kind in
                self?.transformAndPasteItem(item, kind: kind)
            },
            onExtractOCR: { [weak self] item, completion in
                self?.store.extractTextViaOCR(for: item, completion: completion)
            },
            onOpenOnboarding: { [weak self] in
                self?.hidePopup()
                self?.showOnboarding()
            },
            onClose: { [weak self] in
                self?.hidePopup()
            }
        )
        popupPanel.contentView = NSHostingView(rootView: rootView)

        menuBeginObserver = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.isMenuTracking = true
        }
        menuEndObserver = NotificationCenter.default.addObserver(
            forName: NSMenu.didEndTrackingNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.isMenuTracking = false
        }

        panelResignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: popupPanel,
            queue: .main
        ) { [weak self] _ in
            guard let self, !self.isMenuTracking else { return }
            self.hidePopup()
        }

        self.panel = popupPanel
    }

    private func installGlobalClickMonitor() {
        removeGlobalClickMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, !self.isMenuTracking, let panel = self.panel, panel.isVisible else { return }
            let clickLoc = NSEvent.mouseLocation
            if !panel.frame.contains(clickLoc) {
                self.hidePopup()
            }
        }
    }

    private func removeGlobalClickMonitor() {
        if let mon = globalClickMonitor {
            NSEvent.removeMonitor(mon)
            globalClickMonitor = nil
        }
    }

    private func installLocalMouseMoveMonitor() {
        removeLocalMouseMoveMonitor()
        localMouseMoveMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            guard let self, let panel = self.panel, panel.isVisible else { return event }
            self.nav.handlePointerMoved(to: NSEvent.mouseLocation)
            return event
        }
    }

    private func removeLocalMouseMoveMonitor() {
        if let mon = localMouseMoveMonitor {
            NSEvent.removeMonitor(mon)
            localMouseMoveMonitor = nil
        }
    }

    private func setupKeyMonitor() {
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, panel.isVisible else {
                return event
            }
            return self.handleKeyDown(event, panel: panel)
        }
    }

    private func handleKeyDown(_ event: NSEvent, panel: PopupPanel) -> NSEvent? {
        // 1. NEVER steal keys while macOS IME (accent picker е->ё or CJK composition) is active
        if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() {
            return event
        }

        let cleanFlags = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])

        // 2. Quick Look Preview open — strictly isolate keys so typing NEVER leaks into hidden search! (closes НВ-10!)
        if let preview = nav.previewItem {
            if event.keyCode == UInt16(kVK_Escape) || event.keyCode == UInt16(kVK_Space) {
                nav.previewItem = nil
                return nil
            }
            if event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter) {
                let plainOnly = cleanFlags.contains(.shift)
                nav.previewItem = nil
                pasteItem(preview, plainTextOnly: plainOnly)
                return nil
            }
            // Allow Cmd+C / Cmd+A inside the Quick Look NSTextView
            if cleanFlags == .command {
                if Self.matchesCommandLetter("c", fallbackKeyCode: UInt16(kVK_ANSI_C), event: event) {
                    NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
                    return nil
                }
                if Self.matchesCommandLetter("a", fallbackKeyCode: UInt16(kVK_ANSI_A), event: event) {
                    NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
                    return nil
                }
            }
            // Allow scroll arrows inside Quick Look, swallow everything else so search stays clean!
            if event.keyCode == UInt16(kVK_UpArrow) || event.keyCode == UInt16(kVK_DownArrow) ||
               event.keyCode == UInt16(kVK_PageUp) || event.keyCode == UInt16(kVK_PageDown) {
                return event
            }
            return nil
        }

        // 3. Guarantee Cmd+A/C/V/X/Z inside search TextField even in .nonactivatingPanel & Cyrillic layouts
        if let editor = panel.firstResponder as? NSTextView {
            if cleanFlags == .command {
                if Self.matchesCommandLetter("a", fallbackKeyCode: UInt16(kVK_ANSI_A), event: event) {
                    editor.selectAll(nil)
                    return nil
                }
                if Self.matchesCommandLetter("c", fallbackKeyCode: UInt16(kVK_ANSI_C), event: event) {
                    editor.copy(nil)
                    return nil
                }
                if Self.matchesCommandLetter("v", fallbackKeyCode: UInt16(kVK_ANSI_V), event: event) {
                    editor.paste(nil)
                    return nil
                }
                if Self.matchesCommandLetter("x", fallbackKeyCode: UInt16(kVK_ANSI_X), event: event) {
                    editor.cut(nil)
                    return nil
                }
                if Self.matchesCommandLetter("z", fallbackKeyCode: UInt16(kVK_ANSI_Z), event: event) {
                    if nav.searchQuery.isEmpty && store.canUndoDelete {
                        store.undoLastDelete()
                    } else {
                        editor.undoManager?.undo()
                    }
                    return nil
                }
            } else if cleanFlags == [.command, .shift] {
                if Self.matchesCommandLetter("z", fallbackKeyCode: UInt16(kVK_ANSI_Z), event: event) {
                    editor.undoManager?.redo()
                    return nil
                }
            }
        }

        // 4. Two-step Escape (cancel confirm -> clear search -> close window)
        if event.keyCode == UInt16(kVK_Escape) {
            if nav.pendingPinnedDeleteItem != nil {
                nav.pendingPinnedDeleteItem = nil
                return nil
            }
            if nav.isConfirmingClearAll {
                nav.isConfirmingClearAll = false
                return nil
            }
            if !nav.searchQuery.isEmpty {
                nav.searchQuery = ""
                return nil
            }
            hidePopup()
            return nil
        }

        // 5. Block Enter while delete confirmation prompt is open so it NEVER accidentally pastes! (closes НВ-8!)
        if nav.pendingPinnedDeleteItem != nil || nav.isConfirmingClearAll {
            if event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter) {
                return nil
            }
        }

        // 6. Plain Up / Down arrows navigate list; Shift/Cmd/Option+Arrows pass through to search field! (closes В-4!)
        if cleanFlags.isEmpty && event.keyCode == UInt16(kVK_DownArrow) {
            nav.moveSelectionByArrow(delta: 1)
            return nil
        }
        if cleanFlags.isEmpty && event.keyCode == UInt16(kVK_UpArrow) {
            nav.moveSelectionByArrow(delta: -1)
            return nil
        }

        // 7. Enter / Shift+Enter — flush any pending debounced search FIRST so fast typing + Enter never pastes stale card! (closes НВ-8!)
        if event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter) {
            nav.flushPendingSearchIfNeeded()
            let items = nav.filteredItems
            if nav.selectedIndex >= 0 && nav.selectedIndex < items.count {
                let plainOnly = cleanFlags.contains(.shift)
                pasteItem(items[nav.selectedIndex], plainTextOnly: plainOnly)
            }
            return nil
        }

        // 8. Space (when search empty) or Cmd+Y -> Quick Look preview (supports text, image, AND files! closes М-3!)
        if (event.keyCode == UInt16(kVK_Space) && nav.searchQuery.isEmpty && cleanFlags.isEmpty) ||
           (cleanFlags == .command && Self.matchesCommandLetter("y", fallbackKeyCode: UInt16(kVK_ANSI_Y), event: event)) {
            nav.flushPendingSearchIfNeeded()
            let items = nav.filteredItems
            if nav.selectedIndex >= 0 && nav.selectedIndex < items.count {
                nav.previewItem = items[nav.selectedIndex]
                return nil
            }
        }

        // 9. Cmd+Z -> Undo last deletion when search is empty
        if cleanFlags == .command && Self.matchesCommandLetter("z", fallbackKeyCode: UInt16(kVK_ANSI_Z), event: event) && nav.searchQuery.isEmpty && store.canUndoDelete {
            store.undoLastDelete()
            return nil
        }

        // 10. Cmd+1...9 (Caps Lock, NumPad, AZERTY, Cyrillic safe)
        if cleanFlags == .command, let digit = Self.digitKeyCodeMap[event.keyCode] {
            nav.flushPendingSearchIfNeeded()
            let items = nav.filteredItems
            let idx = digit - 1
            if idx < items.count {
                pasteItem(items[idx], plainTextOnly: false)
            }
            return nil
        }

        // 11. Safe Cmd+Backspace: NEVER delete cards when search has text, NEVER silently delete pinned!
        if cleanFlags == .command && event.keyCode == UInt16(kVK_Delete) {
            if !nav.searchQuery.isEmpty {
                return event
            }
            nav.flushPendingSearchIfNeeded()
            let items = nav.filteredItems
            if nav.selectedIndex >= 0 && nav.selectedIndex < items.count {
                let item = items[nav.selectedIndex]
                if item.isPinned {
                    nav.pendingPinnedDeleteItem = item
                } else {
                    store.deleteItem(item, allowUndo: true)
                    nav.clampSelection()
                }
                return nil
            }
        }

        return event
    }

    private static func matchesCommandLetter(_ asciiLetter: String, fallbackKeyCode: UInt16, event: NSEvent) -> Bool {
        if let chars = event.charactersIgnoringModifiers?.lowercased(), chars.count == 1,
           let scalar = chars.unicodeScalars.first, scalar.isASCII && CharacterSet.letters.contains(scalar) {
            return chars == asciiLetter
        }
        return event.keyCode == fallbackKeyCode
    }

    func showOnboarding() {
        UserDefaults.standard.set(true, forKey: Self.onboardingCompletedKey)
        UserDefaults.standard.set(true, forKey: Self.initialWelcomeShownKey)
        if onboardingController == nil {
            onboardingController = OnboardingWindowController(
                store: store,
                hotKeyManager: hotKeyManager,
                pasteService: pasteService,
                settings: settings,
                onComplete: { [weak self] in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                        self?.showPopup()
                    }
                }
            )
        }
        onboardingController?.show()
    }

    func togglePopup() {
        if let panel, panel.isVisible {
            hidePopup()
        } else {
            showPopup()
        }
    }

    func showPopup() {
        guard let panel else { return }
        pasteService.captureTargetForSession()
        pasteService.startTrustPolling()
        store.refreshPasteboardAccessState()
        store.pruneExpiredAndExcess(saveIfChanged: true)
        settings.refreshLaunchAtLoginStatus()

        let caretRect = pasteService.focusedCaretScreenRect()
        nav.prepareForOpen(pointerLocation: NSEvent.mouseLocation)

        panel.positionSmart(caretRect: caretRect)
        panel.orderFrontRegardless()
        panel.makeKey()
        installGlobalClickMonitor()
        installLocalMouseMoveMonitor()
    }

    private func hidePopup() {
        removeGlobalClickMonitor()
        removeLocalMouseMoveMonitor()
        pasteService.stopTrustPolling()
        panel?.orderOut(nil)
        nav.handleDidHide()
    }

    private func copyItemWithoutPasting(_ item: ClipItem) {
        store.copyItemToSystemPasteboard(item, plainTextOnly: false, targetBundleID: nil)
        hidePopup()
    }

    private func pasteItem(_ item: ClipItem, plainTextOnly: Bool) {
        let targetBundle = pasteService.targetBundleIdentifier
        store.copyItemToSystemPasteboard(item, plainTextOnly: plainTextOnly, targetBundleID: targetBundle)
        pasteService.prepareYieldFocusIfNeeded()
        if panel?.isVisible == true {
            hidePopup()
        }
        pasteService.activateAndPaste()
    }

    private func toggleQueueRecording() {
        store.pasteQueue.toggleRecording()
        store.showStatusToast(
            store.pasteQueue.isRecording ? L10n.queueStatusRecordingOn : L10n.queueStatusRecordingOff
        )
        updateStatusItemAppearance()
    }

    private func pasteNextFromQueue(fromPopup: Bool) {
        if !fromPopup {
            pasteService.captureTargetForSession()
        }
        guard let nextItem = store.dequeueNextQueuedItem() else {
            store.showStatusToast(L10n.queueStatusEmpty)
            updateStatusItemAppearance()
            return
        }
        let queueEmptied = store.pasteQueue.isEmpty
        pasteItem(nextItem, plainTextOnly: false)
        if queueEmptied {
            store.showStatusToast(L10n.queueStatusFinished)
        }
        updateStatusItemAppearance()
    }

    private func transformAndPasteItem(_ item: ClipItem, kind: TextTransformKind) {
        guard item.kind == .text, let rawText = store.loadFullText(for: item) else { return }
        let transformed = TextTransformer.transform(rawText, kind: kind)
        guard !transformed.isEmpty else { return }

        store.insertText(transformed, sourceAppName: item.sourceAppName)
        let targetBundle = pasteService.targetBundleIdentifier
        let hash = HashHelper.sha256(TextSearch.normalizeForDeduplication(transformed))
        if let saved = store.items.first(where: { $0.kind == .text && $0.contentHash == hash }) {
            store.copyItemToSystemPasteboard(saved, plainTextOnly: true, targetBundleID: targetBundle)
        } else {
            store.copyPlainTextToSystemPasteboard(transformed, targetBundleID: targetBundle)
        }
        pasteService.prepareYieldFocusIfNeeded()
        if panel?.isVisible == true {
            hidePopup()
        }
        pasteService.activateAndPaste()
    }
}

@main
struct ClipHistoryMain {
    private static var retainedDelegate: AppDelegate?

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        retainedDelegate = delegate
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
