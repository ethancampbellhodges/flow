import SwiftUI
import FlowCore

/// Renders one slide. Bullets and file lists appear one item per advance;
/// everything else appears at once.
struct SlideView: View {

    let slide: Slide
    let revealIndex: Int
    let comments: [Comment]
    let onCommentOnMermaidNode: (String, String) -> Void
    let onCommentOnBullet: (Int, String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("presenter.baseFontSize") private var baseFontSize: Double = 34

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            title
            content
        }
        .frame(maxWidth: 980, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Slide: \(slide.title)")
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(slide.title)
                .font(.system(size: baseFontSize * (slide.kind == .title ? 1.5 : 1.0), weight: .semibold))
            if !comments.isEmpty {
                CommentBadge(count: comments.count)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch slide.kind {
        case .title, .prose:
            if let body = slide.body {
                // Scrolls rather than overflowing: a prose slide can carry
                // several paragraphs, and they must all be reachable.
                ScrollView(.vertical) {
                    MarkdownView(markdown: body, size: baseFontSize * 0.55)
                        .foregroundStyle(slide.kind == .title ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
            }

        case .bullets:
            bullets

        case .diagram:
            if let source = slide.mermaid {
                MermaidView(
                    source: source,
                    commentedNodeIDs: commentedNodeIDs,
                    onNodeClick: onCommentOnMermaidNode
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

        case .code:
            if let code = slide.code {
                ScrollView([.horizontal, .vertical]) {
                    Text(code.text)
                        .font(.system(size: baseFontSize * 0.42, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(16)
                }
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
            }

        case .files:
            files
        }
    }

    private var bullets: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array((slide.bullets ?? []).enumerated()), id: \.offset) { index, bullet in
                if index <= revealIndex {
                    HStack(alignment: .top, spacing: 12) {
                        Circle()
                            .fill(.tertiary)
                            .frame(width: 8, height: 8)
                            .padding(.top, baseFontSize * 0.28)
                        Text(markdown: bullet)
                            .font(.system(size: baseFontSize * 0.62))
                            .textSelection(.enabled)
                        if commentCount(forBullet: index) > 0 {
                            CommentBadge(count: commentCount(forBullet: index))
                        }
                        Spacer(minLength: 0)
                        // Keyboard users reach this through ⌘⇧M; the button is
                        // for pointer users and stays out of the way.
                        Button {
                            onCommentOnBullet(index, bullet)
                        } label: {
                            Image(systemName: "bubble.left")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.tertiary)
                        .help("Comment on this point")
                        .accessibilityLabel("Comment on point \(index + 1)")
                    }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)))
                }
            }
        }
    }

    private var files: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array((slide.files ?? []).enumerated()), id: \.offset) { index, path in
                if index <= revealIndex {
                    HStack(spacing: 10) {
                        Image(systemName: "doc.text").foregroundStyle(.secondary)
                        Text(path)
                            .font(.system(size: baseFontSize * 0.44, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)))
                }
            }
        }
    }

    private var commentedNodeIDs: [String] {
        comments.compactMap { comment in
            if case .mermaidNode(let id, _) = comment.anchor { return id }
            return nil
        }
    }

    private func commentCount(forBullet index: Int) -> Int {
        comments.filter { comment in
            if case .bullet(let bulletIndex, _) = comment.anchor { return bulletIndex == index }
            return false
        }.count
    }
}

struct CommentBadge: View {
    let count: Int

    var body: some View {
        Label("\(count)", systemImage: "bubble.left.fill")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.orange.opacity(0.2), in: Capsule())
            .foregroundStyle(.orange)
            .accessibilityLabel("\(count) comment\(count == 1 ? "" : "s")")
    }
}

extension Text {
    /// Renders inline Markdown, falling back to the raw string when it does not
    /// parse — a slide must never render blank because of a stray bracket.
    init(markdown: String) {
        if let attributed = try? AttributedString(
            markdown: markdown,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            self.init(attributed)
        } else {
            self.init(markdown)
        }
    }
}
