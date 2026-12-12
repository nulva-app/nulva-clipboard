import ApplicationServices
import AppKit
import Carbon
import Combine
import Foundation

final class PasteService: ObservableObject {
    @Published private(set) var isAccessibilityTrusted: Bool = AXIsProcessTrusted()

    private(set) var lastObservedExternalApp: NSRunningApplication?
    private(set) var sessionTargetApp: NSRunningApplication?

    private var trustPollTimer: Timer?
    private var appActivateObserver: NSObjectProtocol?

    var targetBundleIdentifier: String? {
        sessionTargetApp?.bundleIdentifier ?? lastObservedExternalApp?.bundleIdentifier
    }

    init() {
        refreshTrustStatus()
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            lastObservedExternalApp = front
        }

        appActivateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self else { return }
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app.bundleIdentifier != Bundle.main.bundleIdentifier {
                self.lastObservedExternalApp = app
            }
        }
    }

    deinit {
        stopTrustPolling()
        if let obs = appActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
    }

    func captureTargetForSession() {
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            lastObservedExternalApp = front
            sessionTargetApp = front
        } else if let recent = lastObservedExternalApp, !recent.isTerminated {
            sessionTargetApp = recent
        } else {
            sessionTargetApp = nil
        }
    }

    func clearSessionTarget() {
        sessionTargetApp = nil
    }

    func refreshTrustStatus() {
        let trusted = AXIsProcessTrusted()
        if trusted != isAccessibilityTrusted {
            isAccessibilityTrusted = trusted
        }
    }

    func startTrustPolling() {
        refreshTrustStatus()
        trustPollTimer?.invalidate()
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.refreshTrustStatus()
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        trustPollTimer = timer
    }

    func stopTrustPolling() {
        trustPollTimer?.invalidate()
        trustPollTimer = nil
    }

    func promptAccessibilitySettings() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)

        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func focusedCaretScreenRect() -> NSRect? {
        guard AXIsProcessTrusted() else { return nil }
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let focusedObj = focusedRef,
              CFGetTypeID(focusedObj) == AXUIElementGetTypeID() else {
            return nil
        }
        let focusedElement = focusedObj as! AXUIElement

        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focusedElement, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
              let rangeVal = rangeRef else {
            return nil
        }

        var boundsRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            focusedElement,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeVal,
            &boundsRef
        ) == .success,
              let boundsVal = boundsRef,
              CFGetTypeID(boundsVal) == AXValueGetTypeID() else {
            return nil
        }

        var cgRect = CGRect.zero
        guard AXValueGetValue(boundsVal as! AXValue, .cgRect, &cgRect) else { return nil }
        guard cgRect.width >= 0, cgRect.height > 0, cgRect.height < 400 else { return nil }

        guard let primaryMaxY = NSScreen.screens.first?.frame.maxY else { return nil }
        let cocoaY = primaryMaxY - cgRect.origin.y - cgRect.height
        return NSRect(x: cgRect.origin.x, y: cocoaY, width: max(2, cgRect.width), height: cgRect.height)
    }

    func prepareYieldFocusIfNeeded() {
        guard let target = sessionTargetApp, !target.isTerminated else { return }
        if NSWorkspace.shared.frontmostApplication?.processIdentifier != target.processIdentifier {
            if #available(macOS 14.0, *) {
                NSApp.yieldActivation(to: target)
                target.activate()
            } else {
                target.activate(options: [.activateIgnoringOtherApps])
            }
        }
    }

    func activateAndPaste() {
        refreshTrustStatus()
        guard isAccessibilityTrusted else { return }
        guard let target = sessionTargetApp, !target.isTerminated else { return }

        if NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) {
                guard !target.isTerminated,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier else {
                    return
                }
                Self.synthesizeCommandV()
            }
            return
        }

        prepareYieldFocusIfNeeded()

        waitForVerifiedFrontmost(target: target, attemptsLeft: 27) { confirmed in
            guard confirmed, !target.isTerminated else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier else {
                    return
                }
                Self.synthesizeCommandV()
            }
        }
    }

    private func waitForVerifiedFrontmost(
        target: NSRunningApplication,
        attemptsLeft: Int,
        completion: @escaping (Bool) -> Void
    ) {
        if target.isTerminated {
            completion(false)
            return
        }
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier {
            completion(true)
            return
        }
        if attemptsLeft <= 0 {
            completion(false)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) { [weak self] in
            self?.waitForVerifiedFrontmost(target: target, attemptsLeft: attemptsLeft - 1, completion: completion)
        }
    }

    /// Resolves the exact physical keycode that produces Command+"v" across all macOS layouts:
    /// - Dvorak - QWERTY ⌘ (Apple uses QWERTY layout while Command is held -> kVK_ANSI_V!)
    /// - Turkish F / Dvorak / Colemak / AZERTY / QWERTZ (uses exact Cmd-layer translation!)
    /// - Non-Latin layouts (Russian / Ukrainian / Arabic / Hebrew, including paired with Turkish F -> checks ASCII-capable layout!)
    /// (closes К-7 & НВ-10!)
    static func virtualKeyCodeForPasteV() -> CGKeyCode {
        if let currentSource = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue() {
            if isQwertyCommandLayout(currentSource) {
                return CGKeyCode(kVK_ANSI_V)
            }
            if let code = findVirtualKeyCode(forASCII: 0x76, in: currentSource, modifierState: UInt32(cmdKey >> 8)) {
                return code
            }
        }

        if let asciiSource = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue() {
            if isQwertyCommandLayout(asciiSource) {
                return CGKeyCode(kVK_ANSI_V)
            }
            if let code = findVirtualKeyCode(forASCII: 0x76, in: asciiSource, modifierState: UInt32(cmdKey >> 8)) {
                return code
            }
            if let code = findVirtualKeyCode(forASCII: 0x76, in: asciiSource, modifierState: 0) {
                return code
            }
        }

        return CGKeyCode(kVK_ANSI_V)
    }

    private static func isQwertyCommandLayout(_ source: TISInputSource) -> Bool {
        guard let rawID = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else {
            return false
        }
        let idStr = (Unmanaged<CFString>.fromOpaque(rawID).takeUnretainedValue() as String).uppercased()
        return idStr.contains("DVORAK-QWERTY") || idStr.contains("DVORAK_QWERTY")
    }

    private static func findVirtualKeyCode(
        forASCII targetLower: UniChar,
        in source: TISInputSource,
        modifierState: UInt32
    ) -> CGKeyCode? {
        guard let rawLayout = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        let layoutData = Unmanaged<CFData>.fromOpaque(rawLayout).takeUnretainedValue() as Data
        let keyboardType = UInt32(LMGetKbdType())
        let targetUpper = targetLower - 32 // 'v' -> 'V'

        return layoutData.withUnsafeBytes { rawBuf -> CGKeyCode? in
            guard let ptr = rawBuf.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else {
                return nil
            }
            for code in 0..<128 {
                var deadKeyState: UInt32 = 0
                var chars: [UniChar] = [0, 0, 0, 0]
                var actualLen: Int = 0
                let status = UCKeyTranslate(
                    ptr,
                    UInt16(code),
                    UInt16(kUCKeyActionDown),
                    modifierState,
                    keyboardType,
                    OptionBits(kUCKeyTranslateNoDeadKeysBit),
                    &deadKeyState,
                    chars.count,
                    &actualLen,
                    &chars
                )
                if status == noErr && actualLen == 1 {
                    if chars[0] == targetLower || chars[0] == targetUpper {
                        return CGKeyCode(code)
                    }
                }
            }
            return nil
        }
    }

    private static func synthesizeCommandV() {
        guard let source = CGEventSource(stateID: .privateState) else { return }
        let vKey = virtualKeyCodeForPasteV()

        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false) else {
            return
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand

        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
