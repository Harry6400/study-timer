import SwiftUI
import StudyTimerCore

struct StudyDateNavigator: View {
    @Binding var date: Date
    var showsDays = true
    var now = Date()
    @State private var calendarShown = false
    private var calendar: StudyCalendar { StudyCalendar() }
    private var today: Date { calendar.dayStart(for: now) }

    var body: some View {
        HStack(spacing: 5) {
            Button { calendarShown.toggle() } label: {
                Text(showsDays ? date.formatted(.dateTime.locale(AppLanguage.locale).year().month(.wide).day()) : tr("学习趋势", "Study trends"))
                    .font(.title3.weight(.semibold)).monospacedDigit().padding(.horizontal, 5).frame(minHeight: 28)
            }
            .help(tr("选择日期", "Choose Date")).accessibilityLabel(tr("选择日期", "Choose Date"))
            .accessibilityValue(date.formatted(.dateTime.locale(AppLanguage.locale).year().month().day()))
            .popover(isPresented: $calendarShown, arrowEdge: .bottom) {
                StudyCalendarView(selection: $date, now: now, onChoose: { calendarShown = false })
            }
            HStack(spacing: 1) { jump(-1); jump(1) }.foregroundStyle(.secondary)
            if !showsDays && calendar.monthStart(containing: date) != calendar.monthStart(containing: today) {
                Button(tr("本月", "This Month")) { date = today }
                    .buttonStyle(.bordered).controlSize(.small)
            }
        }.buttonStyle(HoverButtonStyle()).fixedSize()
    }

    private func jump(_ direction: Int) -> some View {
        let title = showsDays
            ? (direction < 0 ? tr("前一天", "Previous day") : tr("后一天", "Next day"))
            : (direction < 0 ? tr("前一月", "Previous month") : tr("后一月", "Next month"))
        let target = calendar.movedDay(date, component: showsDays ? .day : .month, value: direction, now: now)
        return Button { date = target } label: {
            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: 12, weight: .medium)).frame(width: 24, height: 28)
        }.disabled(showsDays ? target == date : calendar.monthStart(containing: target) == calendar.monthStart(containing: date))
            .help(title).accessibilityLabel(title)
    }
}
