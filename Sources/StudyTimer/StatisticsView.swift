import SwiftUI
import AppKit
import StudyTimerCore

private enum TrendPeriod: Int { case week, month }
private enum WeekWindow: Int { case recent, current }

private struct IntervalDraft: Identifiable {
    let entry: StudyInterval
    var pending: PendingStudyInterval?
    var id: UUID { entry.id }
}

private struct ShortIntervalConfirmation {
    let day: Date
    let ids: Set<UUID>
}

struct StatisticsView: View {
    @ObservedObject var model: AppModel
    @State private var selection = StatisticsSelection(today: StudyCalendar().dayStart(for: Date()))
    @State private var trendPeriod = CommandLine.arguments.contains("--verification-month") ? TrendPeriod.month : TrendPeriod.week
    @State private var weekWindow = WeekWindow.recent
    @State private var editor: IntervalDraft?
    @State private var selectedRecord: UUID?
    @State private var hoveredRecord: UUID?
    @State private var ringRecord: UUID?
    @State private var showsPending = false
    @State private var deleting: StudyInterval?
    @State private var shortIntervalConfirmation: ShortIntervalConfirmation?
    @State private var error: String?
    @State private var showsDailyGoal = false
    @State private var showsAnalysis = false
    private var studyCalendar: StudyCalendar { model.studyCalendar }
    private var date: Date { selection.date }
    private var detailDate: Date { isTimeline ? date : selection.detailDate }
    private var dateBinding: Binding<Date> {
        Binding(get: { selection.date }, set: { selection.navigate(to: $0) })
    }
    private var layoutBinding: Binding<StatisticsLayout> {
        Binding(get: { model.preferences.statisticsLayout }, set: { layout in
            model.synchronizeTime()
            if layout == .timeline { selection.navigate(to: min(detailDate, model.studyDay)) }
            if layout == .trend && trendPeriod == .week && !trendDays(now: model.now).contains(selection.detailDate) {
                trendPeriod = .month
            }
            model.preferences.statisticsLayout = layout
        })
    }
    private var entries: [StudyInterval] {
        var values = model.entries(on: detailDate, live: model.engine.liveInterval)
        if let id = model.activeID, let start = model.engine.state.activeStart,
           studyCalendar.dayStart(for: start) == detailDate, !values.contains(where: { $0.id == id }) {
            values.append(StudyInterval(id: id, start: start, end: start))
        }
        return values
    }
    private var isReview: Bool { model.preferences.statisticsLayout == .review }
    @State private var compactRings = false
    @State private var descending = false
    @State private var latestRequest = 0
    private func target(_ day: Date) -> Int { model.preferences.goal(.day, on: day, calendar: studyCalendar) }
    private var isTimeline: Bool { model.preferences.statisticsLayout == .timeline }

