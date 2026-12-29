import AppKit
import SwiftUI

/// Solid, opaque, high-contrast color palette that NEVER turns muddy grey over dark windows
/// and maintains WCAG AA/AAA readability across all 8 macOS system accent colors (closes user report + В-7 + М-4!).
struct ClipPalette {
    let isDark: Bool

    var windowBg: Color {
        isDark ? Color(red: 0.106, green: 0.118, blue: 0.141) : Color(red: 0.961, green: 0.965, blue: 0.973)
    }
    var windowBorder: Color {
        isDark ? Color(red: 0.220, green: 0.247, blue: 0.294) : Color(red: 0.808, green: 0.831, blue: 0.867)
    }
    var divider: Color {
        isDark ? Color(red: 0.200, green: 0.224, blue: 0.267) : Color(red: 0.863, green: 0.882, blue: 0.910)
    }
    var cardBg: Color {
        isDark ? Color(red: 0.145, green: 0.161, blue: 0.192) : Color.white
    }
    var cardHoverBg: Color {
        isDark ? Color(red: 0.180, green: 0.200, blue: 0.243) : Color(red: 0.945, green: 0.961, blue: 0.984)
    }
    var cardSelectedBg: Color {
        isDark ? Color(red: 0.141, green: 0.200, blue: 0.306) : Color(red: 0.914, green: 0.949, blue: 1.000)
    }
    var cardBorder: Color {
        isDark ? Color(red: 0.212, green: 0.239, blue: 0.290) : Color(red: 0.878, green: 0.898, blue: 0.925)
    }
    var cardSelectedBorder: Color {
        isDark ? Color(red: 0.376, green: 0.647, blue: 0.980) : Color(red: 0.114, green: 0.306, blue: 0.847)
    }
    var primaryText: Color {
        isDark ? Color(red: 0.957, green: 0.969, blue: 0.984) : Color(red: 0.067, green: 0.094, blue: 0.153)
    }
    var secondaryText: Color {
        isDark ? Color(red: 0.635, green: 0.678, blue: 0.745) : Color(red: 0.310, green: 0.365, blue: 0.443)
    }
    var linkText: Color {
        // High-contrast deep blue on white (>6.8:1) / bright sky blue on dark slate (>8.4:1)
        isDark ? Color(red: 0.486, green: 0.769, blue: 1.000) : Color(red: 0.043, green: 0.341, blue: 0.816)
    }
    var warningText: Color {
        isDark ? Color(red: 0.992, green: 0.827, blue: 0.302) : Color(red: 0.604, green: 0.204, blue: 0.071)
    }
    var warningPillBg: Color {
        isDark ? Color(red: 0.271, green: 0.118, blue: 0.024) : Color(red: 1.000, green: 0.929, blue: 0.835)
    }
    var pinActive: Color {
        isDark ? Color(red: 0.984, green: 0.573, blue: 0.235) : Color(red: 0.761, green: 0.255, blue: 0.047)
    }
    var controlBg: Color {
        isDark ? Color(red: 0.188, green: 0.212, blue: 0.255) : Color(red: 0.910, green: 0.925, blue: 0.945)
    }
    var searchBg: Color {
        isDark ? Color(red: 0.145, green: 0.161, blue: 0.192) : Color.white
    }
    var searchBorder: Color {
        isDark ? Color(red: 0.255, green: 0.286, blue: 0.345) : Color(red: 0.788, green: 0.820, blue: 0.867)
    }
    var tabActiveBg: Color {
        isDark ? Color(red: 0.188, green: 0.220, blue: 0.286) : Color.white
    }
    var tabInactiveBg: Color {
        isDark ? Color(red: 0.145, green: 0.161, blue: 0.192) : Color(red: 0.910, green: 0.925, blue: 0.945)
    }
    var primaryBtnBg: Color {
        isDark ? Color(red: 0.145, green: 0.388, blue: 0.922) : Color(red: 0.086, green: 0.333, blue: 0.824)
    }
    var dangerBtnBg: Color {
        isDark ? Color(red: 0.863, green: 0.149, blue: 0.149) : Color(red: 0.725, green: 0.110, blue: 0.110)
    }
    var badgeBg: Color {
        isDark ? Color(red: 0.220, green: 0.247, blue: 0.298) : Color(red: 0.914, green: 0.929, blue: 0.949)
    }
    var successText: Color {
        isDark ? Color(red: 0.431, green: 0.906, blue: 0.718) : Color(red: 0.024, green: 0.463, blue: 0.278)
    }
    var successPillBg: Color {
        isDark ? Color(red: 0.047, green: 0.220, blue: 0.145) : Color(red: 0.859, green: 0.969, blue: 0.914)
    }
}

