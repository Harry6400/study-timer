import SwiftUI
import StudyTimerCore

struct StudySummary {
    let goalEnabled: Bool
    let goalCount: Int
    let count: Int
    let reached: Int
    let total: TimeInterval
    var average: TimeInterval { count == 0 ? 0 : total / Double(count) }

    init(_ days: [DayTotal], today: Date, preferences: Preferences, calendar: StudyCalendar = StudyCalendar()) {
        let elapsed = days.filter { $0.date <= today }
        let targets = elapsed.compactMap { day -> Bool? in
            let minutes = preferences.goal(.day, on: day.date, calendar: calendar)
            return minutes > 0 ? day.seconds >= Double(minutes * 60) : nil
        }
        goalEnabled = !targets.isEmpty
        goalCount = targets.count
        count = elapsed.count
        reached = targets.filter { $0 }.count
        total = elapsed.reduce(0) { $0 + $1.seconds }
    }
}

struct StudyAnalysis {
    let summary: StudySummary
    let comparison: String
    let previous: TimeInterval
    let start: Date
    let end: Date
    private(set) var longest: TimeInterval = 0
    private(set) var times: [StudyDayPart: TimeInterval] = [:]
    private(set) var gapCounts = [0, 0, 0, 0]
    private(set) var gapSeconds: TimeInterval = 0
    var gapCount: Int { gapCounts.reduce(0, +) }

    init(index: StatisticsIndex, days: [Date], monthly: Bool, now: Date,
         live: StudyInterval?, preferences: Preferences) {
        let study = index.studyCalendar
        let cal = study.calendar
        let today = study.dayStart(for: now)
        let elapsed = days.filter { $0 <= today }
        start = elapsed.first ?? today
        end = elapsed.last ?? today
        summary = StudySummary(index.totals(on: elapsed, live: live), today: today, preferences: preferences, calendar: study)

        // An unfinished week/month compares through the same local time, including 00:00–04:00.
        let previousStart = cal.date(byAdding: monthly ? .month : .day, value: monthly ? -1 : -7, to: start)!
        let previousDays = monthly ? study.days(containing: previousStart, period: .month)
            : elapsed.compactMap { cal.date(byAdding: .day, value: -7, to: $0) }
        let complete = end < today
        let comparable = complete ? previousDays : Array(previousDays.prefix(elapsed.count))
        comparison = monthly ? (complete ? tr("上月", "Last month") : tr("上月同期", "Last month to date")) : tr("上周同期", "Previous week")
        var prior: TimeInterval = 0
        for (i, day) in comparable.enumerated() {
            if !complete && i == elapsed.count - 1 {
                let delta = cal.dateComponents([.day], from: today, to: day).day ?? 0
                let cutoff = cal.date(byAdding: .day, value: delta, to: now) ?? study.nextDay(day)
                prior += index.intervals(on: day).reduce(0) {
                    $0 + max(0, min($1.end, cutoff).timeIntervalSince($1.start))
                }
            } else {
                prior += index.total(on: day)
            }
        }
        previous = prior

        for day in elapsed {
            let records = index.intervals(on: day, live: live)
            guard let first = records.first else { continue }
            let parts = StudyDayParts(clock: StudyClock(day: day, calendar: study))
            var segmentStart = first.start
            var lastEnd = first.start
            for record in records {
                let gap = record.start.timeIntervalSince(lastEnd)
                if gap > 0 {
                    gapCounts[gap < 300 ? 0 : gap < 900 ? 1 : gap < 1800 ? 2 : 3] += 1
                    gapSeconds += gap
                    segmentStart = record.start
                }
                lastEnd = record.end
                longest = max(longest, record.end.timeIntervalSince(segmentStart))
                for band in parts.bands {
                    let overlap = min(record.end, band.time.upperBound).timeIntervalSince(max(record.start, band.time.lowerBound))
                    if overlap > 0 { times[band.part, default: 0] += overlap }
                }
            }
        }
    }
}

