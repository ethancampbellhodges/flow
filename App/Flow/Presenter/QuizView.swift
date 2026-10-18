import SwiftUI
import FlowCore

/// One quiz question. The first reveal asks it, and the listener picks a
/// choice. The second reveal marks the right choice and says why.
struct QuizView: View {

    let slide: Slide
    let revealIndex: Int
    /// The choice the listener picked, or nil when they skipped the question.
    let choice: Int?
    let onAnswer: (Int) -> Void
    /// Receives the title of the slide that taught the point.
    let onRevisit: (String) -> Void

    @AppStorage("presenter.baseFontSize") private var baseFontSize: Double = 34

    private var answered: Bool { revealIndex >= 1 }
    private var choices: [String] { slide.bullets ?? [] }
    private var wrong: Bool { answered && choice != nil && choice != slide.answer }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(choices.enumerated()), id: \.offset) { index, text in
                Button {
                    onAnswer(index)
                } label: {
                    row(index: index, text: text)
                }
                .buttonStyle(.plain)
                .disabled(answered)
                .accessibilityLabel("Choice \(index + 1): \(text)")
                .accessibilityValue(accessibilityValue(for: index))
            }
            if answered {
                result
                    .padding(.top, 10)
            }
        }
    }

    private func row(index: Int, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(index + 1)")
                .font(.system(size: baseFontSize * 0.45, weight: .semibold).monospacedDigit())
                .foregroundStyle(.secondary)
            Text(markdown: text)
                .font(.system(size: baseFontSize * 0.55))
            Spacer(minLength: 0)
            if let mark = mark(for: index) {
                Image(systemName: mark.symbol)
                    .foregroundStyle(mark.color)
                    .font(.system(size: baseFontSize * 0.5))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .background(background(for: index), in: RoundedRectangle(cornerRadius: 10))
    }

    /// Why the answer is right, and a way back when the listener got it wrong.
    private var result: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let reason = slide.reason {
                Text(markdown: reason)
                    .font(.system(size: baseFontSize * 0.5))
                    .foregroundStyle(.secondary)
            }
            if wrong, let source = slide.source {
                Button("Go back to “\(source)”", systemImage: "arrow.uturn.backward") {
                    onRevisit(source)
                }
            }
        }
    }

    private func mark(for index: Int) -> (symbol: String, color: Color)? {
        guard answered else { return nil }
        if index == slide.answer { return ("checkmark.circle.fill", .green) }
        if index == choice { return ("xmark.circle.fill", .red) }
        return nil
    }

    private func background(for index: Int) -> some ShapeStyle {
        if answered, index == slide.answer { return AnyShapeStyle(.green.opacity(0.15)) }
        if answered, index == choice { return AnyShapeStyle(.red.opacity(0.12)) }
        return AnyShapeStyle(.quaternary.opacity(0.35))
    }

    private func accessibilityValue(for index: Int) -> String {
        guard answered else { return "" }
        if index == slide.answer { return "Right answer" }
        if index == choice { return "Your answer, wrong" }
        return ""
    }
}
