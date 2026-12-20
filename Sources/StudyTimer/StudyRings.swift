import AppKit
import SwiftUI
import StudyTimerCore

struct DayStudyRings: View {
    let date: Date
    let intervals: [StudyInterval]
    let calendar: StudyCalendar
    let today: Date
    let clockReadout: LiveReadout
    var compact = false
    var diameter: CGFloat = 190
    var activeID: UUID?
    var liveReadout: LiveReadout?
    var highlightedID: UUID?
    var selection: Binding<StudyInterval>?
    var locksDuration = false
    var currentDate: () -> Date = { Date() }
    var onSelect: ((StudyInterval) -> Void)?
    var onVacantTime: ((Date) -> Void)?
    var onDragEnded: ((Date) -> Void)?
    var onRecordHover: ((UUID?) -> Void)?
    var previewAt: ((Date) -> StudyInterval?)?

    var body: some View {
        GeometryReader { geometry in
            let gap: CGFloat = selection != nil ? 28 : compact ? 20 : 58
            let size = min(diameter, (geometry.size.width - gap) / 2)
            let clock = StudyClock(day: date, calendar: calendar)
            HStack(spacing: gap) {
                ForEach(0..<2) { ring in
                    StudyRing(clock: clock, ring: ring, intervals: intervals,
                              compact: compact, activeID: activeID, liveReadout: liveReadout,
                              clockReadout: clock.day == today ? clockReadout : nil, selection: selection,
                              highlightedID: highlightedID, locksDuration: locksDuration, currentDate: currentDate,
                              onSelect: onSelect, onVacantTime: onVacantTime, onDragEnded: onDragEnded,
                              onRecordHover: onRecordHover, previewAt: previewAt)
                        .frame(width: size, height: size)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.frame(height: diameter)
    }
}

private struct ClockArc: Shape {
    let range: ClosedRange<Double>
    let inset: CGFloat
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: max(1, rect.width / 2 - inset),
                    startAngle: .radians(StudyClock.angle(for: range.lowerBound)),
                    endAngle: .radians(StudyClock.angle(for: range.upperBound)), clockwise: false)
        return path
    }
}

private struct StudyArcStroke: View {
    let range: ClosedRange<Double>
    let radius: CGFloat
    let inset: CGFloat
    let lineWidth: CGFloat
    let paint: AnyShapeStyle
    var extendCaps = false
    var selected = false

    var body: some View {
        let outerWidth = lineWidth + (selected ? 2 : 1.5)
        let secondsPerPoint = StudyClock.halfDay / (2 * Double.pi * radius)
        let padding = extendCaps ? 0 : outerWidth / 2 * secondsPerPoint
        let rounded = range.upperBound - range.lowerBound > 2 * padding
        let path = ClockArc(range: rounded ? (range.lowerBound + padding)...(range.upperBound - padding) : range,
                            inset: inset)
        let cap: CGLineCap = rounded ? .round : .butt
        return ZStack {
            if selected { path.stroke(Color.primary.opacity(0.7), style: StrokeStyle(lineWidth: outerWidth, lineCap: cap)) }
            path.stroke(paint, style: StrokeStyle(lineWidth: lineWidth, lineCap: cap))
            if range.upperBound - range.lowerBound < 3 * secondsPerPoint {
                let a = StudyClock.angle(for: (range.lowerBound + range.upperBound) / 2)
                Circle().fill(paint)
                    .overlay(Circle().stroke(Color.primary.opacity(0.65), lineWidth: 1))
                    .frame(width: selected ? 7 : 5, height: selected ? 7 : 5)
                    .offset(x: radius * cos(a), y: radius * sin(a))
            }
        }
    }
}

private struct LiveRingArc: View {
    @ObservedObject var readout: LiveReadout
    let clock: StudyClock
    let ring: Int
    let inset: CGFloat
    let lineWidth: CGFloat
    let radius: CGFloat
    let gradient: AnyShapeStyle
    let highlightedID: UUID?
    var body: some View {
        if let live = readout.interval, let range = clock.clippedOffsets(live, ring: ring) {
            StudyArcStroke(range: range, radius: radius, inset: inset, lineWidth: lineWidth,
                           paint: gradient, selected: highlightedID == live.id)
                .opacity(highlightedID != nil && highlightedID != live.id ? 0.5 : 1)
                .allowsHitTesting(false).accessibilityLabel(tr("计时中的学习记录", "Current session"))
        }
    }
}

private struct RingDragState {
    var original: StudyInterval
    var fine: Bool
    let target: StudyClock.DragTarget
    var tracker: ClockDrag
}

private struct StudyRing: View {
    let clock: StudyClock
    let ring: Int
    let intervals: [StudyInterval]
    let compact: Bool
    let activeID: UUID?
    let liveReadout: LiveReadout?
    let clockReadout: LiveReadout?
    let selection: Binding<StudyInterval>?
    let highlightedID: UUID?
    let locksDuration: Bool
    let currentDate: () -> Date
    let onSelect: ((StudyInterval) -> Void)?
    let onVacantTime: ((Date) -> Void)?
    let onDragEnded: ((Date) -> Void)?
    let onRecordHover: ((UUID?) -> Void)?
    let previewAt: ((Date) -> StudyInterval?)?
    @Environment(\.colorScheme) private var colorScheme
    @State private var dragState: RingDragState?
    @State private var vacancy: StudyInterval?
    @State private var hoveredArc: UUID?

