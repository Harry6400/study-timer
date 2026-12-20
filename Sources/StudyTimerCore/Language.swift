import Foundation
import Synchronization

public enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case system, chinese, english

    public func resolved(preferred: [String] = Locale.preferredLanguages) -> Self {
        guard self == .system else { return self }
        return preferred.first?.lowercased().hasPrefix("zh") == true ? .chinese : .english
    }

    // AppKit menus, SwiftUI views and background exports share the selected language.
    private static let selection = Mutex<AppLanguage>(.chinese)
    public static var current: Self { selection.withLock { $0 } }
    public static var locale: Locale { Locale(identifier: current == .english ? "en_US" : "zh_CN") }
    public func activate() {
        let value = resolved()
        Self.selection.withLock { $0 = value }
    }
}

public func tr(_ chinese: @autoclosure () -> String, _ english: @autoclosure () -> String) -> String {
    AppLanguage.current == .english ? english() : chinese()
}

public enum ShortcutChoice: String, CaseIterable, Codable, Sendable {
    case standard, timer, study, custom, disabled
    public var label: String {
        switch self {
        case .standard: "⌃⇧⌘P"
        case .timer: "⌥⌘T"
        case .study: "⌃⌥S"
        case .custom: tr("自定义", "Custom")
        case .disabled: tr("停用", "Off")
        }
    }
}
