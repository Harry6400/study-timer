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
            jump(-1)
            Button { calendarShown.toggle() } label: {
                Text(date, format: showsDays ? .dateTime.year().month().day().weekday() : .dateTime.year().month())
                    .font(.headline).monospacedDigit().frame(minHeight: 28)
            }
            .help("选择日期").accessibilityLabel("选择日期")
            .accessibilityValue(date.formatted(.dateTime.year().month().day()))
            .popover(isPresented: $calendarShown, arrowEdge: .bottom) {
                StudyCalendarView(selection: $date, now: now, onChoose: { calendarShown = false })
            }
            jump(1)
            Button(showsDays ? "今天" : "本月") { date = today }
                .buttonStyle(.bordered).controlSize(.small)
                .disabled(showsDays ? date == today : calendar.monthStart(containing: date) == calendar.monthStart(containing: today))
        }.buttonStyle(.borderless).fixedSize()
    }

    private func jump(_ direction: Int) -> some View {
        let name = showsDays ? "天" : "月"
        let title = "\(direction < 0 ? "前" : "后")一\(name)"
        let target = calendar.movedDay(date, component: showsDays ? .day : .month, value: direction, now: now)
        return Button { date = target } label: {
            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: 12, weight: .medium)).frame(width: 24, height: 28)
        }.disabled(showsDays ? target == date : calendar.monthStart(containing: target) == calendar.monthStart(containing: date))
            .help(title).accessibilityLabel(title)
    }
}