    private var lower: Double { Double(ring) * StudyClock.halfDay }
    private var upper: Double { lower + StudyClock.halfDay }
    private var inset: CGFloat { selection != nil ? 32 : compact ? 12 : 19 }
    private var lineWidth: CGFloat { compact ? 9 : 15 }
    private var space: String { "study-clock-\(ring)" }
    private var markers: [Int] { StudyDayPart.markerMinutes(onRing: ring) }
    @Environment(\.recordPalette) private var palette
    @Environment(\.colorScheme) private var ringScheme
    private func paint(_ index: Int) -> AnyShapeStyle {
        if palette == .daylight { return AnyShapeStyle(gradient) }
        return AnyShapeStyle(palette.color(index, hour: 12, scheme: ringScheme))
    }
    private var gradient: AngularGradient {
        // Each half keeps its own endpoint colors at the four-o'clock seam.
        let first = 4 + lower / 3600, last = first + 12
        let hours = [first] + StudyDayPalette.stops.map(\.hour).filter { $0 > first && $0 < last } + [last]
        let stops = hours.map { hour -> Gradient.Stop in
            return .init(color: RecordPalette.daylight.color(0, hour: hour, scheme: ringScheme), location: (hour - first) / 12)
        }
        return AngularGradient(gradient: Gradient(stops: stops), center: .center,
                               startAngle: .degrees(30), endAngle: .degrees(390))
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size.width
            let radius = max(1, size / 2 - inset)
            ZStack {
                Circle().stroke(.primary.opacity(0.1), lineWidth: lineWidth)
                    .padding(inset)
                if let onVacantTime {
                    Circle().stroke(.clear, lineWidth: lineWidth).padding(inset)
                        .contentShape(Circle().inset(by: inset).stroke(style: StrokeStyle(lineWidth: lineWidth + 14)))
                        .onTapGesture { point in
                            let angle = atan2(point.y - size / 2, point.x - size / 2)
                            if let record = hit(at: angle, radius: radius) {
                                if record.id != activeID { onSelect?(record) }
                            } else if let date = clock.date(atAngle: angle, ring: ring) { onVacantTime(date) }
                        }
                        .accessibilityHidden(true)
                    if let vacancy, let range = clock.clippedOffsets(vacancy, ring: ring) {
                        ClockArc(range: range, inset: inset)
                            .stroke(Color.accentColor.opacity(0.5), lineWidth: lineWidth)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                ForEach(Array(intervals.enumerated()), id: \.element.id) { index, entry in
                    if entry.id != selection?.wrappedValue.id, let range = clock.clippedOffsets(entry, ring: ring) {
                        if let draft = selection?.wrappedValue, entry.start < draft.end && entry.end > draft.start {
                            ClockArc(range: range, inset: inset)
                                .stroke(.red, style: StrokeStyle(lineWidth: lineWidth + 8, dash: [3, 2]))
                                .allowsHitTesting(false).accessibilityLabel(tr("时间冲突", "Time conflict"))
                        } else {
                            recordArc(entry, index: index, range: range, radius: radius)
                                .opacity(selection != nil ? 0.22 : highlightedID != nil && highlightedID != entry.id ? 0.5 : 1)
                        }
                    }
                }
                if let liveReadout {
                    LiveRingArc(readout: liveReadout, clock: clock, ring: ring, inset: inset,
                                lineWidth: lineWidth, radius: radius, gradient: paint(intervals.count), highlightedID: highlightedID)
                }
                if let selection, let range = clock.clippedOffsets(selection.wrappedValue, ring: ring)
                    ?? dragState.flatMap({ clock.clippedOffsets($0.original, ring: ring) }) {
                    arcLayers(range, radius: radius, selected: true)
                        .opacity(clock.clippedOffsets(selection.wrappedValue, ring: ring) == nil ? 0.3 : 1)
                        .contentShape(ClockArc(range: range, inset: inset).stroke(style: StrokeStyle(lineWidth: 28, lineCap: .round)))
                        .gesture(dragGesture(target: .move, size: size))
                        .focusable(locksDuration)
                        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) {
                            locksDuration ? adjustByKey($0, target: .move) : .ignored
                        }
                        .help(tr("学习记录", "Study session"))
                }
                if selection != nil {
                    clockMarks(size: size, radius: radius)
                } else {
                    ForEach(0..<12, id: \.self) { mark in
                        Capsule().fill(.primary.opacity(mark % 3 == 0 ? 0.6 : 0.28))
                            .frame(width: 1.5, height: mark % 3 == 0 ? 7 : 3)
                            .offset(y: -(radius + (compact ? 10 : 16)))
                            .rotationEffect(.degrees(Double(mark) * 30)).allowsHitTesting(false)
                    }
                }
                if let clockReadout {
                    ReadoutContent(readout: clockReadout) { now, _ in
                        clockFace(now: now, size: size, radius: radius)
                    }
                } else {
                    clockFace(now: nil, size: size, radius: radius)
                }
                if let selection, !locksDuration {
                    endpoint(.start, date: selection.wrappedValue.start, size: size, radius: radius + 15)
                    endpoint(.end, date: selection.wrappedValue.end, size: size, radius: radius - 15)
                }
            }.coordinateSpace(name: space)
             .onContinuousHover { phase in
                 guard onRecordHover != nil else { return }
                 if case let .active(point) = phase {
                     let dx = point.x - size / 2, dy = point.y - size / 2
                     if abs(hypot(dx, dy) - radius) <= lineWidth / 2 + 7 {
                         let angle = atan2(dy, dx)
                         let id = hit(at: angle, radius: radius)?.id
                         if hoveredArc != id { hoveredArc = id; onRecordHover?(id) }
                         if id == nil, let date = clock.date(atAngle: angle, ring: ring) {
                             if vacancy?.start != date { vacancy = previewAt?(date) }
                         } else if vacancy != nil { vacancy = nil }
                         return
                     }
                 }
                 clearHover()
             }
             .onChange(of: clock.day) { _, _ in clearHover() }
             .onChange(of: intervals) { _, _ in clearHover() }
             .onDisappear { clearHover() }
        }
    }

