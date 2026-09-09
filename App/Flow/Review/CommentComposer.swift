import SwiftUI
import FlowCore

/// Writes one comment. Kept small on purpose: the user is mid-presentation.
struct CommentComposer: View {

    let pending: PendingComment
    let onSave: (String) -> Void
    let onCancel: () -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Comment on \(pending.anchor.describedLocation)")
                    .font(.headline)
                Text(pending.slide.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let quote = pending.anchor.quote {
                Text("“\(quote)”")
                    .font(.callout.italic())
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
            }

            TextEditor(text: $text)
                .font(.body)
                .frame(minHeight: 110)
                .focused($focused)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("What should change?")
                            .foregroundStyle(.tertiary)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
                .accessibilityLabel("Comment text")

            HStack {
                Text("Claude reads this when you press Revise.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.escape, modifiers: [])
                Button("Add Comment") { onSave(trimmed) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(trimmed.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear { focused = true }
    }

    private var trimmed: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