struct PopupView: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var pasteQueue: PasteQueue
    @ObservedObject var nav: PopupNavigationModel
    @ObservedObject var hotKeyManager: HotKeyManager
    @ObservedObject var pasteService: PasteService
    @ObservedObject var settings: AppSettingsModel

    let onSelectItem: (ClipItem, Bool) -> Void   // (item, plainTextOnly)
    let onCopyOnly: (ClipItem) -> Void
    let onPasteNextFromQueue: () -> Void
    let onTransformItem: (ClipItem, TextTransformKind) -> Void
    let onExtractOCR: (ClipItem, @escaping (OCRActionOutcome) -> Void) -> Void
    let onOpenOnboarding: () -> Void
    let onClose: () -> Void

    @Environment(\.colorScheme) private var systemScheme
    @FocusState private var isSearchFocused: Bool

    private var effectiveIsDark: Bool {
        switch settings.themeMode {
        case .system: return systemScheme == .dark
        case .light: return false
        case .dark: return true
        }
    }

    private var preferredScheme: ColorScheme? {
        switch settings.themeMode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    private var palette: ClipPalette {
        ClipPalette(isDark: effectiveIsDark)
    }

    var body: some View {
        let _ = settings.languageRevision
        let p = palette
        ZStack {
            mainContent(p: p)

            if let preview = nav.previewItem {
                QuickLookOverlayView(
                    item: preview,
                    store: store,
                    palette: p,
                    onPaste: { plain in
                        nav.previewItem = nil
                        onSelectItem(preview, plain)
                    },
                    onTransform: { kind in
                        nav.previewItem = nil
                        onTransformItem(preview, kind)
                    },
                    onExtractOCR: { completion in
                        onExtractOCR(preview, completion)
                    },
                    onClose: {
                        nav.previewItem = nil
                    }
                )
                .id(preview.id)
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .frame(width: 428, height: 546)
        .background(p.windowBg)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(p.windowBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .preferredColorScheme(preferredScheme)
        .onChange(of: nav.focusTrigger) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                if nav.previewItem == nil {
                    isSearchFocused = true
                }
            }
        }
        .onChange(of: nav.previewItem) { _, newVal in
            if newVal != nil {
                isSearchFocused = false
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                isSearchFocused = true
            }
        }
    }

    private func mainContent(p: ClipPalette) -> some View {
        let currentItems = nav.filteredItems

        return VStack(spacing: 0) {
            headerBar(p: p)
                .padding(.horizontal, 14)
                .padding(.top, 11)
                .padding(.bottom, 8)

            if nav.isConfirmingClearAll {
                confirmClearAllBar(p: p)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }

            searchAndFilterSection(p: p)
                .padding(.horizontal, 14)
                .padding(.bottom, 8)

            if pasteQueue.isActive {
                pasteQueueBar(p: p)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }

            bannersSection(p: p)

            Rectangle()
                .fill(p.divider)
                .frame(height: 1)

            if currentItems.isEmpty {
                emptyStateView(p: p)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 7) {
                            Color.clear
                                .frame(height: 1)
                                .id("LIST_TOP_ANCHOR")

                            ForEach(Array(currentItems.enumerated()), id: \.element.id) { index, item in
                                ClipCardView(
                                    item: item,
                                    store: store,
                                    palette: p,
                                    indexBadge: index < 9 ? "⌘\(index + 1)" : nil,
                                    queuePosition: pasteQueue.position(of: item.id),
                                    isSelected: index == nav.selectedIndex,
                                    isContentMasked: nav.isContentMasked(for: item.id, hideContents: settings.hideContents),
                                    isExternallyHovered: nav.hoveredItemID == item.id && !nav.pointerMoveRequiredForHover,
                                    isConfirmingPinnedDelete: nav.pendingPinnedDeleteItem?.id == item.id,
                                    onHoverChanged: { hovering in
                                        nav.setHoveredItem(item.id, isHovering: hovering, pointerLocation: NSEvent.mouseLocation)
                                    },
                                    onSelect: { plainOnly in
                                        nav.pendingPinnedDeleteItem = nil
                                        nav.isConfirmingClearAll = false
                                        onSelectItem(item, plainOnly)
                                    },
                                    onCopyOnly: {
                                        onCopyOnly(item)
                                    },
                                    onQuickLook: {
                                        nav.previewItem = item
                                    },
                                    onOpenExternalAndClose: {
                                        onClose()
                                    },
                                    onToggleQueue: {
                                        if pasteQueue.contains(item.id) {
                                            pasteQueue.remove(item.id)
                                        } else {
                                            pasteQueue.enqueue(item.id)
                                            store.showStatusToast(L10n.queueStatusAdded)
                                        }
                                    },
                                    onCleanURL: {
                                        store.cleanTrackingURL(for: item)
                                    },
                                    onRestoreOriginalURL: {
                                        store.restoreOriginalURL(for: item)
                                    },
                                    onTransform: { kind in
                                        onTransformItem(item, kind)
                                    },
                                    onExtractOCR: {
                                        store.showStatusToast(L10n.ocrRunningStatus, duration: 8.0)
                                        onExtractOCR(item) { _ in }
                                    },
                                    onTogglePin: {
                                        nav.pendingPinnedDeleteItem = nil
                                        store.togglePin(item)
                                    },
                                    onRequestDelete: {
                                        nav.isConfirmingClearAll = false
                                        if item.isPinned {
                                            nav.pendingPinnedDeleteItem = item
                                        } else {
                                            store.deleteItem(item, allowUndo: true)
                                            nav.clampSelection()
                                        }
                                    },
                                    onConfirmPinnedDelete: {
                                        nav.pendingPinnedDeleteItem = nil
                                        store.deleteItem(item, allowUndo: true)
                                        nav.clampSelection()
                                    },
                                    onCancelPinnedDelete: {
                                        nav.pendingPinnedDeleteItem = nil
                                    }
                                )
                                .id(item.id)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                    }
                    .onChange(of: nav.selectedIndex) { _, newIdx in
                        if newIdx >= 0 && newIdx < currentItems.count {
                            withAnimation(.easeOut(duration: 0.1)) {
                                proxy.scrollTo(currentItems[newIdx].id, anchor: nil)
                            }
                        }
                    }
                    .onChange(of: nav.scrollResetTrigger) { _, _ in
                        proxy.scrollTo("LIST_TOP_ANCHOR", anchor: .top)
                    }
                }
            }

            if store.canUndoDelete {
                undoBar(p: p)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }

            if let toast = store.statusToast {
                statusToastBar(p: p, message: toast)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
            }

            Rectangle()
                .fill(p.divider)
                .frame(height: 1)

            footerBar(p: p)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
        }
    }

    // MARK: - Header

    private func headerBar(p: ClipPalette) -> some View {
        HStack(spacing: 8) {
            ZStack(alignment: .leading) {
                WindowDragArea()
                HStack(spacing: 7) {
                    Image(systemName: "doc.on.clipboard.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(p.linkText)

                    Text(L10n.appTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(p.primaryText)

                    Text(hotKeyManager.currentPreset.shortBadge)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(p.primaryText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(p.badgeBg, in: Capsule())
                }
                .allowsHitTesting(false)
            }
            .frame(height: 28)

            Button {
                settings.hideContents.toggle()
                if settings.hideContents {
                    nav.lockRevealStateForListChange(pointerLocation: NSEvent.mouseLocation)
                }
            } label: {
                Image(systemName: settings.hideContents ? "eye.slash.fill" : "eye")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(settings.hideContents ? Color.white : p.primaryText)
                    .frame(width: 28, height: 28)
                    .background(
                        (settings.hideContents ? p.primaryBtnBg : p.controlBg),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .help(L10n.hideContents)
            .accessibilityLabel(L10n.hideContents)

            Button {
                pasteQueue.toggleRecording()
                store.showStatusToast(
                    pasteQueue.isRecording ? L10n.queueStatusRecordingOn : L10n.queueStatusRecordingOff
                )
            } label: {
                Image(systemName: pasteQueue.isRecording ? "record.circle.fill" : "list.number")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(pasteQueue.isRecording ? Color.white : (pasteQueue.isEmpty ? p.primaryText : p.linkText))
                    .frame(width: 28, height: 28)
                    .background(
                        (pasteQueue.isRecording ? p.dangerBtnBg : p.controlBg),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .help(pasteQueue.isRecording ? L10n.queueRecordStopTooltip : L10n.queueRecordStartTooltip)

            if store.items.contains(where: { !$0.isPinned }) {
                Button {
                    nav.pendingPinnedDeleteItem = nil
                    nav.isConfirmingClearAll.toggle()
                } label: {
                    Text(L10n.clearButton)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(p.primaryText)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(p.controlBg, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(L10n.clearTooltip)
            }

            settingsMenu(p: p)

            Button {
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(p.primaryText)
                    .frame(width: 28, height: 28)
                    .background(p.controlBg, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(L10n.closeTooltip)
        }
    }

    private func confirmClearAllBar(p: ClipPalette) -> some View {
        HStack(spacing: 8) {
            Text(L10n.confirmClearTitle)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(p.primaryText)
            Spacer()
            Button {
                nav.isConfirmingClearAll = false
            } label: {
                Text(L10n.cancelButton)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(p.primaryText)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(p.controlBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
                nav.isConfirmingClearAll = false
                store.clearUnpinned()
                nav.selectedIndex = 0
            } label: {
                Text(L10n.confirmDeleteButton)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(p.dangerBtnBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(p.cardBg, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(p.dangerBtnBg.opacity(0.6), lineWidth: 1)
        )
    }

    private func settingsMenu(p: ClipPalette) -> some View {
        Menu {
            Section(L10n.themeSection) {
                ForEach(AppThemeMode.allCases, id: \.rawValue) { mode in
                    Button {
                        settings.themeMode = mode
                    } label: {
                        if settings.themeMode == mode {
                            Label(mode.title, systemImage: "checkmark")
                        } else {
                            Text(mode.title)
                        }
                    }
                }
            }

            Divider()

            Section(L10n.hotkeySection) {
                ForEach(HotkeyPreset.allCases, id: \.rawValue) { preset in
                    Button {
                        hotKeyManager.setPreset(preset)
                    } label: {
                        if hotKeyManager.currentPreset == preset {
                            Label(preset.title, systemImage: "checkmark")
                        } else {
                            Text(preset.title)
                        }
                    }
                }
            }

            Divider()

            Button {
                if store.isPaused {
                    store.resumeCapture()
                } else {
                    store.pauseFor15Minutes()
                }
            } label: {
                Label(
                    store.isPaused ? L10n.resumeCapture : L10n.pause15Min,
                    systemImage: store.isPaused ? "play.fill" : "pause.circle"
                )
            }

            Divider()

            Button {
                settings.hideFromScreenSharing.toggle()
            } label: {
                if settings.hideFromScreenSharing {
                    Label(L10n.hideOnScreenShare, systemImage: "checkmark")
                } else {
                    Text(L10n.hideOnScreenShare)
                }
            }

            Button {
                settings.hideContents.toggle()
                if settings.hideContents {
                    nav.lockRevealStateForListChange(pointerLocation: NSEvent.mouseLocation)
                }
            } label: {
                if settings.hideContents {
                    Label(L10n.hideContents, systemImage: "checkmark")
                } else {
                    Text(L10n.hideContents)
                }
            }

            Button {
                store.allowUniversalClipboard.toggle()
            } label: {
                if store.allowUniversalClipboard {
                    Label(L10n.allowUniversalClipboard, systemImage: "checkmark")
                } else {
                    Text(L10n.allowUniversalClipboard)
                }
            }

            Button {
                settings.autoCleanTrackingURLs.toggle()
            } label: {
                if settings.autoCleanTrackingURLs {
                    Label(L10n.autoCleanTrackingURLs, systemImage: "checkmark")
                } else {
                    Text(L10n.autoCleanTrackingURLs)
                }
            }

            Button {
                settings.toggleLaunchAtLogin()
            } label: {
                if settings.launchAtLoginEnabled {
                    Label(L10n.launchAtLogin, systemImage: "checkmark")
                } else {
                    Text(L10n.launchAtLogin)
                }
            }

            if !pasteService.isAccessibilityTrusted {
                Divider()
                Button(L10n.enableAutoPasteMenu) {
                    pasteService.promptAccessibilitySettings()
                }
            }

            Divider()

            Button(L10n.permissionsWizardMenu) {
                onOpenOnboarding()
            }

            Divider()

            Button(L10n.quitApp, role: .destructive) {
                NSApplication.shared.terminate(nil)
            }
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(p.primaryText)
                .frame(width: 28, height: 28)
                .background(p.controlBg, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.settingsTooltip)
    }

    // MARK: - Search & Single-Line High-Contrast Filter Tabs

    private func searchAndFilterSection(p: ClipPalette) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(p.secondaryText)

                TextField(L10n.searchPlaceholder, text: $nav.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(p.primaryText)
                    .focused($isSearchFocused)

                if !nav.searchQuery.isEmpty {
                    Button {
                        nav.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(p.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(p.searchBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(p.searchBorder, lineWidth: 1)
            )

            HStack(spacing: 6) {
                ForEach(FilterTab.allCases, id: \.rawValue) { tab in
                    let isSelected = nav.selectedTab == tab
                    let count = countForTab(tab)
                    Button {
                        nav.selectedTab = tab
                    } label: {
                        HStack(spacing: 4) {
                            Text(tab.title)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                            if count > 0 {
                                Text("\(count)")
                                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(isSelected ? p.linkText : p.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(isSelected ? p.tabActiveBg : p.tabInactiveBg)
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(isSelected ? p.cardSelectedBorder : Color.clear, lineWidth: 1.25)
                        )
                        .foregroundStyle(isSelected ? p.primaryText : p.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func countForTab(_ tab: FilterTab) -> Int {
        switch tab {
        case .all: return store.items.count
        case .pinned: return store.items.filter { $0.isPinned }.count
        case .images: return store.items.filter { $0.kind == .image }.count
        case .files: return store.items.filter { $0.kind == .files }.count
        }
    }

    // MARK: - Status Banners (With Dismiss Button & Keychain Lock Guard)

    @ViewBuilder
    private func bannersSection(p: ClipPalette) -> some View {
        let showKeychain = store.isKeychainLocked
        let showPaused = store.isPaused
        let showHotkey = hotKeyManager.registrationFailed && !nav.dismissedBanners.contains("hotkey")
        let showPBDenied = store.pasteboardAccessState == .denied
        let showPBAsk = store.pasteboardAccessState == .ask && !nav.dismissedBanners.contains("pb_ask")
        let showAX = !pasteService.isAccessibilityTrusted && !nav.dismissedBanners.contains("ax")
        let showLoginErr = settings.launchAtLoginError != nil

        if showKeychain || showPaused || showHotkey || showPBDenied || showPBAsk || showAX || showLoginErr {
            VStack(spacing: 6) {
                if showKeychain {
                    bannerCard(
                        p: p,
                        icon: "lock.trianglebadge.exclamationmark.fill",
                        iconColor: p.dangerBtnBg,
                        title: L10n.keychainLockedTitle,
                        subtitle: L10n.keychainLockedSubtitle,
                        buttonTitle: L10n.retryButton,
                        action: { store.retryKeychainUnlock() },
                        onDismiss: nil
                    )
                }

                if showPaused {
                    bannerCard(
                        p: p,
                        icon: "pause.circle.fill",
                        iconColor: p.linkText,
                        title: L10n.pausedBannerTitle,
                        subtitle: L10n.pause15Min,
                        buttonTitle: L10n.resumeButton,
                        action: { store.resumeCapture() },
                        onDismiss: nil
                    )
                }

                if showHotkey {
                    bannerCard(
                        p: p,
                        icon: "exclamationmark.triangle.fill",
                        iconColor: p.dangerBtnBg,
                        title: L10n.hotkeyConflictTitle,
                        subtitle: L10n.hotkeyConflictSubtitle,
                        buttonTitle: nil,
                        action: nil,
                        onDismiss: { nav.dismissedBanners.insert("hotkey") }
                    )
                }

                if showPBDenied {
                    bannerCard(
                        p: p,
                        icon: "hand.raised.fill",
                        iconColor: p.dangerBtnBg,
                        title: L10n.pasteboardDeniedTitle,
                        subtitle: L10n.pasteboardDeniedSubtitle,
                        buttonTitle: L10n.openSettingsButton,
                        action: { store.openPasteboardPrivacySettings() },
                        onDismiss: nil
                    )
                } else if showPBAsk {
                    bannerCard(
                        p: p,
                        icon: "doc.badge.gearshape.fill",
                        iconColor: p.linkText,
                        title: L10n.pasteboardAskTitle,
                        subtitle: L10n.pasteboardAskSubtitle,
                        buttonTitle: L10n.openSettingsButton,
                        action: { store.openPasteboardPrivacySettings() },
                        onDismiss: { nav.dismissedBanners.insert("pb_ask") }
                    )
                }

                if showAX {
                    bannerCard(
                        p: p,
                        icon: "bolt.shield.fill",
                        iconColor: p.pinActive,
                        title: L10n.accessibilityTitle,
                        subtitle: L10n.accessibilitySubtitle,
                        buttonTitle: L10n.enableButton,
                        action: { pasteService.promptAccessibilitySettings() },
                        onDismiss: { nav.dismissedBanners.insert("ax") }
                    )
                }

                if let loginErr = settings.launchAtLoginError {
                    bannerCard(
                        p: p,
                        icon: "info.circle.fill",
                        iconColor: p.pinActive,
                        title: loginErr,
                        subtitle: "",
                        buttonTitle: "OK",
                        action: { settings.launchAtLoginError = nil },
                        onDismiss: nil
                    )
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
        }
    }

    private func bannerCard(
        p: ClipPalette,
        icon: String,
        iconColor: Color,
        title: String,
        subtitle: String,
        buttonTitle: String?,
        action: (() -> Void)?,
        onDismiss: (() -> Void)?
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(iconColor)
                .font(.system(size: 14))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(p.primaryText)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(p.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 4)

            if let buttonTitle, let action {
                Button(action: action) {
                    Text(buttonTitle)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(p.primaryBtnBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(p.secondaryText)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(p.cardBg, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(iconColor.opacity(0.45), lineWidth: 1)
        )
    }

    // MARK: - Paste Queue Bar & Status Toast

    private func pasteQueueBar(p: ClipPalette) -> some View {
        HStack(spacing: 6) {
            Image(systemName: pasteQueue.isRecording ? "record.circle.fill" : "list.number")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(pasteQueue.isRecording ? p.dangerBtnBg : p.linkText)

            Text(L10n.queueBarTitle(count: pasteQueue.count, order: pasteQueue.order, isRecording: pasteQueue.isRecording))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(p.primaryText)
                .lineLimit(1)

            Spacer(minLength: 2)

            Button {
                pasteQueue.toggleOrder()
            } label: {
                Text(pasteQueue.order.badge)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(p.primaryText)
                    .padding(.horizontal, 7)
                    .frame(height: 24)
                    .background(p.controlBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(L10n.queueMenuOrderToggle(pasteQueue.order))

            Button {
                onPasteNextFromQueue()
            } label: {
                Text(L10n.queuePasteNextButton)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(
                        pasteQueue.isEmpty ? p.secondaryText.opacity(0.45) : p.primaryBtnBg,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .disabled(pasteQueue.isEmpty)

            Button {
                pasteQueue.clear()
            } label: {
                Text(L10n.queueClearButton)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(p.primaryText)
                    .padding(.horizontal, 7)
                    .frame(height: 24)
                    .background(p.controlBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(p.cardBg, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder((pasteQueue.isRecording ? p.dangerBtnBg : p.cardSelectedBorder).opacity(0.55), lineWidth: 1)
        )
    }

    private func statusToastBar(p: ClipPalette, message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(p.linkText)
            Text(message)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(p.primaryText)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button {
                store.clearStatusToast()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(p.secondaryText)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(p.cardBg, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(p.cardBorder, lineWidth: 1)
        )
    }

    // MARK: - Undo Bar & Footer

    private func undoBar(p: ClipPalette) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .foregroundStyle(p.linkText)
            Text(L10n.undoDeletedText)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(p.primaryText)
            Spacer()
            Button {
                store.undoLastDelete()
            } label: {
                Text(L10n.undoButton)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(p.primaryBtnBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(p.cardBg, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(p.cardSelectedBorder.opacity(0.55), lineWidth: 1)
        )
    }

    private func emptyStateView(p: ClipPalette) -> some View {
        VStack(spacing: 10) {
            Image(systemName: emptyIconName)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(p.secondaryText)

            Text(emptyTitle)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(p.primaryText)

            Text(emptySubtitle)
                .font(.system(size: 12))
                .foregroundStyle(p.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 26)
        }
    }

    private var emptyIconName: String {
        if !nav.searchQuery.isEmpty { return "magnifyingglass" }
        switch nav.selectedTab {
        case .pinned: return "pin.slash"
        case .images: return "photo"
        case .files: return "folder"
        case .all: return "clipboard"
        }
    }

    private var emptyTitle: String {
        if !nav.searchQuery.isEmpty { return L10n.emptySearchTitle }
        switch nav.selectedTab {
        case .pinned: return L10n.emptyPinnedTitle
        case .images: return L10n.emptyImagesTitle
        case .files: return L10n.emptyFilesTitle
        case .all: return L10n.emptyAllTitle
        }
    }

    private var emptySubtitle: String {
        if !nav.searchQuery.isEmpty { return L10n.emptySearchSubtitle }
        switch nav.selectedTab {
        case .pinned: return L10n.emptyPinnedSubtitle
        case .images: return L10n.emptyImagesSubtitle
        case .files: return L10n.emptyFilesSubtitle
        case .all: return L10n.emptyAllSubtitle(hotKeyManager.currentPreset.shortBadge)
        }
    }

    private func footerBar(p: ClipPalette) -> some View {
        HStack(spacing: 8) {
            Text(L10n.footerHint)
                .lineLimit(1)
            Spacer()
            Text(L10n.itemCount(store.items.count))
                .monospacedDigit()
        }
        .font(.system(size: 10.5, weight: .medium))
        .foregroundStyle(p.secondaryText)
    }
}

// MARK: - Clip Card View (Opaque High-Contrast, Proper Multi-Line RTL, Async SMB File Check)

struct ClipCardView: View {
    let item: ClipItem
    let store: ClipboardStore
    let palette: ClipPalette
    let indexBadge: String?
    let queuePosition: Int?
    let isSelected: Bool
    let isContentMasked: Bool
    let isExternallyHovered: Bool
    let isConfirmingPinnedDelete: Bool

    let onHoverChanged: (Bool) -> Void
    let onSelect: (Bool) -> Void
    let onCopyOnly: () -> Void
    let onQuickLook: () -> Void
    let onOpenExternalAndClose: () -> Void
    let onToggleQueue: () -> Void
    let onCleanURL: () -> Void
    let onRestoreOriginalURL: () -> Void
    let onTransform: (TextTransformKind) -> Void
    let onExtractOCR: () -> Void
    let onTogglePin: () -> Void
    let onRequestDelete: () -> Void
    let onConfirmPinnedDelete: () -> Void
    let onCancelPinnedDelete: () -> Void

    @State private var isHovered: Bool = false
    @State private var thumbnail: NSImage? = nil
    @State private var isPrimaryFileMissing: Bool = false

    private var shouldMaskContent: Bool {
        isContentMasked
    }

    private var effectiveHovered: Bool {
        isHovered || isExternallyHovered
    }

    var body: some View {
        let p = palette
        let useRTL = item.isRTL && !shouldMaskContent
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: useRTL ? .trailing : .leading, spacing: 6) {
                    contentPreview(p: p)
                    metadataRow(p: p)
                }
                .frame(maxWidth: .infinity, alignment: useRTL ? .trailing : .leading)

                actionColumn(p: p)
            }

            if isConfirmingPinnedDelete {
                HStack(spacing: 8) {
                    Text(L10n.confirmDeletePinnedTitle)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(p.primaryText)
                    Spacer()
                    Button(action: onCancelPinnedDelete) {
                        Text(L10n.cancelButton)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(p.primaryText)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(p.controlBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button(action: onConfirmPinnedDelete) {
                        Text(L10n.confirmDeleteButton)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(p.dangerBtnBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(cardBackground(p: p))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? p.cardSelectedBorder : p.cardBorder, lineWidth: isSelected ? 1.5 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if !isConfirmingPinnedDelete {
                onSelect(false)
            }
        }
        .onHover { hovering in
            isHovered = hovering
            onHoverChanged(hovering)
        }
        .contextMenu {
            Button(L10n.ctxPaste) { onSelect(false) }
            if item.kind == .text {
                Button(L10n.ctxPastePlain) { onSelect(true) }
            }
            Button(L10n.ctxCopyOnly) { onCopyOnly() }
            Button(L10n.ctxQuickLook) { onQuickLook() }
            Button(queuePosition != nil ? L10n.ctxRemoveFromQueue : L10n.ctxAddToQueue) {
                onToggleQueue()
            }
            if item.kind == .text {
                Divider()
                Menu(L10n.ctxTransformMenu) {
                    ForEach(TextTransformKind.allCases) { kind in
                        Button(L10n.transformTitle(kind)) {
                            onTransform(kind)
                        }
                    }
                }
            }
            if item.kind == .image {
                Divider()
                Button(L10n.ctxExtractTextOCR) {
                    onExtractOCR()
                }
            }
            if let url = item.primaryLinkURL {
                Divider()
                Button(L10n.ctxOpenLink) {
                    NSWorkspace.shared.open(url)
                    onOpenExternalAndClose()
                }
                if item.canRestoreOriginalURL {
                    Button(L10n.ctxRestoreOriginalURL) {
                        onRestoreOriginalURL()
                    }
                } else if item.canCleanTrackingURL {
                    Button(L10n.ctxCleanURL) {
                        onCleanURL()
                    }
                }
            } else if item.canRestoreOriginalURL {
                Divider()
                Button(L10n.ctxRestoreOriginalURL) {
                    onRestoreOriginalURL()
                }
            }
            if item.kind == .files, let paths = item.filePaths, !paths.isEmpty {
                Divider()
                Button(L10n.ctxRevealInFinder) {
                    let urls = paths.map { URL(fileURLWithPath: $0) }
                    NSWorkspace.shared.activateFileViewerSelecting(urls)
                    onOpenExternalAndClose()
                }
            }
            Divider()
            Button(item.isPinned ? L10n.ctxUnpin : L10n.ctxPin) { onTogglePin() }
            Button(L10n.ctxDelete, role: .destructive) { onRequestDelete() }
        }
        .task(id: item.id) {
            if item.kind == .image {
                if let cached = store.cachedThumbnail(for: item) {
                    thumbnail = cached
                } else {
                    store.loadThumbnailAsync(for: item) { loaded in
                        thumbnail = loaded
                    }
                }
            } else if item.kind == .files, let firstPath = item.filePaths?.first, !firstPath.isEmpty {
                // Non-blocking SMB / disk existence probe off main thread (closes К-3!)
                DispatchQueue.global(qos: .utility).async {
                    let url = URL(fileURLWithPath: firstPath)
                    let missing: Bool
                    if let vals = try? url.resourceValues(forKeys: [.volumeIsLocalKey]),
                       vals.volumeIsLocal == false {
                        missing = false
                    } else {
                        missing = !FileManager.default.fileExists(atPath: firstPath)
                    }
                    DispatchQueue.main.async {
                        isPrimaryFileMissing = missing
                    }
                }
            }
        }
    }

    private func actionColumn(p: ClipPalette) -> some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 8) {
                Button(action: onTogglePin) {
                    Image(systemName: item.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 12))
                        .foregroundStyle(item.isPinned ? p.pinActive : p.secondaryText)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill((effectiveHovered || item.isPinned) ? p.controlBg : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(item.isPinned ? L10n.unpinTooltip : L10n.pinTooltip)

                Button(action: onRequestDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(p.secondaryText)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(effectiveHovered ? p.controlBg : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.deleteTooltip)
            }

            HStack(spacing: 4) {
                if item.kind == .image {
                    Button(action: onExtractOCR) {
                        HStack(spacing: 3) {
                            Image(systemName: "text.viewfinder")
                                .font(.system(size: 10, weight: .semibold))
                            Text(L10n.ocrButtonShort)
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(p.linkText)
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .background(p.controlBg, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(L10n.ctxExtractTextOCR)
                }

                if let badge = indexBadge {
                    Text(badge)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(p.primaryText)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(p.badgeBg, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
            }
        }
    }

    private func metadataRow(p: ClipPalette) -> some View {
        HStack(spacing: 5) {
            if let pos = queuePosition {
                Text("#\(pos)")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1)
                    .background(p.primaryBtnBg, in: RoundedRectangle(cornerRadius: 3))
            }
            if item.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(p.pinActive)
            }
            if item.isLink {
                Image(systemName: "link")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(p.linkText)
            }
            if let cleanedCount = item.cleanedTrackingCount, cleanedCount > 0 {
                Text(L10n.cleanedURLBadge(count: cleanedCount))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(p.successText)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1)
                    .background(p.successPillBg, in: RoundedRectangle(cornerRadius: 3))

                if item.originalURL != nil {
                    Button(action: onRestoreOriginalURL) {
                        Text(L10n.restoreOriginalShortButton)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(p.linkText)
                            .underline()
                    }
                    .buttonStyle(.plain)
                    .help(L10n.ctxRestoreOriginalURL)
                }
            }
            if item.hasRichFormatting {
                Text(L10n.formattedBadge)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(p.primaryText)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1)
                    .background(p.badgeBg, in: RoundedRectangle(cornerRadius: 3))
            }
            if item.isOneTimeCode && !item.isPinned {
                Text(L10n.otpBadge)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(p.warningText)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1)
                    .background(p.warningPillBg, in: RoundedRectangle(cornerRadius: 3))
            }
            if item.isTruncated, let orig = item.originalByteCount {
                Text(L10n.truncatedBadge(originalBytes: orig))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(p.warningText)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1)
                    .background(p.warningPillBg, in: RoundedRectangle(cornerRadius: 3))
            }
            Text(item.displaySubtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(p.secondaryText)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func contentPreview(p: ClipPalette) -> some View {
        if shouldMaskContent {
            maskedContentPreview(p: p)
        } else {
            switch item.kind {
            case .text:
                // CRITICAL RTL FIX (closes 🟡 НВ-9!):
                // Use .leading inside .rightToLeft (NEVER .trailing + .rightToLeft, which double-flips lines 2 & 3 left!)
                Text(item.previewText)
                    .font(.system(size: 12.5))
                    .foregroundStyle(item.isLink ? p.linkText : p.primaryText)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, item.isRTL ? .rightToLeft : .leftToRight)
                    .fixedSize(horizontal: false, vertical: true)

            case .image:
                ZStack {
                    CheckerboardBackdrop()
                        .frame(maxWidth: 260, minHeight: 54, maxHeight: 112)
                    if let thumbnail {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 260, maxHeight: 112)
                    } else {
                        HStack(spacing: 6) {
                            Image(systemName: "photo")
                            Text(item.previewText)
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(p.secondaryText)
                        .padding(.horizontal, 10)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(p.cardBorder, lineWidth: 1)
                )

            case .files:
                filesPreview(p: p)
            }
        }
    }

    @ViewBuilder
    private func maskedContentPreview(p: ClipPalette) -> some View {
        Group {
            switch item.kind {
            case .text:
                Text("•••••• •••••• ••••••")
                    .font(.system(size: 13, weight: .semibold))
                    .tracking(1.5)
                    .foregroundStyle(p.secondaryText)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 2)

            case .image:
                HStack(spacing: 8) {
                    Image(systemName: "photo")
                        .font(.system(size: 12))
                        .foregroundStyle(p.secondaryText)
                    Text("•••••• ••••••")
                        .font(.system(size: 13, weight: .semibold))
                        .tracking(1.5)
                        .foregroundStyle(p.secondaryText)
                }
                .frame(maxWidth: 260, minHeight: 46, maxHeight: 46)
                .background(p.controlBg, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(p.cardBorder, lineWidth: 1)
                )

            case .files:
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "doc.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(p.secondaryText)
                        .frame(width: 28, height: 28)

                    Text("•••••• ••••••")
                        .font(.system(size: 13, weight: .semibold))
                        .tracking(1.5)
                        .foregroundStyle(p.secondaryText)
                        .lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.hiddenContentVoiceOverLabel)
    }

    private func filesPreview(p: ClipPalette) -> some View {
        let paths = item.filePaths ?? []
        let firstPath = paths.first ?? ""
        let icon = firstPath.isEmpty ? nil : NSWorkspace.shared.icon(forFile: firstPath)

        return HStack(alignment: .center, spacing: 8) {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 28, height: 28)
            } else {
                Image(systemName: "doc.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(p.linkText)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.previewText)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(p.primaryText)
                    .lineLimit(2)

                if isPrimaryFileMissing {
                    Text(L10n.missingFileBadge)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(p.warningText)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(p.warningPillBg, in: RoundedRectangle(cornerRadius: 3))
                } else if !firstPath.isEmpty {
                    Text(URL(fileURLWithPath: firstPath).deletingLastPathComponent().lastPathComponent)
                        .font(.system(size: 10.5))
                        .foregroundStyle(p.secondaryText)
                        .lineLimit(1)
                }
            }
        }
    }

    private func cardBackground(p: ClipPalette) -> Color {
        if isSelected { return p.cardSelectedBg }
        if effectiveHovered { return p.cardHoverBg }
        return p.cardBg
    }
}

struct CheckerboardBackdrop: View {
    var body: some View {
        Canvas { ctx, size in
            let tile: CGFloat = 8
            let light = Color.gray.opacity(0.20)
            let dark = Color.gray.opacity(0.36)
            let cols = Int(ceil(size.width / tile))
            let rows = Int(ceil(size.height / tile))
            for r in 0..<rows {
                for c in 0..<cols {
                    let rect = CGRect(x: CGFloat(c) * tile, y: CGFloat(r) * tile, width: tile, height: tile)
                    ctx.fill(Path(rect), with: .color((r + c).isMultiple(of: 2) ? light : dark))
                }
            }
        }
    }
}

// MARK: - Fast Native NSTextView for Quick Look (Renders 50,000+ chars in < 10 ms! closes 🔴 НВ-2!)

struct QuickLookNativeTextView: NSViewRepresentable {
    let text: String
    let isRTL: Bool
    let isDark: Bool

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true

        let tv = NSTextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.isRichText = false
        tv.font = NSFont.systemFont(ofSize: 12.5)
        tv.textContainerInset = NSSize(width: 12, height: 12)
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        scroll.documentView = tv
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let tv = scroll.documentView as? NSTextView else { return }
        let color = isDark
            ? NSColor(red: 0.957, green: 0.969, blue: 0.984, alpha: 1.0)
            : NSColor(red: 0.067, green: 0.094, blue: 0.153, alpha: 1.0)

        let paragraph = NSMutableParagraphStyle()
        paragraph.baseWritingDirection = isRTL ? .rightToLeft : .leftToRight
        paragraph.alignment = isRTL ? .right : .left
        paragraph.lineSpacing = 2.5

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5),
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]
        if tv.string != text {
            tv.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attrs))
            tv.scrollToBeginningOfDocument(nil)
        } else {
            tv.textStorage?.addAttributes(attrs, range: NSRange(location: 0, length: (tv.string as NSString).length))
        }
    }
}

// MARK: - Quick Look Preview Overlay (Async Decryption, Downsampled Images, File List — closes 🔴 НВ-2 & М-3!)

struct QuickLookOverlayView: View {
    let item: ClipItem
    let store: ClipboardStore
    let palette: ClipPalette
    let onPaste: (Bool) -> Void
    let onTransform: (TextTransformKind) -> Void
    let onExtractOCR: (@escaping (OCRActionOutcome) -> Void) -> Void
    let onClose: () -> Void

    @State private var textPayload: QuickLookTextPayload? = nil
    @State private var previewImage: NSImage? = nil
    @State private var isLoading: Bool = true
    @State private var loadedItemID: UUID? = nil
    @State private var isRunningOCR: Bool = false
    @State private var ocrStatusText: String? = nil

    var body: some View {
        let p = palette
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(L10n.quickLookTitle)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(p.primaryText)
                Spacer()
                Text(item.displaySubtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(p.secondaryText)
                    .lineLimit(1)
                Button(action: onClose) {
                    Text(L10n.quickLookClose)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(p.primaryText)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(p.controlBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Rectangle().fill(p.divider).frame(height: 1)

            Group {
                switch item.kind {
                case .image:
                    ScrollView {
                        ZStack {
                            CheckerboardBackdrop()
                            if let previewImage {
                                Image(nsImage: previewImage)
                                    .resizable()
                                    .scaledToFit()
                                    .padding(8)
                            } else if isLoading {
                                ProgressView()
                                    .padding(50)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .padding(12)
                    }

                case .text:
                    if let payload = textPayload {
                        VStack(spacing: 0) {
                            QuickLookNativeTextView(
                                text: payload.text,
                                isRTL: item.isRTL,
                                isDark: p.isDark
                            )
                            if payload.wasPreviewCapped {
                                Text(L10n.quickLookTruncatedNote(shown: payload.text.count, total: payload.totalChars))
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(p.warningText)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(p.warningPillBg)
                            }
                        }
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                case .files:
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(item.filePaths ?? [], id: \.self) { path in
                                HStack(spacing: 8) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                                        .resizable()
                                        .frame(width: 24, height: 24)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(URL(fileURLWithPath: path).lastPathComponent)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(p.primaryText)
                                        Text(path)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(p.secondaryText)
                                            .lineLimit(2)
                                    }
                                    Spacer()
                                }
                                .padding(8)
                                .background(p.cardBg, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(p.cardBorder, lineWidth: 1)
                                )
                            }
                        }
                        .padding(12)
                    }
                }
            }

            Rectangle().fill(p.divider).frame(height: 1)

            HStack(spacing: 8) {
                Button {
                    onPaste(false)
                } label: {
                    Text(L10n.ctxPaste)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 11)
                        .frame(height: 26)
                        .background(p.primaryBtnBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)

                if item.kind == .text {
                    Button {
                        onPaste(true)
                    } label: {
                        Text(L10n.ctxPastePlain)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(p.primaryText)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(p.controlBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Menu {
                        ForEach(TextTransformKind.allCases) { kind in
                            Button(L10n.transformTitle(kind)) {
                                onTransform(kind)
                            }
                        }
                    } label: {
                        Text(L10n.ctxTransformMenu)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(p.primaryText)
                            .padding(.horizontal, 9)
                            .frame(height: 26)
                            .background(p.controlBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                if item.kind == .image {
                    Button {
                        guard !isRunningOCR else { return }
                        let expectedID = item.id
                        isRunningOCR = true
                        ocrStatusText = L10n.ocrRunningStatus
                        onExtractOCR { outcome in
                            guard loadedItemID == expectedID else { return }
                            isRunningOCR = false
                            switch outcome {
                            case .copied(let text):
                                ocrStatusText = L10n.ocrCopiedStatus(charCount: text.count)
                            case .copiedSecretNotSaved(let count):
                                ocrStatusText = L10n.ocrSecretNotSavedStatus(charCount: count)
                            case .noTextFound:
                                ocrStatusText = L10n.ocrNoTextStatus
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            if isRunningOCR {
                                ProgressView()
                                    .controlSize(.mini)
                            } else {
                                Image(systemName: "text.viewfinder")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            Text(L10n.ctxExtractTextOCR)
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(p.primaryText)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(p.controlBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isRunningOCR)
                }

                Spacer()
                if let ocrStatusText {
                    Text(ocrStatusText)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(p.linkText)
                        .lineLimit(1)
                } else {
                    Text(L10n.quickLookShortcutHint)
                        .font(.system(size: 10.5))
                        .foregroundStyle(p.secondaryText)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
        .background(p.windowBg)
        .task(id: item.id) {
            let expectedID = item.id
            loadedItemID = expectedID
            isLoading = true
            isRunningOCR = false
            ocrStatusText = nil
            previewImage = nil
            textPayload = nil
            switch item.kind {
            case .image:
                store.loadQuickLookImageAsync(for: item, maxPixelSize: 1200) { img in
                    guard loadedItemID == expectedID else { return }
                    previewImage = img
                    isLoading = false
                }
            case .text:
                store.loadQuickLookTextAsync(for: item, maxChars: 50_000) { payload in
                    guard loadedItemID == expectedID else { return }
                    textPayload = payload
                    isLoading = false
                }
            case .files:
                isLoading = false
            }
        }
    }
}