    private func clearHover() {
        if vacancy != nil { vacancy = nil }
        if hoveredArc != nil { hoveredArc = nil; onRecordHover?(nil) }
    }

    private func hit(at angle: Double, radius: CGFloat) -> StudyInterval? {
        let offset = clock.offset(atAngle: angle, ring: ring)
        let tolerance = 3 * StudyClock.halfDay / (2 * .pi * radius)
        var nearest: StudyInterval?
        var distance = tolerance
        var values = intervals
        if let current = liveReadout?.interval { values.append(current) }
        for item in values {
            guard let range = clock.clippedOffsets(item, ring: ring) else { continue }
            if offset >= range.lowerBound && offset < range.upperBound { return item }
            let delta = abs(offset - (range.lowerBound + range.upperBound) / 2)
            if range.upperBound - range.lowerBound <= tolerance && delta < distance {
                nearest = item
                distance = delta
            }
        }
        return nearest
    }

    private func arcLayers(_ range: ClosedRange<Double>, radius: CGFloat, selected: Bool = false) -> some View {
        StudyArcStroke(range: range, radius: radius, inset: inset, lineWidth: lineWidth, paint: AnyShapeStyle(gradient), selected: selected)
    }

    // Use the full sweep for isolated sessions. Keep end caps inside dense
    // sessions and the editor so adjacent sessions remain distinguishable.
    private func canExtend(_ index: Int, radius: CGFloat) -> Bool {
        guard selection == nil else { return false }
        let entry = intervals[index]
        let clearance = (lineWidth + 2) * StudyClock.halfDay / (2 * Double.pi * radius)
        if palette == .daylight, let span = clock.clippedOffsets(entry, ring: ring),
           span.lowerBound - lower < clearance / 2 || upper - span.upperBound < clearance / 2 { return false }
        if index > 0 && entry.start.timeIntervalSince(intervals[index - 1].end) < clearance { return false }
        let next = index + 1 < intervals.count ? intervals[index + 1].start : liveReadout?.interval?.start
        return next.map { $0.timeIntervalSince(entry.end) >= clearance } ?? true
    }

