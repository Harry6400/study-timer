import Foundation

struct FloatingAppearance: Equatable {
    let theme: TimerTheme
    let opacity: Double
    let reduceTransparency: Bool
    @MainActor init(_ preferences: Preferences) {
        theme = preferences.theme; opacity = preferences.glassOpacity
        reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }
}

import AppKit
import SwiftUI
import StudyTimerCore

final class TimerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor final class FloatingView: NSView {
    private let glass = NSGlassEffectView()
    private let content = NSView()
    private let leftHint = NSView()
    private let timePrefixLabel = NSTextField(labelWithString: "00:00:")
    private let secondsLabel = NSTextField(labelWithString: "00")
    private let timerHint = NSImageView()
    private var readout = "00:00:00"
    var openControls: (() -> Void)?
    var toggleTimer: (() -> Bool)?
    var frameChanged: (() -> Void)?
    var frameChanging: (() -> Void)?
    var clampFrame: ((NSRect) -> NSRect)?
    private var initialFrame = NSRect.zero
    private var initialPoint = NSPoint.zero
    private var edges = (left: false, right: false, bottom: false, top: false)
    private var pressedRightHalf = false
    private var moved = false
    private var tracking: NSTrackingArea?
    private var hoveringRightHalf = false
    private var timerHintSymbol: String?
    private var timerAction: String?
    private var warningLevel = 0
    private var appliedStyle: FloatingAppearance?
    private var isResizing: Bool { edges.left || edges.right || edges.bottom || edges.top }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        glass.style = .clear; glass.contentView = content
        content.wantsLayer = true
        leftHint.wantsLayer = true
        leftHint.alphaValue = 0
        leftHint.setAccessibilityElement(false)
        content.addSubview(leftHint)
        for label in [timePrefixLabel, secondsLabel] {
            label.alignment = .center; label.lineBreakMode = .byClipping
            label.setAccessibilityElement(false)
            content.addSubview(label)
        }
        content.addSubview(timerHint); addSubview(glass)
        timerHint.wantsLayer = true
        timerHint.layer?.cornerRadius = 6
        timerHint.imageScaling = .scaleProportionallyDown
        timerHint.alphaValue = 0
        timerHint.setAccessibilityElement(false)
        setAccessibilityElement(true); setAccessibilityRole(.button)
        setAccessibilityLabel("学习计时器，\(readout)")
        setAccessibilityHelp("左半边打开控制面板或拖动窗口，右半边切换计时，拖动边缘调整大小。")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) 不支持") }
    override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(point) ? self : nil }
    override var needsPanelToBecomeKey: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        guard let event else { return false }
        let point = convert(event.locationInWindow, from: nil)
        return bounds.contains(point) && isRightHalf(point)
    }
    override func accessibilityPerformPress() -> Bool {
        guard let openControls else { return false }
        openControls()
        return true
    }
    func update(text: String, status: TimerStatus, isCountdown: Bool, preferences: Preferences,
                remaining: TimeInterval? = nil, ready: Bool = false) {
        if readout != text {
            let changedLength = readout.count != text.count
            readout = text
            let prefix = String(text.dropLast(2))
            if timePrefixLabel.stringValue != prefix { timePrefixLabel.stringValue = prefix }
            secondsLabel.stringValue = String(text.suffix(2))
            setAccessibilityLabel("学习计时器，\(text)")
            if changedLength { needsLayout = true }
        }
        let (symbol, action) = switch status {
        case .running: (isCountdown ? "pause.fill" : "arrow.counterclockwise", "暂停计时")
        case .paused: ("play.fill", ready ? "开始正计时" : "继续计时")
        case .completed: ("arrow.clockwise", "重新开始")
        }
        if symbol != timerHintSymbol || action != timerAction {
            timerAction = action
            timerHintSymbol = symbol
            timerHint.image = NSImage(systemSymbolName: symbol, accessibilityDescription: action)?
                .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold))
            setAccessibilityCustomActions([
                NSAccessibilityCustomAction(name: action) { [weak self] in self?.toggleTimer?() ?? false }
            ])
        }
        let style = FloatingAppearance(preferences)
        let level = status == .running && isCountdown ? max(0, 61 - Int(ceil(remaining ?? 61))) : 0
        let foreground = preferences.theme == .light ? NSColor.black : .white
        if warningLevel != level || appliedStyle != style {
            warningLevel = level
            let warm = preferences.theme == .light ? NSColor(red: 0.68, green: 0.26, blue: 0.02, alpha: 1)
                : NSColor(red: 1, green: 0.72, blue: 0.38, alpha: 1)
            let color = foreground.blended(withFraction: CGFloat(min(60, level)) / 60, of: warm) ?? foreground
            timePrefixLabel.textColor = color
            secondsLabel.textColor = color
        }
        guard style != appliedStyle else { return }
        appliedStyle = style
        let solid = preferences.theme != .glass || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        appearance = NSAppearance(named: preferences.theme == .light ? .aqua : .darkAqua)
        glass.isHidden = solid
        if solid {
            if content.superview !== self { glass.contentView = nil; content.removeFromSuperview(); addSubview(content) }
            content.layer?.backgroundColor = (preferences.theme == .light ? NSColor(calibratedWhite: 0.96, alpha: 1) : NSColor(calibratedWhite: 0.095, alpha: 1)).cgColor
        } else {
            if content.superview === self { content.removeFromSuperview(); glass.contentView = content }
            content.layer?.backgroundColor = NSColor.black.withAlphaComponent(preferences.glassOpacity * 0.55).cgColor
            glass.tintColor = NSColor(calibratedWhite: 0.05, alpha: preferences.glassOpacity)
        }
        leftHint.layer?.backgroundColor = foreground.withAlphaComponent(0.08).cgColor
        timerHint.contentTintColor = foreground
        timerHint.layer?.backgroundColor = foreground.withAlphaComponent(0.15).cgColor
        content.layer?.borderWidth = 0.75
        content.layer?.borderColor = (preferences.theme == .light ? NSColor.black.withAlphaComponent(0.2) : NSColor.white.withAlphaComponent(0.35)).cgColor
        needsLayout = true
    }
    override func layout() {
        super.layout(); glass.frame = bounds; content.frame = bounds
        let radius = min(12, max(6, bounds.height * 0.12))
        leftHint.frame = NSRect(x: 3, y: 3, width: bounds.midX - 4, height: bounds.height - 6)
        leftHint.layer?.cornerRadius = max(3, radius - 2)
        glass.cornerRadius = radius; content.layer?.cornerRadius = radius
        let text = readout as NSString
        var size = max(12, min(bounds.height * 0.52, bounds.width / 4.7))
        var font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .bold)
        while text.size(withAttributes: [.font: font]).width > bounds.width - 16 && size > 10 {
            size -= 0.5; font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .bold)
        }
        timePrefixLabel.font = font
        secondsLabel.font = font
        let prefixWidth = (timePrefixLabel.stringValue as NSString).size(withAttributes: [.font: font]).width
        let secondsWidth = (secondsLabel.stringValue as NSString).size(withAttributes: [.font: font]).width
        let textX = bounds.midX - (prefixWidth + secondsWidth) / 2
        let secondsX = textX + prefixWidth
        let height = ceil(font.ascender - font.descender + 4)
        let y = bounds.midY - height / 2 - 1
        // The fields have padding, while the glyphs share one centered readout.
        timePrefixLabel.frame = NSRect(x: textX - 4, y: y, width: prefixWidth + 8, height: height)
        secondsLabel.frame = NSRect(x: secondsX - 4, y: y, width: secondsWidth + 8, height: height)

        let hintSize = min(22, secondsWidth)
        timerHint.frame = NSRect(x: secondsLabel.frame.midX - hintSize / 2, y: bounds.midY - hintSize / 2,
                                 width: hintSize, height: hintSize)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited], owner: self)
        addTrackingArea(area); tracking = area
    }
    private func isRightHalf(_ point: NSPoint) -> Bool { point.x >= bounds.midX }

    func setTimerHintVisible(_ visible: Bool) {
        guard hoveringRightHalf != visible else { return }
        hoveringRightHalf = visible
        let opacity: CGFloat = visible ? 0.85 : 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.12
            timerHint.animator().alphaValue = opacity
            secondsLabel.animator().alphaValue = visible ? 0 : 1
        }
    }

    private func updatePointer(at p: NSPoint) {
        let left = bounds.insetBy(dx: 6, dy: 6).contains(p) && !isRightHalf(p)
        leftHint.alphaValue = left ? 1 : 0
        let hint = left ? "单击打开控制面板，拖动移动窗口" : timerAction
        if toolTip != hint { toolTip = hint }
        guard bounds.contains(p) else {
            setTimerHintVisible(false)
            NSCursor.arrow.set()
            return
        }
        let rightHalf = isRightHalf(p)
        setTimerHintVisible(rightHalf)
        if p.x < 6 || p.x > bounds.width - 6 { NSCursor.resizeLeftRight.set() }
        else if p.y < 6 || p.y > bounds.height - 6 { NSCursor.resizeUpDown.set() }
        else { (rightHalf ? NSCursor.pointingHand : .openHand).set() }
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) {
        updatePointer(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseExited(with event: NSEvent) {
        leftHint.alphaValue = 0
        setTimerHintVisible(false)
        NSCursor.arrow.set()
    }
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        initialFrame = window.frame; initialPoint = NSEvent.mouseLocation; moved = false
        let p = convert(event.locationInWindow, from: nil)
        pressedRightHalf = isRightHalf(p)
        edges = (p.x < 6, p.x > bounds.width - 6, p.y < 6, p.y > bounds.height - 6)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        let p = NSEvent.mouseLocation, dx = p.x - initialPoint.x, dy = p.y - initialPoint.y
        guard moved || hypot(dx, dy) > 4 else { return }
        moved = true
        leftHint.alphaValue = 0
        setTimerHintVisible(false)
        var frame = initialFrame
        if isResizing {
            if edges.left {
                frame.size.width = min(800, max(100, initialFrame.width - dx)); frame.origin.x = initialFrame.maxX - frame.width
            }
            if edges.right { frame.size.width = min(800, max(100, initialFrame.width + dx)) }
            if edges.bottom {
                frame.size.height = min(400, max(38, initialFrame.height - dy)); frame.origin.y = initialFrame.maxY - frame.height
            }
            if edges.top { frame.size.height = min(400, max(38, initialFrame.height + dy)) }
        } else {
            guard !pressedRightHalf else { return }
            frame.origin.x += dx; frame.origin.y += dy; NSCursor.closedHand.set()
        }
        window.setFrame(clampFrame?(frame) ?? Self.clamp(frame), display: true)
        frameChanging?()
    }
    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        updatePointer(at: point)
        if moved {
            if isResizing || !pressedRightHalf { frameChanged?() }
            return
        }
        guard bounds.contains(point), pressedRightHalf == isRightHalf(point) else { return }
        if pressedRightHalf { _ = toggleTimer?() }
        else { openControls?() }
    }
    static func clamp(_ original: NSRect) -> NSRect {
        let screen = NSScreen.screens.max { a, b in
            original.intersection(a.frame).width * original.intersection(a.frame).height < original.intersection(b.frame).width * original.intersection(b.frame).height
        } ?? NSScreen.main!
        var frame = original
        frame.size.width = min(frame.width, screen.frame.width - 12)
        frame.size.height = min(frame.height, screen.visibleFrame.height - 12)
        frame.origin.x = max(screen.frame.minX + 6, min(frame.minX, screen.frame.maxX - frame.width - 6))
        frame.origin.y = max(screen.frame.minY + 6, min(frame.minY, screen.visibleFrame.maxY - frame.height - 6))
        return frame
    }
}

