import SwiftUI
import StudyTimerCore

struct ReviewView: View {
    @ObservedObject var model: AppModel
    let open: (Date) -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var span = ReviewSpan.year
    @State private var chosenYear: Int?
    @State private var from: Date
    @State private var through: Date
    @State private var plan: PlanPeriod?
    private var study: StudyCalendar { model.studyCalendar }
    private var cal: Calendar { study.calendar }
    private var today: Date { model.studyDay }
    private var currentYear: Int { cal.component(.year, from: today) }
    private var year: Int { chosenYear ?? currentYear }
    private var accent: Color { StudyStyle.accent(scheme) }
    private var jan: Date { cal.date(from: DateComponents(year: year, month: 1, day: 1, hour: 4))! }
    private var dec: Date { cal.date(from: DateComponents(year: year, month: 12, day: 31, hour: 4))! }

    init(model: AppModel, open: @escaping (Date) -> Void) {
        self.model = model
        self.open = open
        _from = State(initialValue: model.studyCalendar.recentSevenDays(endingAt: model.studyDay)[0])
        _through = State(initialValue: model.studyDay)
    }

    private var bounds: (Date, Date) {
        switch span {
        case .year: (jan, min(dec, today))
        case .all: (min(today, model.records.first.map { study.dayStart(for: $0.start) } ?? today), today)
        case .semester, .custom: (study.dateAtFour(on: from), min(study.dateAtFour(on: through), today))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                rangeBar
                TimelineView(.periodic(from: .now, by: 60)) { _ in
                    content
                }
            }.padding(.horizontal, 26).padding(.vertical, 12)
        }
        .popover(isPresented: Binding(get: { plan != nil }, set: { if !$0 { plan = nil } })) {
            PlanEditor(model: model, initial: plan ?? .week)
        }
    }

    private var rangeBar: some View {
        HStack(spacing: 8) {
            if span == .year {
                Button { chosenYear = year - 1 } label: { Image(systemName: "chevron.left") }
                    .disabled(year <= 1).help(tr("上一年", "Previous year"))
                Text(String(year)).font(.title3.bold()).monospacedDigit()
                Button { chosenYear = year + 1 } label: { Image(systemName: "chevron.right") }
                    .disabled(year >= currentYear).help(tr("下一年", "Next year"))
            } else if span == .all {
                Text(tr("全部记录", "All sessions")).font(.headline)
            } else {
                DatePicker(tr("开始", "From"), selection: $from, in: ...through, displayedComponents: .date)
                    .labelsHidden().fixedSize()
                Text("–")
                DatePicker(tr("结束", "Through"), selection: $through, in: from...max(from,today), displayedComponents: .date)
                    .labelsHidden().fixedSize()
            }
            Spacer()
            HoverSegments(title: tr("复盘范围", "Review range"), selection: $span,
                          items: ReviewSpan.allCases.map { ($0, $0.name) }, height: 27).frame(width: 280)
        }.buttonStyle(HoverButtonStyle(inset: 7, height: 26))
        .onChange(of: span) { _, value in
            if value == .semester {
                through = today
                from = ReviewSpan.termStart(today, calendar: cal)
            }
        }
    }

    private var content: some View {
        let (first, last) = bounds
        let live = model.engine.liveInterval
        let stats = ReviewMetrics(index: model.index, from: first, through: last, preferences: model.preferences, live: live)
        let week = WeekReport(index: model.index, now: model.now, live: live)
        let month = model.totals(on: study.days(containing: today, period: .month), live: live).reduce(0) { $0 + $1.seconds }
        return VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(StudyStyle.duration(stats.total)).font(.system(size: 29, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.65).lineLimit(1)
                    Text(stamp(first) + " – " + stamp(last)).foregroundStyle(.secondary).font(.callout)
                }.frame(maxWidth: .infinity, alignment: .leading)
                metric(tr("学习天数", "Active days"), "\(stats.active) / \(stats.days)")
                metric(tr("日均学习", "Daily average"), StudyStyle.duration(stats.total / Double(max(1,stats.days))))
                metric(tr("学习记录", "Sessions"), "\(stats.sessions)")
                metric(tr("达标天数", "Goal days"), stats.planned == 0 ? "—" : "\(stats.met) / \(stats.planned)")
            }
            if span == .year {
                YearGrid(year: year, study: study, today: today, metrics: model.index.metrics(live: live), open: open)
                    .id(year)
            }
            Divider()
            HStack(alignment: .top, spacing: 23) {
                VStack(alignment: .leading, spacing: 11) {
                    section(tr("学习规律", "Study patterns"), tr("中位数", "Median"))
                    row(tr("开始学习", "Start"), clock(stats.typicalStart))
                    row(tr("结束学习", "Finish"), clock(stats.typicalEnd))
                    row(tr("单次专注", "Session"), stats.typicalLength.map(StudyStyle.duration) ?? "—")
                }
                Divider()
                VStack(alignment: .leading, spacing: 11) {
                    section(tr("历史纪录", "Personal records"), tr("所选范围", "Selected range"))
                    best(tr("单日最长", "Best day"), stats.bestDay?.date, stats.bestDay.map { StudyStyle.duration($0.seconds) })
                    best(tr("单次最长", "Longest"), stats.bestSession?.start, stats.bestSession.map { StudyStyle.duration($0.duration) })
                    best(tr("连续达标", "Goal streak"), stats.streakEnd, tr("\(stats.streak) 天", "\(stats.streak) days"))
                }
            }.fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack(alignment: .top, spacing: 23) {
                weekReport(week)
                Divider()
                VStack(alignment: .leading, spacing: 11) {
                    section(tr("当前目标", "Current goals"), "")
                    goal(.week, week.current)
                    goal(.month, month)
                }
            }.fixedSize(horizontal: false, vertical: true)
        }.monospacedDigit()
    }

    private func weekReport(_ week: WeekReport) -> some View {
        let delta = week.current - week.previous
        let peak = max(1, (week.days + week.prior).map(\.seconds).max() ?? 0)
        return VStack(alignment: .leading, spacing: 9) {
            section(tr("本周学习报告", "Weekly report"),
                    (delta < 0 ? "−" : delta > 0 ? "+" : "") + StudyStyle.duration(abs(delta)))
            HStack(spacing: 13) {
                legend(accent, tr("本周", "This week"), week.current)
                legend(.secondary, tr("上周同期", "Last week to date"), week.previous)
            }.font(.callout).lineLimit(1).minimumScaleFactor(0.8)
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(week.days.indices, id: \.self) { i in
                    let item = week.days[i], old = week.prior[i]
                    VStack(spacing: 4) {
                        HStack(alignment: .bottom, spacing: 3) {
                            RoundedRectangle(cornerRadius: 3).fill(accent).frame(width: 10, height: 52 * item.seconds / peak)
                            RoundedRectangle(cornerRadius: 3).fill(.secondary.opacity(0.5)).frame(width: 10, height: 52 * old.seconds / peak)
                        }.frame(height: 52, alignment: .bottom)
                        Text(item.date.formatted(.dateTime.locale(AppLanguage.locale).weekday(.abbreviated)))
                            .font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity).opacity(item.date > today ? 0.4 : 1)
                        .help(StudyStyle.duration(item.seconds) + " / " + StudyStyle.duration(old.seconds))
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func legend(_ color: Color, _ label: String, _ value: Double) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).foregroundStyle(.secondary)
            Text(StudyStyle.duration(value))
        }
    }

    private func goal(_ period: PlanPeriod, _ value: Double) -> some View {
        let minutes = model.preferences.goal(period, on: today, calendar: study)
        let limit = minutes == 0 ? tr("设置目标", "Set goal") : StudyStyle.duration(Double(minutes * 60))
        return Button { plan = period } label: {
            VStack(spacing: 7) {
                HStack {
                    Text(period == .week ? tr("本周", "This week") : tr("本月", "This month"))
                    Spacer()
                    Text(StudyStyle.duration(value))
                    Text("/ " + limit).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }
                ProgressView(value: minutes == 0 ? 0 : min(1, value / Double(minutes * 60))).tint(accent)
            }.padding(.vertical, 3).contentShape(Rectangle())
        }.buttonStyle(HoverButtonStyle())
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).foregroundStyle(.secondary)
            Text(value).font(.system(size: 17, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.75)
        }.frame(minWidth: 84, alignment: .leading)
    }
    private func stamp(_ date: Date) -> String {
        date.formatted(.dateTime.locale(AppLanguage.locale).year().month().day())
    }
    private func clock(_ offset: Double?) -> String {
        guard let offset else { return "—" }
        let minutes = 240 + Int(offset / 60)
        return String(format: "%02d:%02d", minutes / 60 % 24, minutes % 60) + (minutes >= 1440 ? " ⁺¹" : "")
    }
    private func section(_ title: String, _ note: String) -> some View {
        HStack { Text(title).font(.headline); Spacer(); Text(note).font(.callout).foregroundStyle(.secondary) }
    }
    private func row(_ name: String, _ text: String) -> some View {
        HStack { Text(name).foregroundStyle(.secondary); Spacer(); Text(text).fontWeight(.medium) }
    }
    private func best(_ name: String, _ date: Date?, _ value: String?) -> some View {
        HStack {
            Text(name).foregroundStyle(.secondary)
            Spacer()
            if let date {
                Button(stamp(date)) { open(study.dayStart(for: date)) }
                    .font(.callout).buttonStyle(.plain).foregroundStyle(accent)
            }
            Text(value ?? "—").fontWeight(.medium)
        }
    }
}