    private func recordArc(_ entry: StudyInterval, index: Int, range: ClosedRange<Double>, radius: CGFloat) -> some View {
        StudyArcStroke(range: range, radius: radius, inset: inset, lineWidth: lineWidth,
                       paint: paint(index), extendCaps: canExtend(index, radius: radius),
                       selected: highlightedID == entry.id)
            .contentShape(ClockArc(range: range, inset: inset).stroke(style: StrokeStyle(lineWidth: lineWidth + 10)))
            .onTapGesture { if entry.id != activeID { onSelect?(entry) } }
            .help("\(entry.start.formatted(.dateTime.locale(AppLanguage.locale).hour().minute().second()))–\(entry.end.formatted(.dateTime.locale(AppLanguage.locale).hour().minute().second()))\(entry.id == activeID ? tr(" · 计时中", " · Running") : "")")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("学习记录", "Study session"))
            .accessibilityValue(tr("\(entry.start.formatted(Date.FormatStyle(date: .numeric, time: .standard, locale: AppLanguage.locale))) 至 \(entry.end.formatted(Date.FormatStyle(date: .numeric, time: .standard, locale: AppLanguage.locale)))", "\(entry.start.formatted(Date.FormatStyle(date: .numeric, time: .standard, locale: AppLanguage.locale))) to \(entry.end.formatted(Date.FormatStyle(date: .numeric, time: .standard, locale: AppLanguage.locale)))"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if entry.id != activeID { onSelect?(entry) } }
    }

    @ViewBuilder private func clockFace(now: Date?, size: CGFloat, radius: CGFloat) -> some View {
        if let now, let offset = clock.currentOffset(at: now, ring: ring) {
            let components = clock.calendar.calendar.dateComponents([.hour, .minute], from: now)
            let time = String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
            if selection != nil { currentTimeMarker(offset: offset, size: size, radius: radius) }
            centerLabel(currentTime: selection != nil ? time : nil)
        } else {
            centerLabel(currentTime: nil)
        }
    }