@MainActor final class FloatingController {
    let panel: TimerPanel
    let view: FloatingView
    private let model: AppModel
    private var popover: NSPopover?
    private var badges: [(panel: NSPanel, view: FloatingBadgeView)] = []
    private var lastBadgeLayout = (count: 0, alignLeading: false)
    private var lastBodyFrame = NSRect.zero
    var showStatistics: (() -> Void)?
    var showSettings: (() -> Void)?

    init(model: AppModel) {
        self.model = model
        let prefs = model.preferences, screen = NSScreen.main!
        let frame = FloatingView.clamp(NSRect(x: prefs.windowX ?? screen.frame.minX + 20,
            y: prefs.windowY ?? screen.frame.minY + 12, width: prefs.windowWidth, height: prefs.windowHeight))
        panel = TimerPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        view = FloatingView(frame: NSRect(origin: .zero, size: frame.size))
        panel.contentView = view; panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = true; panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.setAccessibilityRole(.window); panel.setAccessibilitySubrole(.floatingWindow)
        panel.becomesKeyOnlyIfNeeded = true
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .ignoresCycle]
        panel.title = "学习计时器"
        view.openControls = { [weak self] in self?.toggleControls() }
        view.toggleTimer = { [weak self] in self?.toggleTimer() ?? false }
        view.frameChanged = { [weak self] in self?.rememberFrame() }
        view.frameChanging = { [weak self] in self?.updateBadges() }
        view.clampFrame = { [weak self] frame in self?.clampedBody(frame) ?? frame }
        for _ in 0..<2 {
            let badge = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            let content = FloatingBadgeView(frame: .zero)
            badge.contentView = content; badge.isOpaque = false; badge.backgroundColor = .clear
            badge.hasShadow = true; badge.hidesOnDeactivate = false; badge.isReleasedWhenClosed = false
            badge.isFloatingPanel = true; badge.collectionBehavior = panel.collectionBehavior
            badge.setAccessibilityRole(.window); badge.setAccessibilitySubrole(.floatingWindow)
            content.bodyFrame = { [weak self] in self?.panel.frame ?? .zero }
            content.moveBody = { [weak self] frame in
                guard let self else { return }
                self.panel.setFrame(self.clampedBody(frame), display: true); self.updateBadges()
            }
            content.didMove = { [weak self] in self?.rememberFrame() }
            content.clicked = { [weak self] in self?.toggleControls() }
            badges.append((badge, content))
        }
        panel.orderFrontRegardless(); update()
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(accessibilityChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }
    func update() {
        view.update(text: model.engine.display, status: model.engine.state.status,
                    isCountdown: model.engine.state.target != nil, preferences: model.preferences,
                    remaining: model.engine.state.target.map { max(0, $0 - model.engine.elapsed) },
                    ready: model.isReady)
        let level: NSWindow.Level = model.preferences.alwaysOnTop ? .floating : .normal
        if panel.level != level { panel.level = level }
        updateBadges()
    }
    private var badgeReadings: [(String, String)] {
        var values: [(String, String)] = []
        if let elapsed = model.pauseElapsed {
            if model.saveFailure != nil { values.append(("保存重试中", TimeInput.format(elapsed))) }
            else if let duration = model.pauseReceipt { values.append(("已记录", TimeInput.format(duration))) }
            else { values.append((model.engine.state.pauseReason?.title ?? "暂停", TimeInput.format(elapsed))) }
        }
        if model.preferences.showTodayTotalOnFloatingWindow { values.append(("今日", TimeInput.format(model.todayTotal))) }
        return values
    }
    private func clampedBody(_ proposed: NSRect) -> NSRect {
        let body = FloatingView.clamp(proposed)
        let screen = NSScreen.screens.max { a, b in
            body.intersection(a.frame).width * body.intersection(a.frame).height < body.intersection(b.frame).width * body.intersection(b.frame).height
        } ?? NSScreen.main!
        let workspace = NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width,
                               height: screen.visibleFrame.maxY - screen.frame.minY)
        return FloatingBadgeLayout.clampedBody(body, count: badgeReadings.count,
                                               alignLeading: model.pauseElapsed != nil, workspace: workspace)
    }
    private func updateBadges() {
        let readings = badgeReadings
        let layout = (count: readings.count, alignLeading: model.pauseElapsed != nil)
        let layoutChanged = lastBadgeLayout != layout
        let reposition = popover?.isShown == true && layoutChanged
        let needsGeometry = lastBodyFrame != panel.frame || layoutChanged
        if needsGeometry {
            let safe = clampedBody(panel.frame)
            if panel.isVisible && safe != panel.frame { panel.setFrame(safe, display: true) }
        }
        let frames = needsGeometry ? FloatingBadgeLayout.frames(above: panel.frame, count: layout.count,
                                                                alignLeading: layout.alignLeading) : []
        for index in badges.indices {
            let item = badges[index]
            if panel.isVisible && index < readings.count {
                item.panel.title = readings[index].0 == "今日" ? "今日累计" : readings[index].0
                let daily = readings[index].0 == "今日"
                let progress = daily && model.preferences.showFloatingGoalProgress
                    ? model.todayTotal / (Double(model.preferences.dailyGoalMinutes) * 60) : nil
                item.view.update(title: readings[index].0, value: readings[index].1, preferences: model.preferences,
                                 reason: daily ? nil : model.engine.state.pauseReason, progress: progress)
                if item.panel.level != panel.level { item.panel.level = panel.level }
                if needsGeometry && item.panel.frame != frames[index] { item.panel.setFrame(frames[index], display: true) }
                if item.panel.parent !== panel { panel.addChildWindow(item.panel, ordered: .above) }
                if !item.panel.isVisible { item.panel.orderFrontRegardless() }
            } else {
                if item.panel.parent != nil { panel.removeChildWindow(item.panel) }
                item.panel.orderOut(nil)
            }
        }
        if reposition { positionPopover() }
        lastBadgeLayout = layout; lastBodyFrame = panel.frame
    }
    private func positionPopover() {
        guard let popover else { return }
        let above = panel.frame.midY < (panel.screen?.frame.midY ?? 400)
        let anchor: NSView = above && !badgeReadings.isEmpty ? badges[0].view : view
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: above ? .maxY : .minY)
        popover.contentViewController?.view.window?.makeKey()
    }
    func toggleVisibility() {
        if panel.isVisible {
            closeControls()
            view.setTimerHintVisible(false)
            panel.orderOut(nil)
        }
        else { panel.orderFrontRegardless() }
        updateBadges()
    }
    private func toggleTimer() -> Bool {
        guard model.shortcutEnabled else { return false }
        closeControls()
        model.toggle()
        return true
    }
    private func closeControls() {
        let closing = popover
        popover = nil
        closing?.close()
    }
    func toggleControls() {
        if popover?.isShown == true { closeControls(); return }
        let popover = NSPopover()
        popover.behavior = .transient
        let controller = NSHostingController(rootView: ControlsView(model: model,
            statistics: { [weak self] in self?.closeControls(); self?.showStatistics?() },
            settings: { [weak self] in self?.closeControls(); self?.showSettings?() }))
        controller.sizingOptions = [.preferredContentSize]
        let appearance = NSAppearance(named: model.preferences.theme == .light ? .aqua : .darkAqua)
        controller.view.appearance = appearance
        popover.appearance = appearance
        popover.contentViewController = controller
        self.popover = popover
        NSApp.activate(ignoringOtherApps: true)
        positionPopover()
        popover.contentViewController?.view.window?.makeKey()
    }
    func rememberFrame() {
        var prefs = model.preferences
        prefs.windowX = panel.frame.minX; prefs.windowY = panel.frame.minY
        prefs.windowWidth = panel.frame.width; prefs.windowHeight = panel.frame.height
        model.preferences = prefs
        if popover?.isShown == true { positionPopover() }
    }
    func restoreFrameFromPreferences() {
        let prefs = model.preferences
        if let x = prefs.windowX, let y = prefs.windowY {
            panel.setFrame(clampedBody(NSRect(x: x, y: y, width: prefs.windowWidth, height: prefs.windowHeight)), display: true)
            updateBadges()
        }
    }
    @objc private func screenChanged() { panel.setFrame(clampedBody(panel.frame), display: true); rememberFrame() }
    @objc private func accessibilityChanged() { update() }
}

