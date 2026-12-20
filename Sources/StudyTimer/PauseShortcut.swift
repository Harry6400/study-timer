import Carbon.HIToolbox
import StudyTimerCore

@MainActor final class PauseShortcut {
    private static let identifier = EventHotKeyID(signature: 0x5354544D, id: 1)
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var action: (() -> Void)?

    var isRegistered: Bool { hotKey != nil }

    func register(_ shortcut: ShortcutChoice, combo: KeyCombo? = nil, action: @escaping () -> Void) {
        unregister()
        let key: (Int, Int)
        switch shortcut {
        case .standard: key = (kVK_ANSI_P, controlKey | shiftKey | cmdKey)
        case .timer: key = (kVK_ANSI_T, optionKey | cmdKey)
        case .study: key = (kVK_ANSI_S, controlKey | optionKey)
        case .custom:
            guard let combo, KeyCapture.allowed(combo) else { return }
            key = (combo.code, combo.modifiers)
        case .disabled: return
        }
        let target = GetEventDispatcherTarget()
        // Release fires once even if the key is held through keyboard repeat.
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        let handlerStatus = InstallEventHandler(target, { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard status == noErr else { return OSStatus(eventNotHandledErr) }
            let shortcut = Unmanaged<PauseShortcut>.fromOpaque(context).takeUnretainedValue()
            return MainActor.assumeIsolated { shortcut.handle(identifier) }
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard handlerStatus == noErr else { return }

        let keyStatus = RegisterEventHotKey(UInt32(key.0), UInt32(key.1), Self.identifier,
                                            target, OptionBits(kEventHotKeyExclusive), &hotKey)
        guard keyStatus == noErr else { unregister(); return }
        self.action = action
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
        action = nil
    }

    private func handle(_ identifier: EventHotKeyID) -> OSStatus {
        guard identifier.signature == Self.identifier.signature, identifier.id == Self.identifier.id,
              let action else { return OSStatus(eventNotHandledErr) }
        action()
        return noErr
    }
}