    private func currentTimeMarker(offset: Double, size: CGFloat, radius: CGFloat) -> some View {
        let halfBand = lineWidth / 2
        let inner = point(offset: offset, radius: radius - halfBand - (compact ? 3 : 5), size: size)
        let outer = point(offset: offset, radius: radius + halfBand + (compact ? 3 : 8), size: size)
        let marker = Path { path in
            path.move(to: inner)
            path.addLine(to: outer)
        }
        let sizeOfTip: CGFloat = compact ? 2 : 3.5
        let tangent = StudyClock.angle(for: offset) + .pi / 2
        let vector = CGPoint(x: cos(tangent) * sizeOfTip, y: sin(tangent) * sizeOfTip)
        let tip = Path { path in
            path.move(to: CGPoint(x: outer.x - vector.x, y: outer.y - vector.y))
            path.addLine(to: CGPoint(x: outer.x + vector.x, y: outer.y + vector.y))
            path.addLine(to: point(offset: offset, radius: radius + halfBand + (compact ? 6 : 12), size: size))
            path.closeSubpath()
        }
        let width: CGFloat = compact ? 2 : 2.5
        let dark = colorScheme == .dark
        let highlight = dark ? Color(red: 0.67, green: 0.89, blue: 1) : Color(red: 0.09, green: 0.39, blue: 0.68)
        let outline = dark ? Color.black.opacity(0.88) : Color.white.opacity(0.96)
        return ZStack {
            marker.stroke(outline, style: StrokeStyle(lineWidth: width + 2, lineCap: .round))
            marker.stroke(highlight, style: StrokeStyle(lineWidth: width, lineCap: .round))
            tip.fill(highlight)
            tip.stroke(outline, lineWidth: 0.75)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var halfDayTotal: TimeInterval {
        let calendar = clock.calendar.calendar
        let split = calendar.date(bySettingHour: 16, minute: 0, second: 0, of: clock.day)!
        let start = ring == 0 ? clock.day : split
        let end = ring == 0 ? split : clock.calendar.nextDay(clock.day)
        func duration(_ entry: StudyInterval) -> TimeInterval {
            max(0, min(entry.end, end).timeIntervalSince(max(entry.start, start)))
        }
        return intervals.reduce(0) { $0 + duration($1) } + (liveReadout?.interval.map(duration) ?? 0)
    }

    private func centerLabel(currentTime: String?) -> some View {
        VStack(spacing: compact ? 2 : 4) {
            if let vacancy {
                Text(tr("可补记", "Available")).foregroundStyle(Color.accentColor)
                Text("\(vacancy.start.formatted(.dateTime.locale(AppLanguage.locale).hour().minute()))–\(vacancy.end.formatted(.dateTime.locale(AppLanguage.locale).hour().minute()))")
            } else {
                Text(ring == 0 ? "04:00 – 16:00" : "16:00 – 04:00⁺¹").fontWeight(.medium)
                    .lineLimit(1).minimumScaleFactor(0.75)
                if selection == nil {
                    Text(StudyStyle.duration(halfDayTotal))
                        .font(.system(size: compact ? 15 : 23, weight: .semibold, design: .rounded)).foregroundStyle(.primary)
                        .minimumScaleFactor(0.6).lineLimit(1)
                        .accessibilityLabel(tr("累计学习 \(TimeInput.spokenDuration(halfDayTotal))", "Total \(TimeInput.spokenDuration(halfDayTotal))"))
                }
            }
            if let currentTime, vacancy == nil {
                Text(compact ? currentTime : tr("当前 \(currentTime)", "Now \(currentTime)"))
                    .font(.system(size: compact ? 9 : 11, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tr("当前时间", "Current time"))
                    .accessibilityValue(currentTime)
            }
        }.padding(.horizontal, selection != nil ? 30 : compact ? 20 : 36).font(.system(size: compact ? 10 : 12)).monospacedDigit().foregroundStyle(.secondary)
            .accessibilityElement(children: .contain)
            .allowsHitTesting(false)
    }

    private func point(offset: Double, radius: CGFloat, size: CGFloat) -> CGPoint {
        let angle = StudyClock.angle(for: offset)
        return CGPoint(x: size / 2 + cos(angle) * radius, y: size / 2 + sin(angle) * radius)
    }

    private func clockMarks(size: CGFloat, radius: CGFloat) -> some View {
        ZStack {
            ForEach([12, 3, 6, 9], id: \.self) { hour in
                let angle = Double(hour) / 12 * 2 * Double.pi - .pi / 2
                Text("\(hour)")
                    .font(.system(size: compact ? 8 : 10)).foregroundStyle(.tertiary)
                    .position(x: size / 2 + cos(angle) * (radius + (compact ? 15 : 26)),
                              y: size / 2 + sin(angle) * (radius + (compact ? 15 : 26)))
            }
            ForEach(markers, id: \.self) { minute in
                let offset = markerOffset(minute)
                let a = point(offset: offset, radius: radius + lineWidth / 2 + 3, size: size)
                let b = point(offset: offset, radius: radius + lineWidth / 2 + (compact ? 8 : 11), size: size)
                Path { p in p.move(to: a); p.addLine(to: b) }
                    .stroke(Color.primary.opacity(0.65), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
        }.allowsHitTesting(false)
        .overlay {
            // Separate hit areas let a marker reveal its time without covering the arcs.
            ForEach(markers, id: \.self) { minute in
                let p = point(offset: markerOffset(minute), radius: radius + lineWidth / 2 + 8, size: size)
                Color.clear.frame(width: 14, height: 14).contentShape(Circle())
                    .position(p).help(String(format: "%02d:%02d", minute / 60, minute % 60))
            }
        }
    }

    private func markerOffset(_ minute: Int) -> Double {
        Double(minute - StudyDayPart.earlyMorning.rawValue) * 60
    }

    @ViewBuilder private func endpoint(_ target: StudyClock.DragTarget, date: Date, size: CGFloat, radius: CGFloat) -> some View {
        let offset = clock.offset(for: date)
        let isStart = target == .start
        let visible = isStart ? offset >= lower && offset < upper : offset > lower && offset <= upper
        if visible || dragState?.target == target {
            let p = point(offset: offset, radius: radius, size: size)
            let track = point(offset: offset, radius: size / 2 - inset, size: size)
            Path { path in path.move(to: track); path.addLine(to: p) }
                .stroke(Color.primary.opacity(0.6), lineWidth: 1)
                .allowsHitTesting(false)
            Image(systemName: isStart ? "play.fill" : "stop.fill")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(isStart ? Color.primary : .white)
                .frame(width: 25, height: 25)
                .background(isStart ? Color(nsColor: .windowBackgroundColor) : Color(red: 0.07, green: 0.44, blue: 0.39), in: Circle())
                .overlay(Circle().strokeBorder(isStart ? Color.primary : Color.white.opacity(0.5), lineWidth: 1.25))
                .frame(width: 36, height: 36)
                .contentShape(Circle())
                .gesture(dragGesture(target: target, size: size))
                .focusable()
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { adjustByKey($0, target: target) }
                .help(isStart ? tr("开始时间", "Start time") : tr("结束时间", "End time"))
                .accessibilityLabel(isStart ? tr("开始时间", "Start time") : tr("结束时间", "End time"))
                .accessibilityValue(date.formatted(Date.FormatStyle(date: .numeric, time: .standard, locale: AppLanguage.locale)))
                .accessibilityAdjustableAction { direction in
                    guard let selection else { return }
                    let delta: Double = direction == .increment ? 60 : -60
                    selection.wrappedValue = StudyClock.adjusted(selection.wrappedValue, target: target, seconds: delta, fine: false, latest: currentDate())
                }
                .opacity(visible ? 1 : 0.45)
                .position(p)
        }
    }

    private func adjustByKey(_ key: KeyPress, target: StudyClock.DragTarget) -> KeyPress.Result {
        guard let selection else { return .ignored }
        let fine = key.modifiers.contains(.option)
        let forward = key.key == .rightArrow || key.key == .upArrow
        selection.wrappedValue = StudyClock.adjusted(selection.wrappedValue, target: target,
                                                     seconds: (forward ? 1 : -1) * (fine ? 1 : 60), fine: fine, latest: currentDate())
        let date = target == .end ? selection.wrappedValue.end.addingTimeInterval(-0.001) : selection.wrappedValue.start
        onDragEnded?(date)
        return .handled
    }

    private func dragGesture(target: StudyClock.DragTarget, size: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(space))
            .onChanged { value in
                guard let selection else { return }
                func angle(_ p: CGPoint) -> Double { atan2(p.y - size / 2, p.x - size / 2) }
                let fine = NSEvent.modifierFlags.contains(.option)
                var state = dragState ?? RingDragState(original: selection.wrappedValue, fine: fine, target: target,
                                                       tracker: ClockDrag(angle: angle(value.startLocation)))
                if state.fine != fine {
                    state.original = selection.wrappedValue
                    state.tracker = ClockDrag(angle: angle(value.location))
                    state.fine = fine
                }
                // The original ring remains the gesture's coordinate origin when the endpoint changes rings.
                state.tracker.update(angle: angle(value.location), fine: fine)
                let limit = currentDate()
                let result = StudyClock.adjusted(state.original, target: state.target,
                                                  seconds: state.tracker.seconds, fine: fine, latest: limit)
                selection.wrappedValue = result
                if result.end == limit && state.target != .start {
                    // Release accumulated overshoot so reversing the pointer works immediately.
                    state.original = result
                    state.tracker = ClockDrag(angle: angle(value.location))
                }
                dragState = state
            }
            .onEnded { _ in
                guard let selection else { return }
                let focus = target == .end ? selection.wrappedValue.end.addingTimeInterval(-0.001) : selection.wrappedValue.start
                dragState = nil
                onDragEnded?(focus)
            }
    }
}

struct IntervalEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: AppModel
    @State private var interval: StudyInterval
    @State private var day: Date
    let pending: PendingStudyInterval?
    @State private var error: String?
    @State private var durationInput: String?
    @FocusState private var editingDuration: Bool

    init(interval: StudyInterval, model: AppModel, pending: PendingStudyInterval? = nil) {
        self.model = model
        self.pending = pending
        _interval = State(initialValue: interval)
        _day = State(initialValue: model.studyCalendar.dayStart(for: interval.start))
    }
    private var validationError: String? {
        if let durationInput, (try? TimeInput.parse(durationInput)) == nil {
            return tr("请输入大于零的分钟数，或用 时:分:秒 输入时长。", "Enter a positive number of minutes or use h:mm:ss.")
        }
        do { try HistoryStore.validate(interval, against: model.liveRecords, now: model.now); return nil }
        catch StudyError.overlapping {
            if let conflict = model.liveRecords.first(where: {
                $0.id != interval.id && $0.start < interval.end && interval.start < $0.end
            }) {
                return tr("与 \(conflict.start.formatted(.dateTime.locale(AppLanguage.locale).month().day().hour().minute().second())) – \(conflict.end.formatted(.dateTime.locale(AppLanguage.locale).hour().minute().second())) 的记录重叠", "Overlaps \(conflict.start.formatted(.dateTime.locale(AppLanguage.locale).month().day().hour().minute().second())) – \(conflict.end.formatted(.dateTime.locale(AppLanguage.locale).hour().minute().second()))")
            }
            return StudyError.overlapping.localizedDescription
        }
        catch { return error.localizedDescription }
    }

    private var duration: Binding<String> {
        Binding(get: {
            durationInput ?? TimeInput.format(interval.duration)
        }, set: { value in
            durationInput = value
            if let seconds = try? TimeInput.parse(value) {
                interval.end = interval.start.addingTimeInterval(seconds)
                error = nil
            }
        })
    }

    private func changeTime(_ value: Date, start: Bool) {
        if start {
            let length = interval.duration
            interval.start = value
            if pending != nil || value >= interval.end {
                interval.end = value.addingTimeInterval(length)
            }
        } else { interval.end = value }
        day = model.studyCalendar.dayStart(for: value.addingTimeInterval(start ? 0 : -0.001))
        durationInput = nil
        error = nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(pending != nil ? tr("校对学习记录", "Review Session") : model.records.contains(where: { $0.id == interval.id }) ? tr("修改学习记录", "Edit Session") : tr("补记学习记录", "Add Session"))
                    .font(.title2.weight(.semibold))
                Spacer()
                HStack(spacing: 8) {
                    Text(tr("时长", "Duration")).font(.callout).foregroundStyle(.secondary)
                    if pending == nil {
                        TextField(tr("时长", "Duration"), text: duration)
                            .monospacedDigit().multilineTextAlignment(.center).frame(width: 96)
                            .focused($editingDuration)
                            .onSubmit { if validationError == nil { editingDuration = false } }
                            .help(tr("输入分钟数，或输入 分:秒、时:分:秒。结束时间会自动计算。", "Enter minutes, mm:ss or h:mm:ss. The end time adjusts automatically."))
                            .accessibilityLabel(tr("时长，分钟数或时分秒", "Duration in minutes or h:mm:ss"))
                    } else {
                        Label(TimeInput.format(interval.duration), systemImage: "lock")
                            .monospacedDigit().help(tr("校对时保留原始时长", "Duration stays fixed during review"))
                    }
                }
            }
            StudyDateNavigator(date: Binding(get: { day }, set: { destination in
                interval = model.studyCalendar.moving(interval, from: day, to: destination)
                day = destination
                error = nil
            }), now: model.now)
            DayStudyRings(date: day, intervals: model.liveRecords, calendar: model.studyCalendar,
                          today: model.studyDay, clockReadout: model.statisticsReadout, diameter: 270,
                          selection: Binding(get: { interval }, set: { value in
                              interval = value
                              durationInput = nil
                              editingDuration = false
                              error = nil
                          }), locksDuration: pending != nil, currentDate: { model.now }, onDragEnded: { focus in
                let calendar = model.studyCalendar
                if focus < day || focus >= calendar.nextDay(day) { day = calendar.dayStart(for: focus) }
            })
            HStack(spacing: 12) {
                timeCard(tr("开始", "Start"), start: true)
                Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                timeCard(tr("结束", "End"), start: false).disabled(pending != nil)
            }
            HStack {
                if let message = validationError ?? error {
                    Text(message).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                } else if editingDuration {
                    Text(tr("输入分钟数、分:秒或时:分:秒，结束时间随时长变化。", "Enter minutes, mm:ss or h:mm:ss to adjust the end time.")).font(.caption).foregroundStyle(.secondary)
                } else if pending != nil {
                    Text(tr("调整开始时间或拖动整段，时长保持不变。", "Change the start or drag the entire session. Duration stays fixed.")).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(tr("可直接输入起止时间，或输入时长自动计算结束时间。", "Enter start and end times, or set a duration to calculate the end.")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(tr("取消", "Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction).disabled(model.isMutating)
                Button(tr("保存", "Save")) {
                    Task {
                        do {
                            if let pending { try await model.archive(pending, as: interval) }
                            else { try await model.saveInterval(interval) }
                            dismiss()
                        }
                        catch { self.error = error.localizedDescription }
                    }
                }.keyboardShortcut(.defaultAction).disabled(validationError != nil || model.isMutating || model.timerWriteBlocked)
            }
        }.padding(28).frame(width: 680)
            .onChange(of: editingDuration) { _, editing in
                if !editing, let value = durationInput, (try? TimeInput.parse(value)) != nil { durationInput = nil }
            }
            .interactiveDismissDisabled(model.isMutating)
    }

    private func timeCard(_ title: String, start: Bool) -> some View {
        let target: StudyClock.DragTarget = pending != nil ? .move : start ? .start : .end
        let date = start ? interval.start : interval.end
        return VStack(spacing: 6) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 7) {
                ForEach([-1, 1], id: \.self) { direction in
                    if direction == 1 {
                        IntervalDateField(title: title, date: Binding(get: { start ? interval.start : interval.end },
                            set: { changeTime($0, start: start) })).fixedSize()
                    }
                    TimeNudge(direction: direction, label: title) {
                        let fine = NSEvent.modifierFlags.contains(.option)
                        let next = StudyClock.adjusted(interval, target: target, seconds: Double(direction) * (fine ? 1 : 60),
                                                       fine: true, latest: model.now)
                        changeTime(start ? next.start : next.end, start: start)
                    }
                    .disabled(direction > 0 && date >= model.now && !start)
                }
            }
        }.frame(maxWidth: .infinity)
    }
}

// SwiftUI's macOS date picker omits seconds. AppKit supports them in the same keyboard-editable field.
struct IntervalDateField: NSViewRepresentable {
    let title: String
    @Binding var date: Date
    var timeOnly = false
    var limits: ClosedRange<Date>?
    @Environment(\.isEnabled) private var isEnabled

    @MainActor final class Coordinator: NSObject {
        var value: Binding<Date>
        init(_ value: Binding<Date>) { self.value = value }
        @objc func changed(_ picker: NSDatePicker) { value.wrappedValue = picker.dateValue }
    }
    func makeCoordinator() -> Coordinator { Coordinator($date) }
    func makeNSView(context: Context) -> NSDatePicker {
        let field = NSDatePicker()
        field.datePickerStyle = .textField
        field.datePickerElements = timeOnly ? [.hourMinuteSecond] : [.yearMonthDay, .hourMinuteSecond]
        field.font = .monospacedDigitSystemFont(ofSize: timeOnly ? 18 : 13, weight: timeOnly ? .semibold : .regular)
        field.minDate = limits?.lowerBound
        field.maxDate = limits?.upperBound
        field.setAccessibilityLabel(title + tr("日期和时间", " date and time"))
        field.target = context.coordinator
        field.action = #selector(Coordinator.changed(_:))
        field.isContinuous = true
        return field
    }
    func updateNSView(_ field: NSDatePicker, context: Context) {
        context.coordinator.value = $date
        if field.dateValue != date { field.dateValue = date }
        field.locale = AppLanguage.locale
        field.setAccessibilityLabel(title + tr("日期和时间", " date and time"))
        field.isEnabled = isEnabled
    }
}
