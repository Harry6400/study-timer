import SwiftUI
import StudyTimerCore

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = RecordPalette.cycle
}
extension EnvironmentValues {
    var recordPalette: RecordPalette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

extension RecordPalette {
    func color(_ index: Int, hour: Double, scheme: ColorScheme) -> Color {
        switch self {
        case .cycle: return StudyStyle.tone(index)
        case .sea:
            let coast = [0x25C4AC, 0x479EEC, 0x81CFEC, 0x8A91EB, 0x67D5BA]
            let hex = coast[index % coast.count]
            return Color(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
        case .daylight:
            let (r,g,b) = StudyDayPalette.rgb(at: hour)
            // Lift the darkest stops just enough for contrast against charcoal.
            let lift = scheme == .dark ? max(0, 0.58 - max(r,g,b)) : 0
            let scale = scheme == .light ? min(1, 0.8 / max(0.1, max(r,g,b))) : 1
            return Color(red: r * scale + lift * 0.52, green: g * scale + lift * 0.74, blue: b * scale + lift)
        }
    }
}

struct RecordTool: Identifiable {
    let first: StudyInterval
    let next: StudyInterval?
    var id: UUID { first.id }
}

extension RecordTool {
    var start: Date { first.start }
    var end: Date { next?.end ?? first.end }
    var gap: TimeInterval { next.map { max(0, $0.start.timeIntervalSince(first.end)) } ?? 0 }
    var duration: TimeInterval { end.timeIntervalSince(start) }
    var cuts: ClosedRange<Date> {
        let margin = min(1, first.duration / 2)
        return start.addingTimeInterval(margin)...first.end.addingTimeInterval(-margin)
    }
    func cut(at date: Date) -> Date {
        min(cuts.upperBound, max(cuts.lowerBound, date))
    }
    func cut(fraction: Double) -> Date {
        let seconds = first.duration * min(1, max(0, fraction))
        return cut(at: start.addingTimeInterval(seconds.rounded()))
    }
}

struct RecordToolSheet: View {
    @ObservedObject var model: AppModel
    let tool: RecordTool
    @State private var splitTime: Date
    @FocusState private var trackFocused: Bool
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    private var firstColor: Color { StudyStyle.accent(scheme) }
    private var secondColor: Color { scheme == .dark ? StudyStyle.tones[1] : .blue }
    private var gapColor: Color { scheme == .dark ? StudyStyle.tones[2] : Color(red: 0.68, green: 0.31, blue: 0) }
    private var splitTitle: String { tr("拆分位置", "Split at") }
    private var merging: Bool { tool.next != nil }
    private var sameDay: Bool { Calendar.current.isDate(tool.start, inSameDayAs: tool.end) }

    init(model: AppModel, tool: RecordTool) {
        self.model = model
        self.tool = tool
        _splitTime = State(initialValue: tool.cut(fraction: 0.5))
    }

    private func dateLabel(_ date: Date) -> String {
        date.formatted(.dateTime.locale(AppLanguage.locale).year().month().day())
    }
    private func clock(_ date: Date) -> String {
        let fields = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        let time = String(format: "%02d:%02d:%02d", fields.hour!, fields.minute!, fields.second!)
        if sameDay || Calendar.current.isDate(tool.start, inSameDayAs: date) { return time }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: tool.start),
                                                    to: Calendar.current.startOfDay(for: date)).day ?? 0
        return time + "+\(days)"
    }

