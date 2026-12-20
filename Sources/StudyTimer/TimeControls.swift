import SwiftUI
import StudyTimerCore

/// One full-height target per direction. Hold to repeat, or use the keyboard in the field.
struct TimeNudge: View {
    let direction: Int
    let label: String
    var unit: String = tr("分钟", "minute")
    var fineTime = true
    let action: () -> Void

    var body: some View {
        let title = (direction < 0 ? tr("减少", "Decrease ") : tr("增加", "Increase ")) + label + " 1 " + unit
        Button(action: action) {
            Image(systemName: direction < 0 ? "minus" : "plus")
                .font(.system(size: 14, weight: .semibold)).frame(width: 34, height: 34)
        }
        .buttonStyle(HoverButtonStyle(radius: 9, tinted: true))
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(title)
        .help(fineTime ? title + tr("，按住 ⌥ 可逐秒调整", ". Hold ⌥ for seconds.") : title)
    }
}

struct TimeNumber: View {
    let label: String
    let unit: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    @State private var draft: String?
    @FocusState private var editing: Bool

    private func nudge(_ direction: Int) -> some View {
        TimeNudge(direction: direction, label: label, unit: unit, fineTime: false) {
            draft = nil
            editing = false
            value = min(range.upperBound, max(range.lowerBound, value + direction))
        }.disabled(direction < 0 ? value <= range.lowerBound : value >= range.upperBound)
    }

    var body: some View {
        HStack(spacing: 3) {
            nudge(-1)
            TextField(label, text: Binding(get: { draft ?? String(value) }, set: { input in
                if input.isEmpty { draft = ""; return }
                guard input.allSatisfy(\.isNumber), let number = Int(input) else { return }
                let valid = min(range.upperBound, max(range.lowerBound, number))
                draft = number > range.upperBound ? String(valid) : input
                value = valid
            }))
            .font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
            .textFieldStyle(.plain).multilineTextAlignment(.center).focused($editing)
            .frame(width: 49, height: 34)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel(label)
            .onSubmit { editing = false; draft = nil }
            .onChange(of: editing) { _, active in if !active { draft = nil } }
            .onChange(of: value) { _, number in
                if let draft, Int(draft) != number { self.draft = nil }
            }
            nudge(1)
        }
    }
}
