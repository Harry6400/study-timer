import AppKit
import Carbon.HIToolbox
import SwiftUI
import StudyTimerCore

extension Preferences {
    var shortcutTitle: String { shortcut == .custom ? options.shortcut?.label ?? shortcut.label : shortcut.label }
}

@MainActor final class KeyCapture: NSView {
    var finish: ((NSEvent?) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window { window.makeFirstResponder(self) }
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return false }
        keyDown(with: event)
        return true
    }
    override func keyDown(with event: NSEvent) {
        if !event.isARepeat { finish?(Int(event.keyCode) == kVK_Escape ? nil : event) }
    }

    static func allowed(_ key: KeyCombo) -> Bool {
        let flags = key.modifiers
        guard (0...127).contains(key.code), flags & ~(cmdKey | shiftKey | optionKey | controlKey) == 0,
              flags & (cmdKey | optionKey | controlKey) != 0 else { return false }
        if flags == cmdKey || flags == cmdKey | shiftKey {
            if [kVK_ANSI_Q,kVK_ANSI_W,kVK_ANSI_Z,kVK_ANSI_C,kVK_ANSI_V,kVK_ANSI_X,kVK_ANSI_A,kVK_ANSI_H,kVK_ANSI_M,
                kVK_ANSI_0,kVK_ANSI_1,kVK_ANSI_Comma,kVK_Space,kVK_Tab,kVK_ANSI_3,kVK_ANSI_4,kVK_ANSI_5].contains(key.code) { return false }
        }
        return ![kVK_Escape,kVK_Tab,kVK_Return].contains(key.code)
    }
    static func combo(_ event: NSEvent) -> KeyCombo? {
        let modifiers: [(NSEvent.ModifierFlags,Int,String)] = [
            (.control,controlKey,"⌃"), (.option,optionKey,"⌥"), (.shift,shiftKey,"⇧"), (.command,cmdKey,"⌘")
        ]
        let flags = modifiers.filter { event.modifierFlags.contains($0.0) }
        let code = Int(event.keyCode)
        let symbols = [kVK_Space:"Space", kVK_LeftArrow:"←",kVK_RightArrow:"→",kVK_UpArrow:"↑",kVK_DownArrow:"↓",kVK_Delete:"⌫"]
        let text = symbols[code] ?? event.characters(byApplyingModifiers: [])?.uppercased() ?? ""
        guard !text.isEmpty, !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .privateUse }) else { return nil }
        let result = KeyCombo(code: code, modifiers: flags.reduce(0) { $0 | $1.1 }, label: flags.map(\.2).joined() + text)
        return allowed(result) ? result : nil
    }
    static func available(_ key: KeyCombo) -> Bool {
        guard allowed(key) else { return false }
        var probe: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x53545052, id: 2)
        let status = RegisterEventHotKey(UInt32(key.code), UInt32(key.modifiers), id, GetEventDispatcherTarget(),
                                         OptionBits(kEventHotKeyExclusive), &probe)
        if let probe { UnregisterEventHotKey(probe) }
        return status == noErr
    }
}

private struct KeyReceiver: NSViewRepresentable {
    let capture: (NSEvent?) -> Void
    func makeNSView(context: Context) -> KeyCapture { let view = KeyCapture(); view.finish = capture; return view }
    func updateNSView(_ nsView: KeyCapture, context: Context) { nsView.finish = capture }
}

struct ShortcutRecorder: View {
    @ObservedObject var model: AppModel
    @State private var recording = false
    @State private var issue: String?
    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack {
                if recording {
                    Text(tr("按组合键，Esc 取消", "Press keys, Esc cancels")).foregroundStyle(.secondary)
                        .background(KeyReceiver(capture: accept))
                } else {
                    Picker(tr("快捷键", "Shortcut"), selection: $model.preferences.shortcut) {
                        ForEach(ShortcutChoice.allCases.filter { $0 != .custom || model.preferences.options.shortcut != nil }, id: \.self) { value in
                            Text(value == .custom ? model.preferences.options.shortcut?.label ?? value.label : value.label).tag(value)
                        }
                    }.labelsHidden().frame(width: 126)
                }
                Button(recording ? tr("取消", "Cancel") : tr("录制", "Record")) {
                    recording.toggle(); issue = nil
                }
            }
            if let issue { Text(issue).foregroundStyle(.orange).font(.caption) }
        }.onDisappear { recording = false }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in recording = false }
    }
    private func accept(_ event: NSEvent?) {
        guard let event else { recording = false; issue = nil; return }
        guard let combo = KeyCapture.combo(event) else {
            issue = tr("请使用 ⌘、⌥ 或 ⌃，避开保留键", "Use ⌘, ⌥ or ⌃. Avoid reserved keys.")
            return
        }
        let current = model.preferences
        guard (!model.isVerification && !model.shortcutUnavailable && current.shortcutTitle == combo.label) || KeyCapture.available(combo) else {
            issue = tr("组合键已占用，请换一个", "Shortcut in use. Try another.")
            return
        }
        var next = current
        next.options.shortcut = combo
        next.shortcut = .custom
        model.preferences = next
        recording = false
        issue = nil
    }
}
