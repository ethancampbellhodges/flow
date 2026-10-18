import SwiftUI
import FlowCore

/// Writes one comment. Kept small on purpose: the user is mid-presentation.
struct CommentComposer: View {

    let pending: PendingComment
    let onSave: (String, [URL]) -> Void
    let onCancel: () -> Void

    @State private var text = ""
    @State private var images: [URL] = []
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

            PromptEditor(text: $text, placeholder: "What should change?", minHeight: 110)
                .focused($focused)
                .accessibilityLabel("Comment text")

            // A picture says what is wrong faster than a paragraph does.
            ImageWell(urls: $images)

            HStack {
                Text("Claude reads this when you press Revise.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.escape, modifiers: [])
                Button("Add Comment") { onSave(trimmed, images) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(trimmed.isEmpty && images.isEmpty)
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