    var body: some View {
        page(now: model.now)
        .environment(\.locale, AppLanguage.locale)
        .onAppear {
            if let date = model.previewDay {
                selection.navigate(to: date)
                model.previewDay = nil
            } else { showToday() }
        }
        .onChange(of: model.correctionDraft, initial: true) { _, draft in
            if let draft {
                selection.navigate(to: studyCalendar.dayStart(for: draft.start))
                editor = IntervalDraft(entry: draft)
                model.correctionDraft = nil
            }
        }
        .onChange(of: model.statisticsPresentation) { _, _ in showToday() }
        .onChange(of: model.preferences.statisticsLayout) { _, _ in
            ringRecord = nil
            hoveredRecord = nil
        }
        .onChange(of: trendPeriod) { _, period in
            hoveredRecord = nil
            if period == .week && !trendDays(now: model.now).contains(selection.detailDate) { showToday() }
            else { selection.navigate(to: selection.detailDate) }
        }
        .onChange(of: weekWindow) { _, _ in
            hoveredRecord = nil
            showToday()
        }
        .onChange(of: deleting != nil) { _, presented in model.modalDepth = max(0, model.modalDepth + (presented ? 1 : -1)) }
        .onChange(of: shortIntervalConfirmation != nil) { _, presented in
            model.modalDepth = max(0, model.modalDepth + (presented ? 1 : -1))
        }
        .onChange(of: error != nil) { _, presented in model.modalDepth = max(0, model.modalDepth + (presented ? 1 : -1)) }
        .onChange(of: detailDate) { _, _ in
            selectedRecord = nil
            hoveredRecord = nil
            ringRecord = nil
            shortIntervalConfirmation = nil
        }
        .onChange(of: editor != nil) { _, presented in
            model.modalDepth = max(0, model.modalDepth + (presented ? 1 : -1))
        }
        .sheet(item: $editor) { draft in IntervalEditor(interval: draft.entry, model: model, pending: draft.pending) }
        .alert(tr("删除这段学习记录？", "Delete this session?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button(tr("取消", "Cancel"), role: .cancel) { deleting = nil }
            Button(tr("删除", "Delete"), role: .destructive) {
                if let deleting {
                    Task {
                        do { try await model.deleteInterval(id: deleting.id) }
                        catch { self.error = error.localizedDescription }
                    }
                }
                deleting = nil
            }
        }
        .alert(tr("清除今天不足 1 分钟的时段？", "Remove today’s sessions under one minute?"),
               isPresented: Binding(get: { shortIntervalConfirmation != nil },
                                    set: { if !$0 { shortIntervalConfirmation = nil } }),
               presenting: shortIntervalConfirmation) { confirmation in
            Button(tr("取消", "Cancel"), role: .cancel) {}
            Button(tr("清除", "Remove"), role: .destructive) {
                do { try model.clearShortIntervals(on: confirmation.day, confirmed: confirmation.ids) }
                catch { self.error = error.localizedDescription }
            }
        } message: { confirmation in
            Text(tr("将删除今天已保存的 \(confirmation.ids.count) 段短时段。此操作不可撤销。", "This will permanently remove \(confirmation.ids.count) short session(s) saved today."))
        }
        .alert(tr("无法修改记录", "Couldn’t update session"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button(tr("好", "OK")) { error = nil }
        } message: { Text(error ?? "") }
    }

    @Environment(\.colorScheme) private var scheme
    private var accent: Color { StudyStyle.accent(scheme) }

    private func page(now: Date) -> some View {
        VStack(spacing: 0) {
            HStack {
                if isReview {
                    Text(tr("学习复盘", "Study review")).font(.title3.weight(.semibold))
                } else if isTimeline {
                    StudyDateNavigator(date: dateBinding, now: now)
                } else if trendPeriod == .month {
                    StudyDateNavigator(date: dateBinding, showsDays: false, now: now)
                } else {
                    Text(tr("学习趋势", "Study trends")).font(.title3.weight(.semibold))
                        .help(weekRangeTitle(now: now))
                }
                Spacer()
                if !isReview && (model.canUndo || model.canRedo) {
                    Button { runHistory(undo: true) } label: { Image(systemName: "arrow.uturn.backward") }
                        .help(tr("撤销记录更改", "Undo changes")).disabled(!model.canUndo || !model.shortcutEnabled)
                    Button { runHistory(undo: false) } label: { Image(systemName: "arrow.uturn.forward") }
                        .help(tr("重做记录更改", "Redo changes")).disabled(!model.canRedo || !model.shortcutEnabled)
                }
                if isReview {
                    dailyGoalButton
                } else {
                    Menu {
                        Picker(tr("记录配色", "Session colors"), selection: $model.preferences.options.palette) {
                            ForEach(RecordPalette.allCases, id: \.self) { palette in
                                Text(palette.title).tag(palette)
                            }
                        }.pickerStyle(.inline)
                    } label: { Image(systemName: "paintpalette").frame(width: 24, height: 24) }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .help(tr("记录配色", "Session colors"))
                    Button { addRecord() } label: {
                        Label(isTimeline ? tr("补记", "Add Session") : tr("补记 ", "Add ") + detailDate.formatted(.dateTime.locale(AppLanguage.locale).month().day()), systemImage: "plus")
                    }.buttonStyle(HoverButtonStyle.action).foregroundStyle(accent)
                        .disabled(model.isMutating || model.timerWriteBlocked || detailDate > model.studyDay)
                }
            }.overlay {
                HoverSegments(title: tr("展示方式", "View"), selection: layoutBinding,
                              items: [(.timeline, tr("时间轴", "Timeline")), (.trend, tr("趋势", "Trends")), (.review, tr("复盘", "Review"))],
                              height: 28, radius: 14)
                    .frame(width: AppLanguage.current == .english ? 222 : 180)
            }.padding(.horizontal, 24).frame(height: 46)
            Divider()
            if isReview { ReviewView(model: model, open: openDay) }
            else if isTimeline { timelineLayout(now: now) }
            else { trendLayout(now: now) }
            WindowFooter(model: model)
        }
        .onChange(of: model.studyDay) { old, today in
            shortIntervalConfirmation = nil
            selection.dayChanged(from: old, to: today)
        }
    }

    private func trendDays(now: Date) -> [Date] {
        if trendPeriod == .month { return studyCalendar.days(containing: date, period: .month) }
        return weekWindow == .recent ? studyCalendar.recentSevenDays(endingAt: now)
            : studyCalendar.days(containing: now, period: .weekOfYear)
    }
    private func weekRangeTitle(now: Date) -> String {
        let days = trendDays(now: now)
        guard let a = days.first, let b = days.last else { return "" }
        return "\(a.formatted(.dateTime.locale(AppLanguage.locale).month().day())) – \(b.formatted(.dateTime.locale(AppLanguage.locale).month().day()))"
    }
    private var totalTitle: String {
        if trendPeriod == .month {
            if studyCalendar.monthStart(containing: date) == studyCalendar.monthStart(containing: model.studyDay) {
                return tr("本月累计", "This month")
            }
            let month = date.formatted(.dateTime.locale(AppLanguage.locale).year().month(.wide))
            return tr("\(month)累计", "Total for \(month)")
        }
        return weekWindow == .recent ? tr("近 7 天累计", "Last 7 days") : tr("本周累计", "This week")
    }

    private func timelineLayout(now: Date) -> some View {
        GeometryReader { geo in
            let narrow = geo.size.width < 920
            let short = geo.size.height < 520
            HStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: short ? 10 : 16) {
                        Text(date == model.studyDay ? tr("今日学习", "Today") : tr("当日学习", "Selected day"))
                            .foregroundStyle(.secondary)
                        liveContent(days: [date]) { _, live in
                            let seconds = model.total(on: date, live: live)
                            let goal = Double(target(date)) * 60
                            VStack(alignment: .leading, spacing: short ? 10 : 16) {
                                Text(StudyStyle.duration(seconds)).font(.system(size: 31, weight: .bold, design: .rounded))
                                    .lineLimit(1).minimumScaleFactor(0.7).help(TimeInput.format(seconds))
                                if goal > 0 {
                                    ProgressView(value: min(1, seconds / goal)).tint(accent)
                                        .accessibilityLabel(tr("每日目标进度", "Daily goal progress"))
                                }
                                HStack {
                                    if date == model.studyDay { dailyGoalButton }
                                    else if goal > 0 { Text(tr("目标 ", "Goal ") + StudyStyle.duration(goal)) }
                                    else { Text(tr("当日未设目标", "No goal on this day")).foregroundStyle(.secondary) }
                                    Spacer(minLength: 2)
                                    if goal > 0 {
                                        Text(seconds >= goal ? tr("已达标", "Met") : tr("还差 ", "Left ") + StudyStyle.duration(goal - seconds))
                                            .foregroundStyle(.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                                            .help(goalStatus(seconds: seconds, day: date))
                                    }
                                }
                            }
                        }
                        Divider().padding(.vertical, short ? 0 : 5)
                        liveContent(days: [model.studyDay]) { current, live in
                            let lookup = model.index.metrics(live: live)
                            StudyCalendarView(selection: dateBinding, compact: true, now: current, metrics: { day in
                                let values = lookup(day)
                                return (values.seconds, values.count, target(day))
                            })
                        }
                        HStack(spacing: 5) {
                            Text(tr("少", "Less"))
                            ForEach(1...4, id: \.self) { step in
                                RoundedRectangle(cornerRadius: 3).fill(accent.opacity(Double(step) * 0.14))
                                    .frame(width: 13, height: 11)
                            }
                            Text(tr("多", "More"))
                        }.font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical, short ? 14 : 23).frame(width: 236)
                }.frame(width: narrow ? 258 : 282).background(.primary.opacity(0.035))
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    if !compactRings { rings(compact: false, diameter: min(202, geo.size.height * 0.355)) }
                    recordTable
                }.padding(.horizontal, narrow ? 15 : 27).padding(.vertical, short ? 10 : 13)
            }
        }
    }

    private func rings(compact: Bool, diameter: CGFloat) -> some View {
        DayStudyRings(date: detailDate, intervals: model.entries(on: detailDate), calendar: studyCalendar,
                      today: model.studyDay, clockReadout: model.statisticsReadout, compact: compact, diameter: diameter,
                      activeID: model.activeID,
                      liveReadout: model.liveAffects([detailDate]) ? model.statisticsReadout : nil,
                      highlightedID: highlightedRecord, onSelect: editRecord, onVacantTime: addRecord(at:),
                      onRecordHover: { ringRecord = $0 }, previewAt: previewRecord)
    }

    private func trendLayout(now: Date) -> some View {
        let days = trendDays(now: now)
        // Only the values change on a timer tick. Format the axis outside the live subtree.
        let locale = AppLanguage.locale
        let calendar = studyCalendar.calendar
        let captions = Dictionary(uniqueKeysWithValues: days.map { day in
            let label = days.count > 7 ? String(calendar.component(.day, from: day)) :
                day.formatted(.dateTime.locale(locale).weekday(.abbreviated).day())
            return (day, TrendCaption(label: label, title: day.formatted(.dateTime.locale(locale).month().day())))
        })
        return GeometryReader { geo in
            let narrow = geo.size.width < 920
            let short = geo.size.height < 520
            let ringSize: CGFloat = narrow ? 118 : 148
            let gap: CGFloat = short ? 10 : 14
            VStack(alignment: .leading, spacing: gap) {
                liveContent(days: days) { _, live in
                    let lookup = model.index.metrics(live: live)
                    let totals = days.map { DayTotal(date: $0, seconds: lookup($0).seconds) }
                    let total = totals.reduce(0) { $0 + $1.seconds }
                    let summary = StudySummary(totals, today: model.studyDay, preferences: model.preferences, calendar: studyCalendar)
                    VStack(spacing: gap) {
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(totalTitle).foregroundStyle(.secondary)
                                Text(StudyStyle.duration(total)).help(TimeInput.format(total))
                                    .font(.system(size: 31, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.64)
                            }
                            Spacer(minLength: 0)
                            trendTools(days, summary: summary).fixedSize(horizontal: true, vertical: false)
                        }.frame(height: 60)
                        trendChart(totals, captions: captions).frame(height: geo.size.height * 0.37)
                    }
                }
                Divider()
                HStack(alignment: .top, spacing: narrow ? 16 : 30) {
                    VStack(alignment: .leading, spacing: short ? 10 : 14) {
                        liveContent(days: [detailDate]) { _, live in
                            let seconds = model.total(on: detailDate, live: live)
                            let day = detailDate.formatted(.dateTime.locale(AppLanguage.locale).month().day())
                            Text(day + "  ·  " + (detailDate > model.studyDay ? tr("未到", "Upcoming") : StudyStyle.duration(seconds)))
                                .font(.headline).lineLimit(1).minimumScaleFactor(0.78).help(detail(seconds, day: detailDate))
                        }
                        rings(compact: true, diameter: ringSize)
                    }.frame(width: ringSize * 2 + 20)
                    recordTable
                }.frame(maxHeight: .infinity, alignment: .top)
            }.padding(.horizontal, narrow ? 16 : 28).padding(.vertical, short ? 12 : 20)
        }
    }

    private func trendTools(_ days: [Date], summary: StudySummary) -> some View {
        VStack(alignment: .trailing, spacing: 9) {
            HStack(spacing: 10) {
                dailyGoalButton
                Button { showsAnalysis.toggle() } label: {
                    Label(tr("分析", "Insights"), systemImage: "chart.pie")
                }
                .buttonStyle(HoverButtonStyle.action).foregroundStyle(accent)
                .popover(isPresented: $showsAnalysis, arrowEdge: .bottom) {
                    liveContent(days: days) { current, live in
                        StudyAnalysisView(data: StudyAnalysis(index: model.index, days: days,
                            monthly: trendPeriod == .month, now: current, live: live, preferences: model.preferences))
                    }
                }
                HoverSegments(title: tr("统计范围", "Range"), selection: scope,
                              items: [(0, tr("近 7 天", "Last 7 Days")), (1, tr("本周", "This Week")), (2, tr("月", "Month"))])
                    .frame(width: AppLanguage.current == .english ? 248 : 182)
            }
            Group {
                let average = tr("日均 ", "Daily average ") + StudyStyle.duration(summary.average)
                let goal = tr("达标 \(summary.reached) / \(summary.goalCount) 天", "Goal met \(summary.reached)/\(summary.goalCount)")
                Text(summary.goalEnabled ? average + "   ·   " + goal : average)
                    .monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }

    private var scope: Binding<Int> {
        Binding(get: { trendPeriod == .month ? 2 : weekWindow == .recent ? 0 : 1 }, set: { value in
            trendPeriod = value == 2 ? .month : .week
            if value != 2 { weekWindow = value == 0 ? .recent : .current }
        })
    }

    private var dailyGoalButton: some View {
        let minutes = model.preferences.dailyGoalMinutes
        let duration = TimeInput.formatMinutes(Double(minutes) * 60)
        let name = model.preferences.goalEnabled ? tr("目标 ", "Goal ") + duration : tr("设置目标", "Set Goal")
        return Button { showsDailyGoal.toggle() } label: {
            Label(name, systemImage: "target").monospacedDigit().lineLimit(1)
        }
        .buttonStyle(HoverButtonStyle.action).foregroundStyle(accent)
        .help(tr("设置每日学习目标", "Set a daily goal"))
        .popover(isPresented: $showsDailyGoal, arrowEdge: .bottom) {
            PlanEditor(model: model)
        }
    }

    private struct TrendCaption {
        let label: String
        let title: String
    }

    private func trendChart(_ data: [DayTotal], captions: [Date: TrendCaption]) -> some View {
        let goals = data.map { Double(target($0.date)) * 60 }
        let maxValue = max(3600, goals.max() ?? 0, data.map(\.seconds).max() ?? 0)
        let unit = max(1800, ceil(maxValue / 5400) * 1800)
        let top = unit * 3
        let monthly = data.count > 7
        return GeometryReader { geo in
            let height = max(1, geo.size.height - 60)
            ZStack(alignment: .bottom) {
                ForEach(0..<4) { line in
                    Divider().offset(y: -30 - CGFloat(line) * height / 3)
                    Text(String(format: unit.truncatingRemainder(dividingBy: 3600) == 0 ? "%.0fh" : "%.1fh", unit * Double(line) / 3600)).font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .offset(x: -30, y: -23 - CGFloat(line) * height / 3)
                }
                Path { path in
                    let width = geo.size.width / Double(max(1, goals.count))
                    for (i, goal) in goals.enumerated() where goal > 0 {
                        let y = geo.size.height - 30 - height * goal / top
                        path.move(to: CGPoint(x: width * Double(i), y: y))
                        path.addLine(to: CGPoint(x: width * Double(i + 1), y: y))
                    }
                }.stroke(.secondary.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [5, 3]))
                if let goal = goals.last, goal > 0 {
                    Text(TimeInput.formatMinutes(goal)).font(.caption2).foregroundStyle(accent)
                        .offset(y: -23 - height * goal / top)
                        .frame(maxWidth: .infinity, alignment: .trailing).offset(x: 49)
                }
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(data) { day in
                        if let caption = captions[day.date] {
                            trendBar(day, caption: caption, height: height, top: top, monthly: monthly)
                        }
                    }
                }.frame(maxHeight: .infinity)
            }
        }.padding(.leading, 31).padding(.trailing, goals.last == 0 ? 0 : 53).focusable()
            .onKeyPress(keys: [.leftArrow, .rightArrow]) { key in
                guard let index = data.firstIndex(where: { $0.date == detailDate }) else { return .ignored }
                let next = index + (key.key == .rightArrow ? 1 : -1)
                if data.indices.contains(next), data[next].date <= model.studyDay { selection.preview(data[next].date) }
                return .handled
            }
            .onKeyPress(.return) { openDay(detailDate); return .handled }
            .accessibilityLabel(tr("趋势日期", "Trend date"))
            .accessibilityValue(detailDate.formatted(.dateTime.locale(AppLanguage.locale).month().day()))
    }

    private func openDay(_ day: Date) {
        guard day <= model.studyDay else { return }
        selection.navigate(to: day)
        model.preferences.statisticsLayout = .timeline
    }

    private func trendBar(_ day: DayTotal, caption: TrendCaption, height: CGFloat, top: Double, monthly: Bool) -> some View {
        let future = day.date > model.studyDay
        let selected = day.date == detailDate
        let label = caption.label
        let title = caption.title
        let value = future ? tr("未到", "Upcoming") : detail(day.seconds, day: day.date)
        return Button { openDay(day.date) } label: {
            VStack(spacing: 7) {
                Spacer(minLength: 0)
                if !monthly && !future {
                    Text(StudyStyle.duration(day.seconds)).lineLimit(1).minimumScaleFactor(0.72)
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(selected ? accent : .primary)
                }
                UnevenRoundedRectangle(topLeadingRadius: 7, topTrailingRadius: 7)
                    .fill(accent.opacity(selected ? 1 : 0.51).gradient)
                    .frame(maxWidth: monthly ? 17 : 66).frame(height: height * day.seconds / top)
                Text(label).font(.system(size: 12)).frame(height: 23).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity).background(accent.opacity(selected ? 0.08 : 0.001), in: RoundedRectangle(cornerRadius: 11))
                .contentShape(Rectangle())
        }.buttonStyle(HoverButtonStyle(radius: 11)).disabled(future).help(title + " · " + value)
            .accessibilityLabel(title).accessibilityValue(value)
            .onHover { inside in
                if inside && !future && day.date != detailDate { selection.preview(day.date) }
            }
    }

    private func detail(_ seconds: TimeInterval, day: Date) -> String {
        TimeInput.format(seconds) + (target(day) > 0 ? " · " + goalStatus(seconds: seconds, day: day) : "")
    }
    private func goalStatus(seconds: TimeInterval, day: Date) -> String {
        let remaining = Double(target(day)) * 60 - seconds
        if remaining <= 0 { return tr("已达标", "Goal met") }
        return tr("距目标 \(TimeInput.format(remaining, roundUp: true))", "\(TimeInput.format(remaining, roundUp: true)) to go")
    }

    private var highlightedRecord: UUID? {
        guard let id = ringRecord ?? hoveredRecord ?? selectedRecord, entries.contains(where: { $0.id == id }) else { return nil }
        return id
    }

    private var recordTable: some View {
        let rows = entries
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("学习记录", "Sessions")).fontWeight(.semibold)
                Text(String(rows.count)).foregroundStyle(.secondary)
                Spacer()
                if isTimeline {
                    Button { compactRings.toggle() } label: {
                        Image(systemName: compactRings ? "circle.circle" : "arrow.up.left.and.arrow.down.right")
                    }.help(compactRings ? tr("显示双环", "Show rings") : tr("展开记录", "Expand list"))
                }
                if rows.count > 1 {
                    Button { descending.toggle() } label: {
                        Image(systemName: descending ? "arrow.up" : "arrow.down")
                    }.help(descending ? tr("恢复时间顺序", "Oldest first") : tr("最新优先", "Newest first"))
                    Button(tr("最新", "Latest")) { latestRequest += 1 }
                }
                if !model.pendingIntervals.isEmpty { pendingButton }
                if detailDate == model.studyDay {
                    let ids = model.shortIntervalIDsToday
                    if !ids.isEmpty {
                        Button(tr("清理短记录 (\(ids.count))", "Clear <1 min (\(ids.count))")) {
                            shortIntervalConfirmation = ShortIntervalConfirmation(day: detailDate, ids: ids)
                        }.disabled(model.isMutating || model.timerWriteBlocked)
                    }
                }
            }
            .buttonStyle(HoverButtonStyle(inset: 4, height: 24))
            StudyRecordList(entries: rows, date: detailDate, calendar: studyCalendar, activeID: model.activeID,
                        readout: model.statisticsReadout, editsDisabled: model.isMutating || model.timerWriteBlocked,
                        selectedID: $selectedRecord, hoveredID: $hoveredRecord, ringID: ringRecord,
                        edit: editRecord, delete: { deleting = $0 }, compact: !isTimeline, descending: descending,
                        latestRequest: latestRequest, today: model.studyDay, model: model)
        }
    }

    private var pendingButton: some View {
        Button { showsPending.toggle() } label: {
            Label(tr("待校对 \(model.pendingIntervals.count) 段", "Review (\(model.pendingIntervals.count))"), systemImage: "clock.badge.exclamationmark")
        }.buttonStyle(HoverButtonStyle(inset: 5, height: 24))
            .disabled(model.timerWriteBlocked || model.isMutating)
            .popover(isPresented: $showsPending, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("待校对", "Needs review")).font(.headline)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(model.pendingIntervals) { pending in
                                Button { openPending(pending) } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(pending.original.start, format: .dateTime.month().day().hour().minute().second())
                                            Text(pending.original.end, format: .dateTime.month().day().hour().minute().second())
                                            Text(TimeInput.format(pending.duration)).foregroundStyle(.secondary).monospacedDigit()
                                        }
                                        Spacer()
                                        Text(tr("校对", "Review"))
                                    }.padding(5)
                                }.buttonStyle(HoverButtonStyle(inset: 5, height: 24))
                            }
                        }
                    }.frame(maxHeight: min(240, CGFloat(model.pendingIntervals.count) * 64))
                }.padding(14).frame(width: 270)
            }
    }

    @ViewBuilder private func liveContent<Content: View>(days: [Date], @ViewBuilder content: @escaping (Date, StudyInterval?) -> Content) -> some View {
        if model.liveAffects(days) { ReadoutContent(readout: model.statisticsReadout, content: content) }
        else { content(model.now, nil) }
    }
    private func runHistory(undo: Bool) {
        Task {
            do { if undo { try await model.undoRecord() } else { try await model.redoRecord() } }
            catch { self.error = error.localizedDescription }
        }
    }
    private func editRecord(_ entry: StudyInterval) {
        guard entry.id != model.activeID, !model.isMutating, !model.timerWriteBlocked else { return }
        editor = IntervalDraft(entry: model.index.record(id: entry.id) ?? entry)
    }

    private func previewRecord(at point: Date) -> StudyInterval? {
        guard !model.isMutating, !model.timerWriteBlocked, detailDate <= model.studyDay else { return nil }
        return studyCalendar.draft(on: detailDate, at: point, occupied: entries, now: model.now)
    }

    private func addRecord(at point: Date? = nil) {
        guard !model.isMutating, !model.timerWriteBlocked, detailDate <= model.studyDay else { return }
        guard let draft = studyCalendar.draft(on: detailDate, at: point, occupied: entries, now: model.now) else {
            if point == nil { error = tr("所选学习日没有可补记的空档。", "No free time on this day.") }
            return
        }
        editor = IntervalDraft(entry: draft)
    }

    private func openPending(_ pending: PendingStudyInterval) {
        let original = pending.original
        let date = min(original.start, model.now)
        let occupied = model.entries(on: date, live: model.engine.liveInterval)
        let hint = studyCalendar.draft(on: date, occupied: occupied, now: model.now,
                                       duration: pending.duration, locked: true)
        let start = hint?.start ?? min(original.start, model.now.addingTimeInterval(-pending.duration))
        let entry = StudyInterval(id: pending.id, start: start, end: start.addingTimeInterval(pending.duration),
                                  source: original.source)
        showsPending = false
        editor = IntervalDraft(entry: entry, pending: pending)
    }
    private func showToday() {
        selection.showToday(studyCalendar.dayStart(for: model.now))
    }
}

struct ReadoutContent<Content: View>: View {
    @ObservedObject var readout: LiveReadout
    @ViewBuilder let content: (Date, StudyInterval?) -> Content
    var body: some View { content(readout.now, readout.interval) }
}
