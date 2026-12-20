import SwiftUI
import StudyTimerCore

private struct RecordRowFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]

    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

struct StudyRecordList: View {
    let entries: [StudyInterval]
    let date: Date
    let calendar: StudyCalendar
    let activeID: UUID?
    let readout: LiveReadout
    let editsDisabled: Bool
    @Binding var selectedID: UUID?
    @Binding var hoveredID: UUID?
    let ringID: UUID?
    let edit: (StudyInterval) -> Void
    let delete: (StudyInterval) -> Void
    var compact = false
    var descending: Bool
    let latestRequest: Int
    let today: Date
    let model: AppModel
    @State private var tool: RecordTool?
    @Environment(\.recordPalette) private var palette
    @Environment(\.colorScheme) private var scheme
    private var ordered: [(offset: Int, element: StudyInterval)] {
        let rows = Array(entries.enumerated())
        return descending ? rows.reversed() : rows
    }

    private func scroll(_ reader: ScrollViewProxy, latest: Bool) {
        if let id = latest ? entries.last?.id : ordered.first?.element.id {
            reader.scrollTo(id, anchor: latest && !descending ? .bottom : .top)
        }
    }
    @State private var liveScale: TimeInterval = 0
    @State private var pointer: CGPoint?
    @State private var rowFrames: [UUID: CGRect] = [:]
    @Namespace private var viewport
    @FocusState private var focusedEdit: UUID?
    @FocusState private var focusedDelete: UUID?