private struct YearGrid: View {
    let year: Int
    let study: StudyCalendar
    let today: Date
    let metrics: (Date) -> (seconds: TimeInterval, count: Int)
    let open: (Date) -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var hover: Date?
    private var cal: Calendar { study.calendar }
    private var accent: Color { StudyStyle.accent(scheme) }

    var body: some View {
        let jan = cal.date(from: DateComponents(year: year, month: 1, day: 1, hour: 4))!
        let first = study.periodStart(.week, on: jan)
        let end = cal.date(byAdding: .year, value: 1, to: jan)!
        let columns = ((cal.dateComponents([.day], from: first, to: end).day ?? 365) + 6) / 7
        let dates = (0..<(7 * columns)).map { cal.date(byAdding: .day, value: $0, to: first)! }
        let values = dates.map { metrics($0).seconds }
        return VStack(spacing: 6) {
            HStack {
                Text(tr("年度热力图", "Year in review")).font(.headline)
                if let hover {
                    Text(hover.formatted(.dateTime.locale(AppLanguage.locale).month().day()) + "  ·  " + StudyStyle.duration(metrics(hover).seconds))
                        .foregroundStyle(accent).monospacedDigit()
                }
                Spacer()
                Text(tr("少", "Less"))
                ForEach(0..<5) { level in
                    RoundedRectangle(cornerRadius: 2).fill(color(Double(level) * 7200)).frame(width: 11, height: 11)
                }
                Text(tr("多", "More"))
            }.font(.callout).foregroundStyle(.secondary)
            GeometryReader { geo in
                let step = (geo.size.width - 34) / CGFloat(columns)
                let h = min(16, step)
                let side = max(3, h - 2.5)
                ZStack(alignment: .topLeading) {
                    ForEach([0, 2, 4, 6], id: \.self) { r in
                        Text(dates[r].formatted(.dateTime.locale(AppLanguage.locale).weekday(.abbreviated)))
                            .offset(y: 19 + CGFloat(r) * h)
                    }
                    ForEach(1...12, id: \.self) { m in
                        let firstDay = cal.date(from: DateComponents(year: year, month: m, day: 1, hour: 4))!
                        let column = (cal.dateComponents([.day], from: first, to: firstDay).day ?? 0) / 7
                        Text(firstDay.formatted(.dateTime.locale(AppLanguage.locale).month(.abbreviated)))
                            .offset(x: 34 + CGFloat(column) * step)
                    }
                    Canvas { ctx, _ in
                        for (i, date) in dates.enumerated() where date >= jan && date < end {
                            let rect = CGRect(x: CGFloat(i/7) * step, y: CGFloat(i%7) * h, width: side, height: side)
                            let path = Path(roundedRect: rect, cornerRadius: 2.5)
                            ctx.fill(path, with: .color(date > today ? Color.primary.opacity(0.035) : color(values[i])))
                            if date == hover || date == today { ctx.stroke(path, with: .color(.primary), lineWidth: 1) }
                        }
                    }.frame(width: geo.size.width - 34, height: 7 * h)
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            if case .active(let p) = phase {
                                hover = pick(p, step, h, dates, jan, end)
                            } else { hover = nil }
                        }
                        .onTapGesture { p in if let day = pick(p, step, h, dates, jan, end) { open(day) } }
                        .focusable()
                        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .return]) { key in
                            let day = hover ?? min(today, dates.last(where: { $0 < end }) ?? jan)
                            if key.key == .return { open(day) }
                            else {
                                let shift = key.key == .leftArrow ? -7 : key.key == .rightArrow ? 7 : key.key == .upArrow ? -1 : 1
                                if let next = cal.date(byAdding: .day, value: shift, to: day), next >= jan, next < end, next <= today { hover = next }
                            }
                            return .handled
                        }
                        .accessibilityLabel(tr("年度学习热力图", "Annual study heatmap"))
                        .accessibilityValue(hover.map { $0.formatted(date: .long, time: .omitted) + " " + StudyStyle.duration(metrics($0).seconds) } ?? "")
                        .offset(x: 34, y: 19)
                }.foregroundStyle(.secondary).font(.caption)
            }.frame(height: 130)
        }
    }
    private func pick(_ p: CGPoint, _ step: CGFloat, _ h: CGFloat, _ dates: [Date], _ first: Date, _ end: Date) -> Date? {
        let row = Int(p.y / h), i = Int(p.x / step) * 7 + row
        guard row < 7, dates.indices.contains(i), dates[i] >= first, dates[i] < end, dates[i] <= today else { return nil }
        return dates[i]
    }
    private func color(_ seconds: Double) -> Color {
        seconds <= 0 ? .primary.opacity(0.085) : accent.opacity(0.22 + 0.78 * min(1, seconds / 28800))
    }
}
