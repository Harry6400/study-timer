import Foundation
import StudyTimerCore

struct ReviewMetrics {
    let total: Double
    let days: Int
    let active: Int
    let sessions: Int
    let typicalStart: Double?
    let typicalEnd: Double?
    let typicalLength: Double?
    let bestDay: DayTotal?
    let bestSession: StudyInterval?
    let streak: Int
    let streakEnd: Date?
    let met: Int
    let planned: Int

    init(index: StatisticsIndex, from: Date, through: Date, preferences: Preferences, live: StudyInterval?) {
        let study = index.studyCalendar
        let start = study.dayStart(for: min(from, through))
        let stop = study.nextDay(study.dayStart(for: max(from, through)))
        days = study.calendar.dateComponents([.day], from: start, to: stop).day ?? 1
        var byDay = [Date: [StudyInterval]]()
        var lengths = [Double]()
        var longest: StudyInterval?
        for row in index.records + [live].compactMap({ $0 }) where row.start < stop && row.end > start {
            var part = row
            part.start = max(start, row.start)
            part.end = min(stop, row.end)
            guard part.duration > 0 else { continue }
            if part.duration > longest?.duration ?? 0 { longest = part }
            lengths.append(part.duration)
            for (day, item) in study.split(part) { byDay[day, default: []].append(item) }
        }
        total = lengths.reduce(0,+)
        sessions = lengths.count
        active = byDay.count
        bestSession = longest
        var starts = [Double](), ends = [Double]()
        var peak: DayTotal?, previous: Date?, last: Date?
        var run = 0, record = 0, hits = 0
        for day in byDay.keys.sorted() {
            guard let rows = byDay[day], let first = rows.first, let final = rows.last else { continue }
            let clock = StudyClock(day: day, calendar: study)
            starts.append(clock.offset(for: first.start))
            ends.append(clock.offset(for: final.end))
            let seconds = rows.reduce(0) { $0 + $1.duration }
            if seconds > peak?.seconds ?? 0 { peak = DayTotal(date: day, seconds: seconds) }
            let goal = preferences.goal(.day, on: day, calendar: study)
            if goal > 0 && seconds >= Double(goal * 60) {
                hits += 1
                run = previous.map { study.nextDay($0) == day } == true ? run + 1 : 1
                if run > record { record = run; last = day }
                previous = day
            }
        }
        var count = 0, day = start
        while day < stop {
            if preferences.goal(.day, on: day, calendar: study) > 0 { count += 1 }
            day = study.nextDay(day)
        }
        met = hits; planned = count
        bestDay = peak; streak = record; streakEnd = last
        typicalStart = Self.median(starts)
        typicalEnd = Self.median(ends)
        typicalLength = Self.median(lengths)
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return (sorted[(values.count - 1) / 2] + sorted[values.count / 2]) / 2
    }
}

struct WeekReport {
    let days: [DayTotal]
    let prior: [DayTotal]
    let current: Double
    let previous: Double
    init(index: StatisticsIndex, now: Date, live: StudyInterval?) {
        let study = index.studyCalendar
        let today = study.dayStart(for: now)
        let dates = study.days(containing: today, period: .weekOfYear)
        let cutoff = study.calendar.date(byAdding: .day, value: -7, to: now)!
        days = index.totals(on: dates, live: live)
        prior = dates.map { date in
            let day = study.calendar.date(byAdding: .day, value: -7, to: date)!
            let sum = index.intervals(on: day).reduce(0.0) { $0 + max(0, min($1.end, cutoff).timeIntervalSince($1.start)) }
            return DayTotal(date: day, seconds: sum)
        }
        current = days.reduce(0) { $0 + $1.seconds }
        previous = prior.reduce(0) { $0 + $1.seconds }
    }
}

enum ReviewSpan: Int, CaseIterable {
    case year, semester, custom, all
    var name: String {
        switch self {
        case .year: tr("全年", "Year")
        case .semester: tr("学期", "Term")
        case .custom: tr("自定义", "Custom")
        case .all: tr("全部", "All")
        }
    }
    static func termStart(_ today: Date, calendar: Calendar) -> Date {
        let month = calendar.component(.month, from: today)
        let year = calendar.component(.year, from: today) - (month == 1 ? 1 : 0)
        return calendar.date(from: DateComponents(year: year, month: month >= 8 || month == 1 ? 8 : 2, day: 1, hour: 4))!
    }
}
