import AppKit
import SwiftUI
import StudyTimerCore

struct FloatingAppearance: Equatable {
    let theme: TimerTheme
    let opacity: Double
    let reduceTransparency: Bool
    @MainActor init(_ preferences: Preferences) {
        theme = preferences.theme
        opacity = preferences.glassOpacity
        reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }
}

/// A shared rounded, behind-window material for all three desktop surfaces.
@MainActor final class FloatingSurface: NSView {
    private let blur = NSVisualEffectView()
    private let tint = NSView()
    private var applied: FloatingAppearance?
    init(radius: CGFloat) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = radius
        blur.blendingMode = .behindWindow
        blur.state = .active
        for item in [blur, tint] {
            item.autoresizingMask = [.width, .height]
            item.frame = bounds
            addSubview(item)
        }
        tint.wantsLayer = true
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }

    func apply(_ style: FloatingAppearance, controls: Bool = false) {
        guard style != applied else { return }
        applied = style
        let light = style.theme == .light
        let opaque = style.reduceTransparency
        appearance = NSAppearance(named: light ? .aqua : .darkAqua)
        blur.material = controls ? .popover : .hudWindow
        blur.isHidden = opaque
        // Keep a visible layer of desktop color even when macOS renders
        // HUD material as a solid gray backdrop.
        blur.alphaValue = controls ? 0.54 : 0.35
        let base = light ? NSColor(calibratedWhite: 0.98, alpha: 1) :
            NSColor(srgbRed: 0.055, green: 0.104, blue: 0.142, alpha: 1)
        let alpha = style.theme == .glass ? (controls ? 0.39 + style.opacity * 0.55 : 0.22 + style.opacity * 0.50)
            : (controls ? 0.81 : 0.62)
        tint.layer?.backgroundColor = base.withAlphaComponent(opaque ? 1 : alpha).cgColor
        layer?.borderWidth = controls ? 1 : 0.5
        layer?.borderColor = (light ? NSColor.black : NSColor.white)
            .withAlphaComponent(controls ? 0.23 : 0.10).cgColor
    }
}

final class TimerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Shared by hover, press and release. A resize grip never performs a click.
enum TimerHit: Equatable {
    case outside, resizeWidth, resizeHeight, controls, timer

    static let grip: CGFloat = 6
    static func target(at point: CGPoint, in bounds: CGRect) -> Self {
        guard bounds.contains(point) else { return .outside }
        let inner = bounds.insetBy(dx: grip, dy: grip)
        if point.x < inner.minX || point.x >= inner.maxX { return .resizeWidth }
        if point.y < inner.minY || point.y >= inner.maxY { return .resizeHeight }
        return point.x < bounds.midX ? .controls : .timer
    }
}

