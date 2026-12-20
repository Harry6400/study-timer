import SwiftUI
import StudyTimerCore

struct PlanEditor: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var period: PlanPeriod
    @State private var targets: [PlanPeriod: Int]
    @State private var enabled: Set<PlanPeriod>
    let day: Date

    init(model: AppModel, initial: PlanPeriod = .day) {
        self.model = model
        day = model.studyDay
        _period = State(initialValue: initial)
        var amounts = [PlanPeriod: Int]()
        var active = Set<PlanPeriod>()
        for item in PlanPeriod.allCases {
            let value = model.preferences.goal(item, on: model.studyDay, calendar: model.studyCalendar)
            if value > 0 { active.insert(item) }
            amounts[item] = value > 0 ? value : (item == .day ? model.preferences.dailyGoalMinutes : item == .week ? 2100 : 9000)
        }
        _targets = State(initialValue: amounts)
        _enabled = State(initialValue: active)
    }

    private var amount: Int { targets[period] ?? 1 }
    private var isEnabled: Bool { enabled.contains(period) }
    private func unit(_ hours: Bool) -> Binding<Int> {
        Binding(get: { hours ? amount / 60 : amount % 60 }, set: { n in
            let value = hours ? min(period.limit / 60, max(0,n)) * 60 + amount % 60 : amount / 60 * 60 + min(59, max(0,n))
            targets[period] = max(1, min(period.limit, value))
        })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HoverSegments(title: tr("目标周期", "Goal period"), selection: $period,
                          items: PlanPeriod.allCases.map { ($0, $0.title) }, height: 28)
            Toggle(tr("启用\(period.title)目标", "Enable \(period.title.lowercased()) goal"), isOn: Binding(
                get: { isEnabled }, set: { on in if on { enabled.insert(period) } else { enabled.remove(period) } }
            )).toggleStyle(.switch)
            HStack(spacing: 12) {
                ForEach([true, false], id: \.self) { hours in
                    let label = hours ? tr("小时", "Hours") : tr("分钟", "Minutes")
                    let bounds = hours ? 0...(period.limit / 60) : (amount < 60 ? 1 : 0)...(amount == period.limit ? 0 : 59)
                    VStack(spacing: 6) {
                        Text(label).font(.callout).foregroundStyle(.secondary)
                        TimeNumber(label: period.title, unit: label, value: unit(hours), range: bounds)
                    }.frame(maxWidth: .infinity)
                }
            }.id(period).disabled(!isEnabled)
            HStack(spacing: 8) {
                ForEach([-30, -15, 15, 30], id: \.self) { delta in
                    Button {
                        targets[period] = max(1, min(period.limit, amount + delta))
                    } label: {
                        Text((delta > 0 ? "+" : "−") + String(abs(delta)) + tr(" 分", " min"))
                            .frame(maxWidth: .infinity, minHeight: 28)
                    }
                    .disabled(!isEnabled || !(1...period.limit).contains(amount + delta))
                }
            }.buttonStyle(HoverButtonStyle(tinted: true))
            let start = model.studyCalendar.periodStart(period, on: day)
            let stamp = start.formatted(.dateTime.locale(AppLanguage.locale).year().month().day())
            Text(tr("从 \(stamp) 起生效，保留之前的目标。", "Effective \(stamp). Earlier goals stay unchanged."))
                .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(tr("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("保存", "Save")) {
                    var next = model.preferences
                    for item in PlanPeriod.allCases {
                        let value = enabled.contains(item) ? targets[item] ?? 1 : 0
                        if value != next.goal(item, on: day, calendar: model.studyCalendar) {
                            next.setGoal(item, minutes: value, on: day, calendar: model.studyCalendar)
                        }
                    }
                    model.preferences = next
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(day != model.studyDay)
            }
        }.padding(18).frame(width: 366)
    }
}
