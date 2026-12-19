import SwiftUI

/// Keep the painted edge and the hit region identical, including label padding.
/// Hover belongs to each button so crossing a grid doesn't rebuild its parent.
struct HoverButtonStyle: ButtonStyle {
    var radius: CGFloat = 7
    var inset: CGFloat = 0
    var height: CGFloat = 0
    var tinted = false

    static let action = HoverButtonStyle(inset: 9, height: 25, tinted: true)

    func makeBody(configuration: Configuration) -> some View {
        Feedback(configuration: configuration, style: self)
    }

    private struct Feedback: View {
        let configuration: ButtonStyleConfiguration
        let style: HoverButtonStyle
        @Environment(\.colorScheme) private var scheme
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.colorSchemeContrast) private var contrast
        @State private var over = false

        var body: some View {
            let pressed = enabled && configuration.isPressed
            let active = enabled && (over || pressed)
            let shape = RoundedRectangle(cornerRadius: style.radius, style: .continuous)
            configuration.label
                .padding(.horizontal, style.inset)
                .frame(minHeight: style.height)
                .background(style.tinted ? StudyStyle.accent(scheme).opacity(0.075) : .clear, in: shape)
                .contentShape(shape)
                .overlay {
                    shape.fill(.primary.opacity(pressed ? 0.18 : active ? 0.09 : 0))
                        .strokeBorder(.primary.opacity(active ? (contrast == .increased ? 0.65 : 0.28) : 0), lineWidth: 1)
                        .allowsHitTesting(false)
                }
                .opacity(enabled ? 1 : 0.4)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: active)
                .onHover { over = $0 }
        }
    }
}

/// Each segment is a real button, with a separate hit region and keyboard focus.
struct HoverSegments<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let items: [(Value, String)]
    var height: CGFloat = 24
    var radius: CGFloat = 6
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focus: Value?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { index in
                let (value, label) = items[index]
                let selected = value == selection
                Button {
                    if !selected { selection = value }
                } label: {
                    Text(label)
                        .font(.system(size: 13, weight: selected ? .semibold : .medium))
                        .lineLimit(1).minimumScaleFactor(0.88)
                        .frame(maxWidth: .infinity).frame(height: height)
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .background(selected ? (scheme == .dark ? Color(red: 0.08, green: 0.52, blue: 0.46) : StudyStyle.pine) : .clear, in: shape)
                }
                .buttonStyle(HoverButtonStyle(radius: radius))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .focused($focus, equals: value)
                .onKeyPress(keys: [.leftArrow, .rightArrow]) { key in
                    let next = index + (key.key == .leftArrow ? -1 : 1)
                    guard items.indices.contains(next) else { return .handled }
                    selection = items[next].0
                    focus = selection
                    return .handled
                }
            }
        }
        .background(.primary.opacity(0.08), in: shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