@MainActor final class FloatingView: NSView {
    private let content = FloatingSurface(radius: 15)
    private let leftHint = NSView()
    private let timePrefixLabel = NSTextField(labelWithString: "00:00:")
    private let secondsLabel = NSTextField(labelWithString: "00")
    private let timerHint = NSImageView()
    private var readout = "00:00:00"
    var openControls: (() -> Void)?
    var toggleTimer: (() -> Bool)?
    var frameChanged: ((Bool) -> Void)?
    var frameChanging: (() -> Void)?
    var clampFrame: ((NSRect) -> NSRect)?
    private var initialFrame = NSRect.zero
    private var initialPoint = NSPoint.zero
    private var edges = (left: false, right: false, bottom: false, top: false)
    private var pressed: TimerHit = .outside
    private var moved = false
    private var tracking: NSTrackingArea?
    private var hoveringRightHalf = false
    private var timerHintSymbol: String?
    private var timerAction: String?
    private var lastLanguage: AppLanguage?
    private var warningLevel = 0
    private var appliedStyle: FloatingAppearance?
    private var isResizing: Bool { edges.left || edges.right || edges.bottom || edges.top }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        addSubview(content)
        leftHint.wantsLayer = true
        leftHint.alphaValue = 0
        leftHint.setAccessibilityElement(false)
        content.addSubview(leftHint)
        for label in [timePrefixLabel, secondsLabel] {
            label.alignment = .center; label.lineBreakMode = .byClipping
            label.setAccessibilityElement(false)
            content.addSubview(label)
        }
        content.addSubview(timerHint)
        timerHint.wantsLayer = true
        timerHint.layer?.cornerRadius = 6
        timerHint.imageScaling = .scaleProportionallyDown
        timerHint.alphaValue = 0
        timerHint.setAccessibilityElement(false)
        setAccessibilityElement(true); setAccessibilityRole(.button)
        setAccessibilityLabel(tr("学习计时器，\(readout)", "StudyTimer, \(readout)"))
        setAccessibilityHelp(tr("左半边打开控制面板或拖动窗口，右半边切换计时，拖动边缘调整大小。", "Click the left side for controls or drag to move. Click the right side to toggle the timer. Drag an edge to resize."))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) 不支持") }
    override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(point) ? self : nil }
    override var needsPanelToBecomeKey: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        guard let event else { return false }
        let point = convert(event.locationInWindow, from: nil)
        return bounds.contains(point)
    }
    override func accessibilityPerformPress() -> Bool {
        guard let openControls else { return false }
        openControls()
        return true
    }
    func update(text: String, status: TimerStatus, isCountdown: Bool, preferences: Preferences,
                remaining: TimeInterval? = nil, ready: Bool = false, isBreak: Bool = false) {
        if readout != text || lastLanguage != AppLanguage.current {
            lastLanguage = AppLanguage.current
            setAccessibilityHelp(tr("左半边打开控制面板或拖动窗口，右半边切换计时，拖动边缘调整大小。", "Click the left side for controls or drag to move. Click the right side to toggle the timer. Drag an edge to resize."))
            let changedLength = readout.count != text.count
            readout = text
            let prefix = String(text.dropLast(2))
            if timePrefixLabel.stringValue != prefix { timePrefixLabel.stringValue = prefix }
            secondsLabel.stringValue = String(text.suffix(2))
            setAccessibilityLabel(tr("学习计时器，\(text)", "StudyTimer, \(text)"))
            if changedLength { needsLayout = true }
        }
        let (symbol, action) = switch status {
        case .running: (isCountdown ? "pause.fill" : "arrow.counterclockwise", isCountdown ? tr("暂停计时", "Pause") : tr("保存本段并暂停", "Save session and pause"))
        case .paused: ("play.fill", ready ? tr("开始正计时", "Start Stopwatch") : tr("继续计时", "Resume"))
        case .completed: isBreak ? ("play.fill", tr("开始正计时", "Start Stopwatch")) : ("arrow.clockwise", tr("重新开始", "Repeat"))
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
        content.apply(style)
        leftHint.layer?.backgroundColor = foreground.withAlphaComponent(0.08).cgColor
        timerHint.contentTintColor = foreground
        timerHint.layer?.backgroundColor = foreground.withAlphaComponent(0.15).cgColor
        needsLayout = true
    }
    override func layout() {
        super.layout(); content.frame = bounds
        let radius = min(26, max(10, bounds.height * 0.26))
        leftHint.frame = NSRect(x: 3, y: 3, width: bounds.midX - 4, height: bounds.height - 6)
        leftHint.layer?.cornerRadius = max(3, radius - 2)
        content.layer?.cornerRadius = radius
        let text = readout as NSString
        func rounded(_ size: CGFloat) -> NSFont {
            let base = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .bold)
            guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
            return NSFont(descriptor: descriptor, size: size) ?? base
        }
        var size = max(12, min(bounds.height * 0.56, bounds.width / 4.65))
        var font = rounded(size)
        while text.size(withAttributes: [.font: font]).width > bounds.width - 16 && size > 10 {
            size -= 0.5; font = rounded(size)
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
        let target = TimerHit.target(at: p, in: bounds)
        leftHint.alphaValue = target == .controls ? 1 : 0
        setTimerHintVisible(target == .timer)
        let hint: String?
        switch target {
        case .controls:
            hint = tr("单击开关控制面板，拖动移动窗口", "Click to toggle controls or drag to move")
            NSCursor.openHand.set()
        case .timer:
            hint = timerAction
            NSCursor.pointingHand.set()
        case .resizeWidth, .resizeHeight:
            hint = tr("拖动调整大小", "Drag to resize")
            (target == .resizeWidth ? NSCursor.resizeLeftRight : .resizeUpDown).set()
        case .outside:
            hint = nil
            NSCursor.arrow.set()
        }
        if toolTip != hint { toolTip = hint }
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
        pressed = TimerHit.target(at: p, in: bounds)
        let inner = bounds.insetBy(dx: TimerHit.grip, dy: TimerHit.grip)
        edges = (p.x < inner.minX, p.x >= inner.maxX, p.y < inner.minY, p.y >= inner.maxY)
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
            guard pressed == .controls else { return }
            frame.origin.x += dx; frame.origin.y += dy; NSCursor.closedHand.set()
        }
        window.setFrame(clampFrame?(frame) ?? Self.clamp(frame), display: true)
        frameChanging?()
    }
    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        updatePointer(at: point)
        if moved {
            if isResizing || pressed == .controls { frameChanged?(!isResizing) }
            return
        }
        guard pressed == TimerHit.target(at: point, in: bounds) else { return }
        if pressed == .timer { _ = toggleTimer?() }
        if pressed == .controls { openControls?() }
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
    private var mouseMonitor: Any?
    private var localMonitor: Any?
    private var controls: TimerPanel?
    private var controlsSize = NSSize.zero
    private var badges: [(panel: NSPanel, view: FloatingBadgeView)] = []
    private var lastBadgeLayout = (count: 0, alignLeading: false)
    private var lastBodyFrame = NSRect.zero
    var showStatistics: (() -> Void)?
    var showSettings: (() -> Void)?

    init(model: AppModel, initiallyVisible: Bool = true) {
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
        panel.title = tr("学习计时器", "StudyTimer")
        view.openControls = { [weak self] in self?.toggleControls() }
        view.toggleTimer = { [weak self] in self?.toggleTimer() ?? false }
        view.frameChanged = { [weak self] move in self?.finishDrag(move) }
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
            content.didMove = { [weak self] in self?.finishDrag(true) }
            content.clicked = { [weak self] in self?.toggleControls() }
            badges.append((badge, content))
        }
        if initiallyVisible { panel.orderFrontRegardless() }
        update()
        // Close explicitly on focus changes outside the timer and its badges.
        NotificationCenter.default.addObserver(self, selector: #selector(deactivated),
            name: NSApplication.didResignActiveNotification, object: NSApp)
        NotificationCenter.default.addObserver(self, selector: #selector(otherWindowBecameKey(_:)),
            name: NSWindow.didBecomeKeyNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(accessibilityChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }
    func update() {
        let title = tr("学习计时器", "StudyTimer")
        if panel.title != title { panel.title = title }
        view.update(text: model.engine.display, status: model.engine.state.status,
                    isCountdown: model.engine.state.target != nil, preferences: model.floatingPreferences,
                    remaining: model.engine.state.target.map { max(0, $0 - model.engine.elapsed) },
                    ready: model.isReady, isBreak: model.engine.state.isBreak)
        let level: NSWindow.Level = model.preferences.alwaysOnTop ? .floating : .normal
        if panel.level != level {
            panel.level = level
            if panel.isVisible && model.preferences.alwaysOnTop { panel.orderFrontRegardless() }
        }
        if let controls, let surface = controls.contentView as? FloatingSurface {
            let name = tr("计时控制", "Timer Controls")
            if controls.title != name { controls.title = name }
            surface.apply(FloatingAppearance(model.floatingPreferences), controls: true)
        }
        updateBadges()
        configureFade()
    }

    private func configureFade() {
        if model.preferences.options.fade && panel.isVisible {
            if mouseMonitor == nil {
                mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.updateFade() }
                localMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
                    self?.updateFade()
                    return event
                }
            }
        } else {
            if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor); self.mouseMonitor = nil }
            if let localMonitor { NSEvent.removeMonitor(localMonitor); self.localMonitor = nil }
        }
        updateFade()
    }

    private func updateFade() {
        let faded = model.preferences.options.fade && panel.isVisible && controls == nil
            && panel.frame.insetBy(dx: -20, dy: -20).contains(NSEvent.mouseLocation)
        let opacity: CGFloat = faded ? 0.34 : 1
        guard panel.alphaValue != opacity else { return }
        panel.alphaValue = opacity
        for badge in badges { badge.panel.alphaValue = opacity }
    }

    private func finishDrag(_ moved: Bool) {
        if moved && model.preferences.options.snap, let screen = panel.screen {
            let group = FloatingBadgeLayout.groupBounds(body: panel.frame, count: lastBadgeLayout.count,
                                                         alignLeading: lastBadgeLayout.alignLeading)
            let delta = Self.snapOffset(group, in: CGRect(x: screen.frame.minX, y: screen.frame.minY,
                width: screen.frame.width, height: screen.visibleFrame.maxY - screen.frame.minY))
            panel.setFrame(clampedBody(panel.frame.offsetBy(dx: delta.x, dy: delta.y)), display: true)
            updateBadges()
        }
        rememberFrame()
    }

    static func snapOffset(_ group: CGRect, in workspace: CGRect) -> CGPoint {
        let bounds = workspace.insetBy(dx: 6, dy: 6)
        func offset(_ near: CGFloat, _ far: CGFloat) -> CGFloat {
            abs(near) <= 16 ? near : abs(far) <= 16 ? far : 0
        }
        return CGPoint(x: offset(bounds.minX - group.minX, bounds.maxX - group.maxX),
                       y: offset(bounds.minY - group.minY, bounds.maxY - group.maxY))
    }

    private func badgeReadings(total: TimeInterval?) -> [(String, String)] {
        var values: [(String, String)] = []
        if let elapsed = model.pauseElapsed {
            if model.saveFailure != nil { values.append((tr("保存重试中", "Retrying"), TimeInput.format(elapsed))) }
            else if let duration = model.pauseReceipt { values.append((tr("已记录", "Saved"), TimeInput.format(duration))) }
            else { values.append((model.engine.state.pauseReason?.title ?? tr("暂停", "Paused"), TimeInput.format(elapsed))) }
        }
        if let total { values.append((tr("今日", "Today"), TimeInput.format(total))) }
        return values
    }
    private func clampedBody(_ proposed: NSRect) -> NSRect {
        let body = FloatingView.clamp(proposed)
        let screen = NSScreen.screens.max { a, b in
            body.intersection(a.frame).width * body.intersection(a.frame).height < body.intersection(b.frame).width * body.intersection(b.frame).height
        } ?? NSScreen.main!
        let workspace = NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width,
                               height: screen.visibleFrame.maxY - screen.frame.minY)
        let paused = model.pauseElapsed != nil
        let count = (paused ? 1 : 0) + (model.preferences.showTodayTotalOnFloatingWindow ? 1 : 0)
        return FloatingBadgeLayout.clampedBody(body, count: count, alignLeading: paused, workspace: workspace)
    }
    private func updateBadges() {
        let total = model.preferences.showTodayTotalOnFloatingWindow ? model.todayTotal : nil
        let readings = badgeReadings(total: total)
        let layout = (count: readings.count, alignLeading: model.pauseElapsed != nil)
        let layoutChanged = lastBadgeLayout != layout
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
                let daily = model.preferences.showTodayTotalOnFloatingWindow && index == readings.count - 1
                let title = daily ? tr("今日累计", "Today’s total") : readings[index].0
                if item.panel.title != title { item.panel.title = title }
                let progress = daily && model.preferences.goalEnabled && model.preferences.showFloatingGoalProgress
                    ? total.map { $0 / (Double(model.preferences.dailyGoalMinutes) * 60) } : nil
                item.view.update(title: readings[index].0, value: readings[index].1, preferences: model.floatingPreferences,
                                 reason: daily ? nil : model.engine.state.pauseReason, progress: progress)
                if item.panel.level != panel.level { item.panel.level = panel.level }
                if needsGeometry && item.panel.frame != frames[index] { item.panel.setFrame(frames[index], display: true) }
                if item.panel.parent !== panel { panel.addChildWindow(item.panel, ordered: .above) }
                if !item.panel.isVisible { item.panel.orderFrontRegardless() }
            } else {
                if item.panel.parent != nil { panel.removeChildWindow(item.panel) }
                if item.panel.isVisible { item.panel.orderOut(nil) }
            }
        }
        lastBadgeLayout = layout; lastBodyFrame = panel.frame
        if needsGeometry { positionControls() }
    }

    private func positionControls() {
        guard let controls, let screen = panel.screen else { return }
        let group = FloatingBadgeLayout.groupBounds(body: panel.frame, count: lastBadgeLayout.count,
                                                     alignLeading: lastBadgeLayout.alignLeading)
        let frame = FloatingBadgeLayout.controlsFrame(group: group, size: controlsSize, workspace: screen.visibleFrame)
        if controls.frame != frame { controls.setFrame(frame, display: true) }
    }
    func toggleVisibility() {
        if panel.isVisible {
            closeControls()
            view.setTimerHintVisible(false)
            panel.orderOut(nil)
        }
        else { panel.orderFrontRegardless() }
        updateBadges()
        configureFade()
    }
    private func toggleTimer() -> Bool {
        guard model.shortcutEnabled else { return false }
        closeControls()
        model.toggle()
        return true
    }
    @objc private func deactivated() { closeControls() }
    @objc private func otherWindowBecameKey(_ notification: Notification) {
        guard let controls, let window = notification.object as? NSWindow,
              window !== panel, window !== controls,
              !badges.contains(where: { $0.panel === window }), window.styleMask.contains(.titled) else { return }
        closeControls()
    }
    private func closeControls() {
        firstHint?.close()
        guard let closing = controls else { return }
        controls = nil
        updateFade()
        panel.removeChildWindow(closing)
        closing.orderOut(nil)
        closing.contentView = nil
    }
    func showFirstUseHint() {
        guard !model.didLearnControls, model.isReady else { return }
        model.didLearnControls = true
        let hint = NSPopover()
        hint.behavior = .transient
        hint.contentViewController = NSHostingController(rootView: HStack(spacing: 16) {
            Label(tr("左侧选时长", "Left · Timer options"), systemImage: "arrow.down.left")
            Label(tr("右侧直接开始", "Right · Start"), systemImage: "arrow.down.right")
        }.padding(12).fixedSize())
        hint.show(relativeTo: view.bounds, of: view, preferredEdge: .maxY)
        firstHint = hint
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) { [weak hint] in hint?.close() }
    }
    private var firstHint: NSPopover?
    func toggleControls() {
        if controls != nil { closeControls() } else { showControls() }
    }
    func showControls() {
        firstHint?.close()
        if !panel.isVisible { toggleVisibility() }
        panel.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        if let controls { controls.makeKeyAndOrderFront(nil); return }
        let card = TimerPanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        card.isOpaque = false
        card.backgroundColor = .clear
        card.isReleasedWhenClosed = false
        card.hasShadow = true
        card.acceptsMouseMovedEvents = true
        card.hidesOnDeactivate = false
        card.collectionBehavior = panel.collectionBehavior
        card.level = .floating
        card.title = tr("计时控制", "Timer Controls")
        let surface = FloatingSurface(radius: 26)
        surface.apply(FloatingAppearance(model.floatingPreferences), controls: true)
        card.contentView = surface
        let content = ControlsView(model: model,
            statistics: { [weak self] in self?.closeControls(); self?.showStatistics?() },
            settings: { [weak self] in self?.closeControls(); self?.showSettings?() },
            close: { [weak self] in self?.closeControls() })
            .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self, weak card] size in
                guard let self, let card, self.controls === card, size.height > 0, self.controlsSize != size else { return }
                self.controlsSize = size
                self.positionControls()
            }
        let host = NSHostingView(rootView: content)
        host.autoresizingMask = [.width, .height]
        surface.addSubview(host)
        controlsSize = host.fittingSize
        host.sizingOptions = []
        controls = card
        updateFade()
        positionControls()
        host.frame = surface.bounds
        panel.addChildWindow(card, ordered: .above)
        card.makeKeyAndOrderFront(nil)
    }
    func rememberFrame() {
        var prefs = model.preferences
        prefs.windowX = panel.frame.minX; prefs.windowY = panel.frame.minY
        prefs.windowWidth = panel.frame.width; prefs.windowHeight = panel.frame.height
        model.preferences = prefs
        positionControls()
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
