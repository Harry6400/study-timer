import SwiftUI
import StudyTimerCore

struct DailyGoalDraft {
    private(set) var totalMinutes: Int

    init(minutes: Int) {
        totalMinutes = minutes.clamped(to: Preferences.dailyGoalMinutesRange)
    }

    var hours: Int {
        get { totalMinutes / 60 }
        set {
            let hour = newValue.clamped(to: 0...24)
            totalMinutes = hour * 60 + minutes.clamped(to: Self.minuteRange(for: hour))
        }
    }

    var minutes: Int {
        get { totalMinutes % 60 }
        set { totalMinutes = hours * 60 + newValue.clamped(to: minuteRange) }
    }

    var minuteRange: ClosedRange<Int> { Self.minuteRange(for: hours) }

    private static func minuteRange(for hours: Int) -> ClosedRange<Int> {
        switch hours {
        case 0: 1...59
        case 24: 0...0
        default: 0...59
        }
    }
}

private extension Int {
    func clamped(to range: ClosedRange<Int>) -> Int {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
