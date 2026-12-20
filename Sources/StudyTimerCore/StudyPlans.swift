import Foundation

public enum RecordPalette: String, CaseIterable, Codable, Sendable {
    case cycle, daylight, sea
    public var title: String {
        switch self {
        case .cycle: tr("循环色", "Cycle")
        case .daylight: tr("昼夜渐变", "Daylight")
        case .sea: tr("海岸", "Coast")
        }
    }
}

public struct KeyCombo: Codable, Equatable, Sendable {
    public let code: Int
    public let modifiers: Int
    public let label: String
    public init(code: Int, modifiers: Int, label: String) {
        self.code = code
        self.modifiers = modifiers
        self.label = label
    }
}

public enum PlanPeriod: String, CaseIterable, Codable, Sendable {
    case day, week, month
    public var limit: Int { self == .day ? 1440 : self == .week ? 10080 : 44640 }
    public var title: String {
        switch self {
        case .day: tr("每日", "Daily")
        case .week: tr("每周", "Weekly")
        case .month: tr("每月", "Monthly")
        }
    }
}

public struct PlanChange: Equatable, Codable, Sendable {
    public let period: PlanPeriod
    public let effective: Int
    public let minutes: Int
}

public struct StudyOptions: Codable, Equatable, Sendable {
    public var palette: RecordPalette = .cycle
    public var systemAppearance = false
    public var snap = true
    public var fade = false
    public var widget = false
    public var idleMinutes = 0
    public var shortcut: KeyCombo?
    public var initialDailyMinutes: Int?
    public var plans: [PlanChange] = []
    public init() {}
    public var valid: Bool {
        guard [0, 5, 10, 15, 20, 30, 45, 60].contains(idleMinutes),
              (0...1440).contains(initialDailyMinutes ?? 0),
              plans.allSatisfy({ (0...$0.period.limit).contains($0.minutes) && (10101...99991231).contains($0.effective) })
        else { return false }
        if let key = shortcut {
            return (0...127).contains(key.code) && key.modifiers & ~0x1B00 == 0 &&
                key.modifiers & 0x1900 != 0 && (1...32).contains(key.label.count)
        }
        return true
    }
}

extension StudyCalendar {
    public func dayKey(_ day: Date) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return (parts.year ?? 0) * 10000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
    }
    public func periodStart(_ period: PlanPeriod, on day: Date) -> Date {
        switch period {
        case .day: dayStart(for: day)
        case .week: dateAtFour(on: calendar.dateInterval(of: .weekOfYear, for: dayStart(for: day))!.start)
        case .month: monthStart(containing: dayStart(for: day))
        }
    }
}

extension Preferences {
    // A zero-minute entry explicitly disables the goal. Preserve the old global
    // setting as the baseline for dates before the first recorded change.
    public func goal(_ period: PlanPeriod, on day: Date, calendar: StudyCalendar) -> Int {
        let key = calendar.dayKey(calendar.dayStart(for: day))
        if let value = options.plans.last(where: { $0.period == period && $0.effective <= key }) {
            return value.minutes
        }
        return period == .day ? (options.initialDailyMinutes ?? (goalEnabled ? dailyGoalMinutes : 0)) : 0
    }

    public mutating func setGoal(_ period: PlanPeriod, minutes: Int, on day: Date, calendar: StudyCalendar) {
        guard (0...period.limit).contains(minutes) else { return }
        let key = calendar.dayKey(calendar.periodStart(period, on: day))
        if period == .day {
            if options.initialDailyMinutes == nil { options.initialDailyMinutes = goalEnabled ? dailyGoalMinutes : 0 }
            goalEnabled = minutes > 0
            if goalEnabled { dailyGoalMinutes = minutes }
        }
        options.plans.removeAll { $0.period == period && $0.effective == key }
        options.plans.append(PlanChange(period: period, effective: key, minutes: minutes))
        options.plans.sort { $0.effective < $1.effective }
    }
}
