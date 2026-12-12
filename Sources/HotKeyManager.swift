import Carbon
import Combine
import Foundation

final class HotKeyManager: ObservableObject {
    static let shared = HotKeyManager()

    private static let defaultsKey = "selectedHotkeyPreset"

    @Published private(set) var currentPreset: HotkeyPreset
    @Published private(set) var registrationFailed: Bool = false

    static let queueRecordShortcutBadge = "⌃⌥C"
    static let queuePasteNextShortcutBadge = "⌃⌥V"

    var onHotKeyPressed: (() -> Void)?
    var onQueueRecordTogglePressed: (() -> Void)?
    var onQueuePasteNextPressed: (() -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var queueRecordHotKeyRef: EventHotKeyRef?
    private var queuePasteNextHotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    private init() {
        if let saved = UserDefaults.standard.string(forKey: Self.defaultsKey),
           let preset = HotkeyPreset(rawValue: saved) {
            self.currentPreset = preset
        } else {
            self.currentPreset = .ctrlV
        }
        installHandlerIfNeeded()
        registerCurrentPreset()
        registerQueueHotKeys()
    }

    func setPreset(_ preset: HotkeyPreset) {
        currentPreset = preset
        UserDefaults.standard.set(preset.rawValue, forKey: Self.defaultsKey)
        registerCurrentPreset()
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if let ref = queueRecordHotKeyRef {
            UnregisterEventHotKey(ref)
            queueRecordHotKeyRef = nil
        }
        if let ref = queuePasteNextHotKeyRef {
            UnregisterEventHotKey(ref)
            queuePasteNextHotKeyRef = nil
        }
    }

    func reregister() {
        registerCurrentPreset()
        registerQueueHotKeys()
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                if status == noErr {
                    let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                    switch hotKeyID.id {
                    case 1:
                        DispatchQueue.main.async {
                            manager.onHotKeyPressed?()
                        }
                        return noErr
                    case 2:
                        DispatchQueue.main.async {
                            manager.onQueueRecordTogglePressed?()
                        }
                        return noErr
                    case 3:
                        DispatchQueue.main.async {
                            manager.onQueuePasteNextPressed?()
                        }
                        return noErr
                    default:
                        break
                    }
                }
                return OSStatus(eventNotHandledErr)
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
    }

    private func registerCurrentPreset() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }

        let hotKeyID = EventHotKeyID(signature: OSType(0x434C5048), id: 1) // 'CLPH'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            currentPreset.keyCode,
            currentPreset.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRef = ref
            registrationFailed = false
        } else {
            hotKeyRef = nil
            registrationFailed = true
        }
    }

    /// Registers global Carbon hotkeys for Paste Queue without Input Monitoring permission:
    /// - ⌃⌥C (id 2): Toggle queue recording
    /// - ⌃⌥V (id 3): Paste next item from queue
    private func registerQueueHotKeys() {
        if let ref = queueRecordHotKeyRef {
            UnregisterEventHotKey(ref)
            queueRecordHotKeyRef = nil
        }
        if let ref = queuePasteNextHotKeyRef {
            UnregisterEventHotKey(ref)
            queuePasteNextHotKeyRef = nil
        }

        let modifiers = UInt32(controlKey | optionKey)

        let recordID = EventHotKeyID(signature: OSType(0x434C5048), id: 2)
        var recRef: EventHotKeyRef?
        if RegisterEventHotKey(UInt32(kVK_ANSI_C), modifiers, recordID, GetApplicationEventTarget(), 0, &recRef) == noErr {
            queueRecordHotKeyRef = recRef
        }

        let pasteNextID = EventHotKeyID(signature: OSType(0x434C5048), id: 3)
        var nextRef: EventHotKeyRef?
        if RegisterEventHotKey(UInt32(kVK_ANSI_V), modifiers, pasteNextID, GetApplicationEventTarget(), 0, &nextRef) == noErr {
            queuePasteNextHotKeyRef = nextRef
        }
    }
}