struct StudyAnalysisView: View {
    let data: StudyAnalysis
    @State private var showsGaps = false
    private let gapLabels = [tr("不足 5 分", "Under 5 min"), tr("5 至不足 15 分", "5 to <15 min"), tr("15 至不足 30 分", "15 to <30 min"), tr("30 分及以上", "30 min or more")]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(tr("学习分析", "Insights")).font(.title3.weight(.semibold))
                Spacer()
                Text("\(data.start.formatted(.dateTime.locale(AppLanguage.locale).month().day())) – \(data.end.formatted(.dateTime.locale(AppLanguage.locale).month().day()))")
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 20) {
                metric(tr("日均学习", "Daily average"), TimeInput.format(data.summary.average))
                if data.summary.goalEnabled { metric(tr("达标天数", "Goal met"), "\(data.summary.reached) / \(data.summary.goalCount)") }
                metric(tr("最长连续学习", "Longest session"), TimeInput.format(data.longest))
            }
            HStack {
                let delta = data.summary.total - data.previous
                Text(tr("本期 \(TimeInput.format(data.summary.total))", "Total \(TimeInput.format(data.summary.total))")).fontWeight(.medium)
                Spacer()
                if data.previous > 0 {
                    Text("\(data.comparison) \(TimeInput.format(data.previous))")
                    Text(abs(delta) < 1 ? tr("持平", "No change") : "\(delta > 0 ? "+" : "−")\(TimeInput.format(abs(delta)))")
                        .fontWeight(.semibold)
                } else { Text(tr("\(data.comparison)无记录", "No data for \(data.comparison.lowercased())")) }
            }.font(.callout).foregroundStyle(.secondary)
            Divider()
            HStack {
                Text(tr("学习时段占比", "Time of day")).font(.headline)
                Spacer()
                Text(tr("时长 · 占比", "Duration · Share")).font(.caption).foregroundStyle(.secondary)
            }
            if data.summary.total > 0 {
                VStack(spacing: 7) {
                    ForEach(StudyDayPart.allCases, id: \.self) { part in
                        let seconds = data.times[part, default: 0]
                        let proportion = seconds / data.summary.total
                        HStack(spacing: 10) {
                            Text(part.name)
                            bar(proportion, color: .teal)
                            Text(seconds < 3600 ? TimeInput.spokenDuration(seconds) : TimeInput.format(seconds))
                                .frame(width: 84, alignment: .trailing)
                            Text(proportion, format: .percent.precision(.fractionLength(1)))
                                .frame(width: 54, alignment: .trailing).foregroundStyle(.secondary)
                        }.accessibilityElement(children: .combine)
                    }
                }.font(.callout)
            } else {
                Text(tr("这段时间还没有学习记录。", "No sessions in this period.")).foregroundStyle(.secondary)
            }
            Divider()
            DisclosureGroup(isExpanded: $showsGaps) {
                gapDetails
            } label: {
                Text(tr("记录间隔", "Gaps between sessions")).font(.headline)
                Spacer()
                if data.gapCount > 0 {
                    Text(tr("\(data.gapCount) 次 · 合计 \(TimeInput.format(data.gapSeconds)) · 平均 \(TimeInput.format(data.gapSeconds / Double(data.gapCount)))", "\(data.gapCount) · Total \(TimeInput.format(data.gapSeconds)) · Average \(TimeInput.format(data.gapSeconds / Double(data.gapCount)))"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }.monospacedDigit().padding(20).frame(width: 488)
    }

    private var gapDetails: some View {
        VStack(alignment: .leading, spacing: 8) {
            if data.gapCount > 0 {
                VStack(spacing: 6) {
                    ForEach(gapLabels.indices, id: \.self) { i in
                        HStack {
                            Text(gapLabels[i]).frame(width: 110, alignment: .leading)
                            bar(Double(data.gapCounts[i]) / Double(data.gapCount), color: .secondary)
                            Text(tr("\(data.gapCounts[i]) 次", "\(data.gapCounts[i])")).frame(width: 52, alignment: .trailing)
                        }.accessibilityElement(children: .combine)
                    }
                }.font(.callout)
            } else {
                Text(tr("没有可统计的同日间隔。", "No gaps within a single study day.")).foregroundStyle(.secondary)
            }
            Text(tr("日均包含零记录日，不含未来日期。每天 04:00 分日，仅统计同一学习日相邻记录间的空档。间隔不代表休息。", "Averages include days with no sessions and exclude future dates. Gaps count only within the same study day, starting at 04:00. They may include time away."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(.top, 6)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 19, weight: .semibold, design: .rounded))
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func bar(_ ratio: Double, color: Color) -> some View {
        GeometryReader { geometry in
            Capsule().fill(.quaternary)
                .overlay(alignment: .leading) {
                    Capsule().fill(color).frame(width: geometry.size.width * min(1, max(0, ratio)))
                }
        }.frame(height: 6).accessibilityHidden(true)
    }
}