private struct ControlsView: View {
    @ObservedObject var model: AppModel
    let statistics: () -> Void
    let settings: () -> Void
    @State private var input = ""
    @State private var error: String?
    @FocusState private var focused: Bool
    private var editableInput: Binding<String> {
        Binding(get: { input }, set: { value in
            input = value
            error = nil
        })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Circle().fill(model.isRunning ? Color.accentColor : Color.secondary).frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                    Text(model.statusText).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                ReadoutContent(readout: model.controlsReadout) { _, _ in
                    let total = TimeInput.format(model.todayTotal)
                    let visible = model.preferences.showTodayTotalOnFloatingWindow
                    Button { model.preferences.showTodayTotalOnFloatingWindow.toggle() } label: {
                        HStack(spacing: 6) {
                            Text("今日累计")
                            Text(total).monospacedDigit().fontWeight(.medium)
                            Image(systemName: visible ? "eye.fill" : "eye.slash").font(.system(size: 14))
                        }
                        .padding(.horizontal, 6)
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.bordered)
                    .help("悬浮显示今日累计")
                    .accessibilityLabel("悬浮显示今日累计")
                    .accessibilityValue("\(total)，\(visible ? "已开启" : "已关闭")")
                }
            }.font(.system(size: 12))

            VStack(alignment: .leading, spacing: 8) {
                Picker("快捷计时", selection: Binding(get: {
                    ["0", "15", "25", "45"].contains(input) ? input : ""
                }, set: { value in
                    editableInput.wrappedValue = value
                    focused = true
                })) {
                    Text("正计时").tag("0")
                    ForEach(["15", "25", "45"], id: \.self) { Text("\($0) 分").tag($0) }
                    Text("自定义").tag("")
                }.labelsHidden().pickerStyle(.segmented).controlSize(.regular)
                    .disabled(model.timerWriteBlocked)
                HStack(spacing: 8) {
                    TextField("计时时间", text: editableInput, prompt: Text("例如 25:00"))
                        .font(.system(size: 16, weight: .medium).monospacedDigit())
                        .textFieldStyle(.roundedBorder)
                        .focused($focused)
                        .onSubmit(start)
                        .accessibilityLabel("计时时间")
                    Button(model.isRunning ? "开始新计时" : "开始", action: start)
                        .buttonStyle(.borderedProminent)
                }
                .controlSize(.large)
                .disabled(model.timerWriteBlocked)

                if let error {
                    Text(error).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                } else if input.isEmpty {
                    Text("输入 0 正计时，或输入分钟数、分:秒、时:分:秒").foregroundStyle(.secondary)
                } else {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text(preview).foregroundStyle(crossesBoundary ? Color.orange : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }.font(.caption)

            if !model.isRunning, model.engine.state.pauseReason != nil, !model.timerWriteBlocked {
                VStack(alignment: .leading, spacing: 3) {
                    if let saved = model.committedThrough {
                        Text("记录已保存至 \(saved.formatted(.dateTime.month().day().hour().minute().second()))")
                    }
                    if !model.pendingIntervals.isEmpty {
                        Text("待校对 \(TimeInput.format(model.pendingIntervals.reduce(0) { $0 + $1.duration }))")
                    }
                }.font(.caption).foregroundStyle(.secondary)
            }
            if let failure = model.saveFailure {
                Label("保存失败，正在自动重试", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange).help(failure).accessibilityHint(failure)
            } else if model.isSaving {
                Text("正在保存…").font(.caption).foregroundStyle(.secondary)
            } else if let message = model.message {
                HStack(alignment: .top) {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                    Button { model.message = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain).help("关闭提示")
                }
            }

            Divider()
            HStack(spacing: 6) {
                control("chart.bar.xaxis", "学习统计", statistics)
                control("gearshape", "设置", settings)
                Toggle(isOn: $model.preferences.alwaysOnTop) {
                    controlLabel(model.preferences.alwaysOnTop ? "pin.fill" : "pin", "置顶")
                }
                .toggleStyle(.button)
                .help("切换悬浮窗置顶")
            }.controlSize(.regular)
        }.padding(16).frame(width: 344).fixedSize(horizontal: false, vertical: true)
            .defaultFocus($focused, true)
    }
    private var crossesBoundary: Bool {
        guard let seconds = try? TimeInput.parse(input) else { return false }
        return seconds >= model.engine.nextStudyDayBoundary.timeIntervalSince(model.now)
    }
    private var preview: String {
        do {
            guard let seconds = try TimeInput.parse(input) else { return "正计时 · 从 00:00 开始" }
            let duration = "倒计时 \(TimeInput.spokenDuration(seconds))"
            guard crossesBoundary else { return duration }
            let available = max(0, model.engine.nextStudyDayBoundary.timeIntervalSince(model.now))
            return "\(duration) · 凌晨 04:00 结算，最多可计 \(TimeInput.spokenDuration(available))"
        } catch {
            return "请输入分钟数（如 25），或输入 25:00、1:30:00。"
        }
    }
    private func start() {
        do { try model.start(text: input); input = ""; error = nil }
        catch StudyError.invalidInput { error = "请输入分钟数（如 25），或用冒号输入时间（如 25:00）。" }
        catch { self.error = error.localizedDescription }
    }
    private func control(_ symbol: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { controlLabel(symbol, title) }
            .buttonStyle(.bordered)
    }
    private func controlLabel(_ symbol: String, _ title: String) -> some View {
        Label(title, systemImage: symbol).labelStyle(.titleAndIcon)
            .font(.system(size: 12, weight: .medium))
            .frame(maxWidth: .infinity, minHeight: 24)
    }
}
