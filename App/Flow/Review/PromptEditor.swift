import SwiftUI

/// One multi-line prompt box, with a placeholder that lines up with the cursor.
///
/// A plain `TextEditor` keeps its own text inset, and SwiftUI gives no way to
/// read that value. A placeholder laid over it has to guess, and the guess is
/// wrong, so the cursor sits above and left of the placeholder on an empty box.
/// The plain style drops that built-in inset, so one constant here sets both
/// the text origin and the placeholder origin. The New Plan box and the comment
/// box both use this view, so the fix serves both.
struct PromptEditor: View {

    @Binding var text: String
    let placeholder: String
    var minHeight: CGFloat = 120

    /// The only number in this file. The text and the placeholder share it.
    private static let inset = EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)

    var body: some View {
        TextEditor(text: $text)
            .textEditorStyle(.plain)
            .scrollContentBackground(.hidden)
            .font(.body)
            .padding(Self.inset)
            .frame(minHeight: minHeight, alignment: .topLeading)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder)
                        .foregroundStyle(.tertiary)
                        .padding(Self.inset)
                        .allowsHitTesting(false)
                }
            }
    }
}