    var body: some View {
        if entries.isEmpty {
            Text(tr("这一天还没有学习记录", "No sessions on this day")).foregroundStyle(.secondary)
                .padding(.top, 14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            let longest = entries.lazy.filter { $0.id != activeID }.map(\.duration).max() ?? 0
            let scale = max(5400, longest, activeID == nil ? 0 : liveScale)
            let clock = StudyClock(day: date, calendar: calendar)
            let parts = StudyDayParts(clock: clock)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(ordered, id: \.element.id) { index, entry in
                            if entry.id == activeID {
                                ReadoutContent(readout: readout) { _, live in
                                    let current = live.flatMap { calendar.intervals(on: date, from: [$0]).first } ?? entry
                                    row(current, scale: scale, index: index, isLive: true, clock: clock, parts: parts)
                                        .onChange(of: Self.scaleBucket(current.duration), initial: true) { _, value in
                                            liveScale = value
                                        }
                                }
                            } else {
                                row(entry, scale: scale, index: index, isLive: false, clock: clock, parts: parts)
                            }
                        }
                    }.padding(.vertical, 2)
                }
                .coordinateSpace(name: viewport)
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location): pointer = location
                    case .ended: pointer = nil
                    }
                    updateHover()
                }
                .onPreferenceChange(RecordRowFrames.self) { frames in
                    rowFrames = frames
                    updateHover()
                }
                .onChange(of: date, initial: true) { _, day in
                    clearHover()
                    scroll(reader, latest: day == today)
                }
                .onChange(of: descending) { _, _ in scroll(reader, latest: false) }
                .onChange(of: latestRequest) { _, _ in scroll(reader, latest: true) }
                .onChange(of: tool != nil) { _, presented in
                    model.modalDepth = max(0, model.modalDepth + (presented ? 1 : -1))
                }
                .sheet(item: $tool) { value in RecordToolSheet(model: model, tool: value) }
                .onChange(of: selectedID) { _, id in
                    if let id { reader.scrollTo(id) }
                }
                .onChange(of: ringID) { _, id in
                    if let id { reader.scrollTo(id) }
                }
                .onDisappear { clearHover() }
            }
        }
    }

    private func updateHover() {
        let id = pointer.flatMap { location in rowFrames.first { $0.value.contains(location) }?.key }
        if hoveredID != id { hoveredID = id }
    }

    private func clearHover() {
        pointer = nil
        updateHover()
    }

    private static func scaleBucket(_ duration: TimeInterval) -> TimeInterval {
        ceil(duration / 1800) * 1800
    }

    private func row(_ entry: StudyInterval, scale: TimeInterval, index: Int, isLive: Bool,
                     clock: StudyClock, parts: StudyDayParts) -> some View {
        let selected = selectedID == entry.id
        let highlighted = hoveredID == entry.id || ringID == entry.id
        let prominent = highlighted || selected || focusedEdit == entry.id || focusedDelete == entry.id
        let seconds = entry.duration
        let short = !isLive && seconds < 60
        let range = "\(clockText(entry.start, seconds: short)) – \(isLive ? tr("计时中", "Running") : clockText(entry.end, seconds: short))"
        let duration = short ? (seconds < 1 ? tr("不足 1 秒", "<1s") : tr("\(Int(seconds)) 秒", "\(Int(seconds))s"))
            : isLive && seconds < 60 ? TimeInput.format(seconds) : TimeInput.formatMinutes(seconds)
        let dayParts = parts.names(overlapping: entry).joined(separator: " · ")
        let hour = 4 + clock.offset(for: entry.start) / 3600
        let endHour = 4 + clock.offset(for: entry.end) / 3600
        let tint = palette.color(index, hour: hour, scheme: scheme)
        let colors = (0...6).map { palette.color(index, hour: hour + (endHour - hour) * Double($0) / 6, scheme: scheme) }
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Button {
                    selectedID = selected ? nil : entry.id
                } label: {
                    HStack(spacing: 8) {
                        Circle().fill(tint).frame(width: 8, height: 8)
                        Text(range).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                            .frame(width: short ? 139 : 114, alignment: .leading)
                            .layoutPriority(1)
                        GeometryReader { geometry in
                            let width = geometry.size.width
                            ZStack(alignment: .leading) {
                                Capsule().fill(.primary.opacity(0.09))
                                if entry.duration > 0 {
                                    Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                                        .frame(width: min(width, max(3, width * entry.duration / scale)))
                                }
                            }
                        }.frame(minWidth: 18, maxWidth: .infinity, minHeight: 5, maxHeight: 5)
                            .accessibilityHidden(true)
                        Text(duration).monospacedDigit().lineLimit(1)
                            .minimumScaleFactor(0.75).frame(width: 88, alignment: .trailing)
                        Text(dayParts).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8)
                            .frame(width: 76).help(dayParts)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                        .frame(minHeight: compact ? 29 : 31)
                        .contentShape(Rectangle())
                }.buttonStyle(HoverButtonStyle())
                    .accessibilityLabel([range, duration, dayParts].joined(separator: tr("，", ", ")))
                    .accessibilityValue(selected ? tr("已展开", "Expanded") : tr("已折叠", "Collapsed"))
                if !isLive {
                    Button { edit(entry) } label: { Image(systemName: "pencil").frame(width: 23, height: 25) }
                        .focused($focusedEdit, equals: entry.id).opacity(prominent ? 1 : 0.9)
                        .help(tr("修改记录", "Edit session")).accessibilityLabel(tr("修改记录", "Edit session")).disabled(editsDisabled)
                    Button { delete(entry) } label: { Image(systemName: "trash").frame(width: 23, height: 25) }
                        .focused($focusedDelete, equals: entry.id).opacity(prominent ? 1 : 0)
                        .allowsHitTesting(prominent)
                        .help(tr("删除记录", "Delete session")).accessibilityLabel(tr("删除记录", "Delete session")).disabled(editsDisabled)
                }
            }.buttonStyle(HoverButtonStyle())
            if selected {
                if !isLive {
                    HStack(spacing: 12) { tools(entry, index) }
                        .padding(.leading, 16).buttonStyle(HoverButtonStyle.action)
                }
                Text("\(clockText(entry.start, seconds: true)) – \(clockText(entry.end, seconds: true)) · \(exactDuration(entry.duration))")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit().textSelection(.enabled)
                    .padding(.leading, 16).padding(.bottom, 6)
            }
        }.contextMenu { if !isLive { tools(entry, index) } }
            .font(.system(size: 13)).padding(.horizontal, 8)
            .background(highlighted ? tint.opacity(0.20) : selected ? Color.accentColor.opacity(0.13) : .clear,
                        in: RoundedRectangle(cornerRadius: 7))
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(key: RecordRowFrames.self,
                                           value: entry.duration > 0 ? [entry.id: geometry.frame(in: .named(viewport))] : [:])
                }.allowsHitTesting(false)
            }

    }

    @ViewBuilder private func tools(_ entry: StudyInterval, _ index: Int) -> some View {
        if let original = model.index.record(id: entry.id) {
            Button(tr("拆分…", "Split…")) { tool = RecordTool(first: original, next: nil) }
                .disabled(editsDisabled || original.duration < 2)
            if index + 1 < entries.count, let next = model.index.record(id: entries[index + 1].id), next.id != activeID {
                Button(tr("与下一段合并…", "Merge with next…")) {
                    tool = RecordTool(first: original, next: next)
                }.disabled(editsDisabled)
            }
        }
    }

    private func clockText(_ time: Date, seconds: Bool = false) -> String {
        let parts = calendar.calendar.dateComponents([.hour, .minute, .second], from: time)
        let prefix = calendar.calendar.isDate(time, inSameDayAs: date) ? "" : tr("次日 ", "+1d ")
        let hour = parts.hour ?? 0, minute = parts.minute ?? 0
        return prefix + (seconds ? String(format: "%02d:%02d:%02d", hour, minute, parts.second ?? 0)
                                 : String(format: "%02d:%02d", hour, minute))
    }

    private func exactDuration(_ duration: TimeInterval) -> String {
        duration > 0 && duration < 1 ? tr("不足 1 秒", "<1s") : TimeInput.format(duration)
    }
}
