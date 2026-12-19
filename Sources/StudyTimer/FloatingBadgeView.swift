import AppKit
import StudyTimerCore

@MainActor final class FloatingBadgeView: NSView {
    private let surface = FloatingSurface(radius: 10)
    private let title = NSTextField(labelWithString: "")
    private let value = NSTextField(labelWithString: "00:00")
    private let hover = CALayer()
    private let track = CALayer()
    private let fill = CALayer()
    private var progress: Double?
    private var tintReason: PauseReason?
    private var initialPoint = NSPoint.zero
    private var initialBody = NSRect.zero
    private var moved = false
    private var appliedStyle: FloatingAppearance?
    var bodyFrame: (() -> NSRect)?
    var moveBody: ((NSRect) -> Void)?
    var didMove: (() -> Void)?
    var clicked: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        addSubview(surface); addSubview(title); addSubview(value)
        hover.borderWidth = 1
        hover.cornerCurve = .continuous
        hover.isHidden = true
        hover.zPosition = 10
        layer?.addSublayer(hover)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited], owner: self))
        layer?.addSublayer(track)
        track.addSublayer(fill)
        track.zPosition = 9
        track.isHidden = true
        fill.backgroundColor = NSColor.systemTeal.cgColor
        title.alignment = .center; value.alignment = .center
        title.setAccessibilityElement(false); value.setAccessibilityElement(false)
        setAccessibilityElement(true); setAccessibilityRole(.button)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) 不支持") }

    func update(title text: String, value reading: String, preferences: Preferences,
                reason: PauseReason? = nil, progress fraction: Double? = nil) {
        let fraction = fraction.map { min(1, max(0, $0)) }
        if title.stringValue != text || value.stringValue != reading || progress != fraction {
            title.stringValue = text; value.stringValue = reading
            setAccessibilityLabel(tr("\(text)，\(reading)", "\(text), \(reading)") + (fraction.map { tr("，目标完成 \(Int($0 * 100))%", ", \(Int($0 * 100))% of goal") } ?? ""))
            if progress != fraction {
                let changedVisibility = (fraction == nil) != (progress == nil)
                progress = fraction
                if changedVisibility { needsLayout = true }
                else { updateProgress() }
            }
        }
        let style = FloatingAppearance(preferences)
        guard style != appliedStyle || reason != tintReason else { return }
        tintReason = reason
        appliedStyle = style
        let light = preferences.theme == .light
        appearance = NSAppearance(named: light ? .aqua : .darkAqua)
        surface.apply(style)
        let ink = light ? NSColor.black : .white
        hover.borderColor = ink.withAlphaComponent(0.38).cgColor
        hover.backgroundColor = ink.withAlphaComponent(0.10).cgColor
        value.textColor = light ? .black : .white
        let accent: NSColor = switch reason {
        case .manual: .systemTeal
        case .offline, .clockRollback: .systemOrange
        case .sleep: .systemIndigo
        default: light ? .black : .white
        }
        title.textColor = reason == nil ? accent.withAlphaComponent(0.76)
            : accent.blended(withFraction: light ? 0.38 : 0.44, of: light ? .black : .white) ?? accent
        track.backgroundColor = (light ? NSColor.black : .white).withAlphaComponent(0.18).cgColor
        needsLayout = true
    }

    private func updateProgress() {
        let scale = window?.backingScaleFactor ?? 1
        let width = (track.bounds.width * (progress ?? 0) * scale).rounded(.down) / scale
        guard width != fill.bounds.width || track.bounds.height != fill.bounds.height else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.frame = NSRect(x: 0, y: 0, width: width, height: track.bounds.height)
        CATransaction.commit()
    }

    override func mouseEntered(with event: NSEvent) { hover.isHidden = false }
    override func mouseExited(with event: NSEvent) { hover.isHidden = true }

    override func layout() {
        super.layout()
        surface.frame = bounds
        let scale = bounds.width / 84
        surface.layer?.cornerRadius = 10 * scale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        track.isHidden = progress == nil
        track.frame = NSRect(x: 10 * scale, y: 3 * scale, width: 64 * scale, height: 2 * scale)
        updateProgress()
        hover.frame = bounds
        hover.cornerRadius = 10 * scale
        track.cornerRadius = scale; fill.cornerRadius = scale
        CATransaction.commit()
        title.font = .systemFont(ofSize: 10 * scale, weight: .medium)
        value.font = .monospacedDigitSystemFont(ofSize: 13 * scale, weight: .semibold)
        title.frame = NSRect(x: 3 * scale, y: 23 * scale, width: bounds.width - 6 * scale, height: 14 * scale)
        value.frame = NSRect(x: 3 * scale, y: 5 * scale, width: bounds.width - 6 * scale, height: 17 * scale)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(point) ? self : nil }
    override func accessibilityPerformPress() -> Bool { clicked?(); return true }
    override func mouseDown(with event: NSEvent) {
        initialPoint = NSEvent.mouseLocation; initialBody = bodyFrame?() ?? .zero; moved = false
    }
    override func mouseDragged(with event: NSEvent) {
        let p = NSEvent.mouseLocation
        let dx = p.x - initialPoint.x, dy = p.y - initialPoint.y
        guard moved || hypot(dx, dy) > 4 else { return }
        moved = true; NSCursor.closedHand.set(); moveBody?(initialBody.offsetBy(dx: dx, dy: dy))
    }
    override func mouseUp(with event: NSEvent) {
        if moved { didMove?() }
        else if bounds.contains(convert(event.locationInWindow, from: nil)) { clicked?() }
        NSCursor.openHand.set()
    }
}