    private func part(_ name: String, _ color: Color, _ from: Date, _ to: Date) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(name).foregroundStyle(.secondary)
            }.font(.callout)
            Text(TimeInput.spokenDuration(to.timeIntervalSince(from)))
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
            Text(clock(from) + " – " + clock(to)).font(.callout).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.72)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var breakdown: some View {
        HStack(spacing: 16) {
            part(tr("第一段", "First"), firstColor, tool.start, merging ? tool.first.end : splitTime)
            Divider()
            if let next = tool.next, tool.gap > 0 {
                part(tr("计入的空档", "Gap added"), gapColor, tool.first.end, next.start)
                Divider()
            }
            part(tr("第二段", "Second"), secondColor, tool.next?.start ?? splitTime, tool.end)
        }.fixedSize(horizontal: false, vertical: true)
    }

    private var mergeTrack: some View {
        GeometryReader { geo in
            let unit = geo.size.width / max(0.000001, tool.duration)
            HStack(spacing: 0) {
                firstColor.frame(width: tool.first.duration * unit)
                if tool.gap > 0 {
                    gapColor.opacity(0.28).overlay {
                        Canvas { context, size in
                            var hatch = Path()
                            for x in stride(from: 0.0, through: size.width + size.height, by: 8) {
                                hatch.move(to: CGPoint(x: x, y: 0))
                                hatch.addLine(to: CGPoint(x: x - size.height, y: size.height))
                            }
                            context.stroke(hatch, with: .color(gapColor.opacity(0.78)), lineWidth: 3)
                        }
                    }.clipped().frame(width: tool.gap * unit)
                }
                secondColor
            }.clipShape(RoundedRectangle(cornerRadius: 7))
        }.frame(height: 23).accessibilityHidden(true)
    }

    private func changeCut(_ direction: Int, fine: Bool = false) {
        splitTime = tool.cut(at: splitTime.addingTimeInterval(Double(direction) * (fine ? 1 : 60)))
    }
    private var splitTrack: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let x = width * splitTime.timeIntervalSince(tool.start) / tool.first.duration
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    firstColor.frame(width: x)
                    secondColor
                }.frame(height: 21).clipShape(RoundedRectangle(cornerRadius: 7))
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(StudyStyle.ocean)
                    .frame(width: 29, height: 37)
                    .background(.white, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(trackFocused ? StudyStyle.ocean : .black.opacity(0.18), lineWidth: trackFocused ? 2 : 1))
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .offset(x: x - 14.5)
            }
            .frame(width: width, height: 46).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                splitTime = tool.cut(fraction: value.location.x / width)
            })
            .focusable().focusEffectDisabled().focused($trackFocused)
            .onKeyPress(keys: [.leftArrow, .rightArrow]) { key in
                changeCut(key.key == .rightArrow ? 1 : -1, fine: key.modifiers.contains(.option))
                return .handled
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(splitTitle).accessibilityValue(clock(splitTime))
            .accessibilityAdjustableAction { changeCut($0 == .increment ? 1 : -1) }
        }.frame(height: 46)
    }

    private var splitControls: some View {
        HStack(spacing: 10) {
            Text(splitTitle).foregroundStyle(.secondary)
            TimeNudge(direction: -1, label: splitTitle) {
                changeCut(-1, fine: NSEvent.modifierFlags.contains(.option))
            }.disabled(splitTime <= tool.cuts.lowerBound)
            IntervalDateField(title: splitTitle, date: Binding(get: { splitTime }, set: { splitTime = tool.cut(at: $0) }),
                              timeOnly: sameDay, limits: tool.cuts)
                .fixedSize()
            TimeNudge(direction: 1, label: splitTitle) {
                changeCut(1, fine: NSEvent.modifierFlags.contains(.option))
            }.disabled(splitTime >= tool.cuts.upperBound)
            Spacer()
            Button(tr("平分", "Halve")) { splitTime = tool.cut(fraction: 0.5) }
                .buttonStyle(HoverButtonStyle(inset: 13, height: 30, tinted: true))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(merging ? tr("合并相邻记录", "Merge sessions") : tr("拆分记录", "Split session"))
                    .font(.title2.bold())
                Spacer()
                Text(sameDay ? dateLabel(tool.start) : dateLabel(tool.start) + " – " + dateLabel(tool.end))
                    .foregroundStyle(.secondary).font(.callout)
            }
            if merging {
                HStack(spacing: 12) {
                    Text(tr("原时长", "Before")).foregroundStyle(.secondary)
                    Text(TimeInput.spokenDuration(tool.duration - tool.gap))
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    Text(tr("合并后", "After")).foregroundStyle(.secondary)
                    Text(TimeInput.spokenDuration(tool.duration)).font(.title3.bold())
                }
                mergeTrack
            } else {
                splitControls
                splitTrack
            }
            breakdown
            Divider()
            HStack(spacing: 10) {
                Group {
                    if let error { Text(error).foregroundStyle(.red) }
                    else if merging && tool.gap > 0 {
                        Label(tr("合并将增加 \(TimeInput.spokenDuration(tool.gap)) 学习时间",
                                 "Adds \(TimeInput.spokenDuration(tool.gap)) of study time"), systemImage: "exclamationmark.triangle")
                            .foregroundStyle(gapColor)
                    } else if !merging && model.preferences.cleanShortSessions &&
                                min(splitTime.timeIntervalSince(tool.start), tool.end.timeIntervalSince(splitTime)) < 60 {
                        Text(tr("不足 1 分钟的记录将在清理时删除。", "Cleanup removes sessions under 1 minute.")).foregroundStyle(gapColor)
                    } else {
                        Text(merging ? tr("两段连续，累计时长不变", "No gap. Total stays the same.") :
                            tr("点击或拖动分界线，按住 ⌥ 可逐秒加减", "Drag to split. Hold ⌥ with +/− for seconds.")).foregroundStyle(.secondary)
                    }
                }.font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(tr("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(merging ? tr("合并", "Merge") : tr("拆分", "Split")) {
                    Task {
                        do {
                            if let next = tool.next { try await model.merge(tool.first, with: next) }
                            else { try await model.split(tool.first, at: splitTime) }
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                }.keyboardShortcut(.defaultAction)
            }.controlSize(.large)
        }.monospacedDigit().padding(24).frame(width: 570)
            .disabled(model.isMutating)
            .interactiveDismissDisabled(model.isMutating)
    }
}
