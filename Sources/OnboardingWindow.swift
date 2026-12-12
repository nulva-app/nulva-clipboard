import AppKit
import ApplicationServices
import SwiftUI

/// First-launch & permissions setup window for Nulva Clipboard.
/// Guides the user through Accessibility (auto-paste) and Paste from Other Apps (macOS 15.4+ / 26)
/// with live status checks, EN/RU toggle via `Localization.swift`, zero external dependencies,
/// and zero network requests.
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var statusPollTimer: Timer?

    private let store: ClipboardStore
    private let hotKeyManager: HotKeyManager
    private let pasteService: PasteService
    private let settings: AppSettingsModel
    private let onComplete: () -> Void

    init(
        store: ClipboardStore,
        hotKeyManager: HotKeyManager,
        pasteService: PasteService,
        settings: AppSettingsModel,
        onComplete: @escaping () -> Void
    ) {
        self.store = store
        self.hotKeyManager = hotKeyManager
        self.pasteService = pasteService
        self.settings = settings
        self.onComplete = onComplete
    }

    func show() {
        refreshPermissionsNow()

        if let existing = window {
            existing.title = L10n.onboardingWindowTitle
            applyWindowPreferences(existing)
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            startStatusPolling()
            return
        }

        let rootView = OnboardingView(
            store: store,
            hotKeyManager: hotKeyManager,
            pasteService: pasteService,
            settings: settings,
            onRefreshNow: { [weak self] in
                self?.refreshPermissionsNow()
            },
            onLanguageUpdated: { [weak self] in
                self?.window?.title = L10n.onboardingWindowTitle
            },
            onFinish: { [weak self] in
                self?.closeAndComplete()
            }
        )

        let hosting = NSHostingView(rootView: rootView)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 536),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = L10n.onboardingWindowTitle
        win.isReleasedWhenClosed = false
        win.contentView = hosting
        win.delegate = self
        applyWindowPreferences(win)
        win.center()

        self.window = win
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        startStatusPolling()
    }

    func updateThemeMode(_ mode: AppThemeMode) {
        guard let win = window else { return }
        switch mode {
        case .system:
            win.appearance = nil
        case .light:
            win.appearance = NSAppearance(named: .aqua)
        case .dark:
            win.appearance = NSAppearance(named: .darkAqua)
        }
    }

    func updateScreenSharingProtection(_ hide: Bool) {
        window?.sharingType = hide ? .none : .readOnly
    }

    func close() {
        stopStatusPolling()
        window?.orderOut(nil)
    }

    private func closeAndComplete() {
        stopStatusPolling()
        window?.orderOut(nil)
        onComplete()
    }

    private func applyWindowPreferences(_ win: NSWindow) {
        updateThemeMode(settings.themeMode)
        updateScreenSharingProtection(settings.hideFromScreenSharing)
    }

    private func refreshPermissionsNow() {
        pasteService.refreshTrustStatus()
        store.refreshPasteboardAccessState()
        settings.refreshLaunchAtLoginStatus()
    }

    private func startStatusPolling() {
        stopStatusPolling()
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.refreshPermissionsNow()
        }
        timer.tolerance = 0.4
        RunLoop.main.add(timer, forMode: .common)
        statusPollTimer = timer
    }

    private func stopStatusPolling() {
        statusPollTimer?.invalidate()
        statusPollTimer = nil
    }

    func windowWillClose(_ notification: Notification) {
        stopStatusPolling()
    }

    deinit {
        stopStatusPolling()
    }
}

private struct NulvaMarkBadge: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(red: 0.067, green: 0.071, blue: 0.086))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color(red: 0.165, green: 0.180, blue: 0.227), lineWidth: 1.25)
                )

            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                ZStack {
                    RoundedRectangle(cornerRadius: 0.6)
                        .fill(Color(red: 0.973, green: 0.980, blue: 0.988))
                        .frame(width: w * 0.095, height: h * 0.50)
                        .position(x: w * 0.3125, y: h * 0.50)

                    RoundedRectangle(cornerRadius: 0.6)
                        .fill(Color(red: 0.973, green: 0.980, blue: 0.988))
                        .frame(width: w * 0.095, height: h * 0.50)
                        .position(x: w * 0.6875, y: h * 0.50)

                    Path { path in
                        path.move(to: CGPoint(x: w * 0.266, y: h * 0.25))
                        path.addLine(to: CGPoint(x: w * 0.381, y: h * 0.25))
                        path.addLine(to: CGPoint(x: w * 0.734, y: h * 0.75))
                        path.addLine(to: CGPoint(x: w * 0.619, y: h * 0.75))
                        path.closeSubpath()
                    }
                    .fill(Color(red: 0.231, green: 0.510, blue: 0.965))
                }
            }
        }
        .frame(width: 34, height: 34)
    }
}

