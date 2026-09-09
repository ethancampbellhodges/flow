import SwiftUI
import FlowCore

/// Renders slide prose with its block structure intact: paragraphs are
/// separated, lists are indented, code keeps its own styling.
///
/// SwiftUI's `Text` handles inline markup only, so the blocks come from
/// `MarkdownParser` and each one is laid out as its own view.
struct MarkdownView: View {

    let markdown: String
    /// Body text size. Headings and code scale from it.
    let size: Double

    private var blocks: [MarkdownBlock] { MarkdownParser.blocks(from: markdown) }

    var body: some View {
        VStack(alignment: .leading, spacing: size * 0.62) {
            ForEach(blocks) { block in
                view(for: block)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case .paragraph(let text):
            Text(markdown: text)
                .font(.system(size: size))
                .fixedSize(horizontal: false, vertical: true)

        case .heading(let level, let text):
            Text(markdown: text)
                .font(.system(size: size * headingScale(level), weight: .semibold))
                .padding(.top, size * 0.2)

        case .bullets(let items):
            VStack(alignment: .leading, spacing: size * 0.34) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    marker(Text("•").font(.system(size: size)), item)
                }
            }

        case .numbered(let items):
            VStack(alignment: .leading, spacing: size * 0.34) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    marker(
                        Text("\(index + 1).")
                            .font(.system(size: size).monospacedDigit())
                            .foregroundStyle(.secondary),
                        item
                    )
                }
            }

        case .quote(let text):
            HStack(alignment: .top, spacing: size * 0.5) {
                Rectangle()
                    .fill(.tertiary)
                    .frame(width: 3)
                Text(markdown: text)
                    .font(.system(size: size).italic())
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case .code(_, let text):
            ScrollView(.horizontal) {
                Text(text)
                    .font(.system(size: size * 0.72, design: .monospaced))
                    .padding(size * 0.4)
            }
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    /// A list row: the marker stays put while the text wraps beside it.
    private func marker(_ symbol: Text, _ item: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.45) {
            symbol
            Text(markdown: item)
                .font(.system(size: size))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func headingScale(_ level: Int) -> Double {
        switch level {
        case 1: return 1.5
        case 2: return 1.3
        case 3: return 1.15
        default: return 1.05
        }
    }
}