struct OnboardingView: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var hotKeyManager: HotKeyManager
    @ObservedObject var pasteService: PasteService
    @ObservedObject var settings: AppSettingsModel

    let onRefreshNow: () -> Void
    let onLanguageUpdated: () -> Void
    let onFinish: () -> Void

    @Environment(\.colorScheme) private var systemScheme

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

    private var successColor: Color {
        effectiveIsDark
            ? Color(red: 0.204, green: 0.827, blue: 0.600)
            : Color(red: 0.020, green: 0.471, blue: 0.341)
    }

    private var successPillBg: Color {
        effectiveIsDark
            ? Color(red: 0.047, green: 0.220, blue: 0.165)
            : Color(red: 0.859, green: 0.973, blue: 0.929)
    }

    var body: some View {
        let _ = settings.languageRevision
        let p = palette
        let axGranted = pasteService.isAccessibilityTrusted
        let pbState = store.pasteboardAccessState

        VStack(alignment: .leading, spacing: 14) {
            headerSection(p: p)

            Rectangle().fill(p.divider).frame(height: 1)

            permissionCard(
                p: p,
                icon: "hand.point.up.left.and.text",
                title: L10n.onboardingStep1Title,
                bodyText: L10n.onboardingStep1Body,
                statusText: axGranted ? L10n.onboardingStatusGranted : L10n.onboardingStatusNotGranted,
                isGranted: axGranted,
                isBlocked: false,
                buttonTitle: L10n.onboardingStep1Button,
                action: {
                    pasteService.promptAccessibilitySettings()
                }
            )

            permissionCard(
                p: p,
                icon: "doc.on.clipboard",
                title: L10n.onboardingStep2Title,
                bodyText: L10n.onboardingStep2Body,
                statusText: pasteboardStatusLabel(pbState),
                isGranted: pbState == .allowed,
                isBlocked: pbState == .denied,
                buttonTitle: L10n.onboardingStep2Button,
                action: {
                    store.openPasteboardPrivacySettings()
                }
            )

            quickStartCard(p: p)

            Spacer(minLength: 0)

            Rectangle().fill(p.divider).frame(height: 1)

            footerSection(p: p)
        }
        .padding(18)
        .frame(width: 500, height: 536)
        .background(p.windowBg)
        .preferredColorScheme(preferredScheme)
        .onAppear {
            onRefreshNow()
        }
    }

    private func headerSection(p: ClipPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 11) {
                NulvaMarkBadge()

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(L10n.onboardingBrandTitle)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(p.primaryText)

                        Text(L10n.onboardingBetaBadge)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(p.linkText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(p.badgeBg, in: Capsule())
                    }

                    Text(L10n.onboardingShortcutHint(hotKeyManager.currentPreset.shortBadge))
                        .font(.system(size: 11.5))
                        .foregroundStyle(p.secondaryText)
                }

                Spacer(minLength: 8)

                languageSwitcher(p: p)
            }

            Text(L10n.onboardingPrivacyTagline)
                .font(.system(size: 12.5))
                .foregroundStyle(p.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func languageSwitcher(p: ClipPalette) -> some View {
        let isRu = AppLanguage.isRussian
        return HStack(spacing: 3) {
            languagePill(p: p, label: "EN", active: !isRu) {
                settings.setLanguageOverride("en")
                onLanguageUpdated()
            }
            languagePill(p: p, label: "RU", active: isRu) {
                settings.setLanguageOverride("ru")
                onLanguageUpdated()
            }
        }
        .padding(3)
        .background(p.controlBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func languagePill(p: ClipPalette, label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11, weight: active ? .bold : .medium))
                .foregroundStyle(active ? p.primaryText : p.secondaryText)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(active ? p.cardBg : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    private func permissionCard(
        p: ClipPalette,
        icon: String,
        title: String,
        bodyText: String,
        statusText: String,
        isGranted: Bool,
        isBlocked: Bool,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(isGranted ? successColor : p.linkText)

                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(p.primaryText)

                Spacer(minLength: 6)

                HStack(spacing: 4) {
                    Image(systemName: isGranted ? "checkmark.circle.fill" : (isBlocked ? "xmark.circle.fill" : "clock.fill"))
                        .font(.system(size: 10.5))
                    Text(statusText)
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(isGranted ? successColor : (isBlocked ? p.dangerBtnBg : p.warningText))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    (isGranted ? successPillBg : p.warningPillBg),
                    in: Capsule()
                )
            }

            Text(bodyText)
                .font(.system(size: 11.5))
                .foregroundStyle(p.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button(action: action) {
                    Text(buttonTitle)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isGranted ? p.primaryText : Color.white)
                        .padding(.horizontal, 11)
                        .frame(height: 28)
                        .background(
                            (isGranted ? p.controlBg : p.primaryBtnBg),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                }
                .buttonStyle(.plain)

                Spacer()
            }
        }
        .padding(12)
        .background(p.cardBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isGranted ? successColor.opacity(0.45) : p.cardBorder, lineWidth: 1)
        )
    }

    private func quickStartCard(p: ClipPalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    settings.toggleLaunchAtLogin()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: settings.launchAtLoginEnabled ? "checkmark.square.fill" : "square")
                            .font(.system(size: 13))
                            .foregroundStyle(settings.launchAtLoginEnabled ? p.linkText : p.secondaryText)
                        Text(L10n.launchAtLogin)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(p.primaryText)
                    }
                }
                .buttonStyle(.plain)

                Spacer()
            }

            if let err = settings.launchAtLoginError {
                Text(err)
                    .font(.system(size: 11))
                    .foregroundStyle(p.warningText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 12))
                    .foregroundStyle(p.secondaryText)
                    .padding(.top, 1)
                Text(L10n.onboardingPrivacyFootnote)
                    .font(.system(size: 11))
                    .foregroundStyle(p.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(11)
        .background(p.cardBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(p.cardBorder, lineWidth: 1)
        )
    }

    private func footerSection(p: ClipPalette) -> some View {
        HStack(spacing: 10) {
            Button(action: onRefreshNow) {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                    Text(L10n.onboardingRecheckButton)
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(p.primaryText)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(p.controlBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)

            Spacer()

            Button(action: onFinish) {
                Text(L10n.onboardingDoneButton)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 16)
                    .frame(height: 32)
                    .background(p.primaryBtnBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private func pasteboardStatusLabel(_ state: PasteboardAccessState) -> String {
        switch state {
        case .allowed: return L10n.onboardingStatusGranted
        case .ask: return L10n.onboardingStatusAsk
        case .denied: return L10n.onboardingStatusDenied
        }
    }
}
