import SwiftUI
import FlowCore

/// Renders one slide. Bullets appear one item per advance; everything else
/// appears at once.
struct SlideView: View {

    let slide: Slide
    let revealIndex: Int
    let comments: [Comment]
    let onCommentOnMermaidNode: (String, String) -> Void
    let onCommentOnBullet: (Int, String) -> Void
    /// The listener's choice on a quiz slide.
    var quizChoice: Int? = nil
    var onAnswer: (Int) -> Void = { _ in }
    var onRevisit: (String) -> Void = { _ in }
    /// On a diagram slide, what it adds to the diagram before it.
    var diagramChange: MermaidSource.DiagramChange? = nil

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

    /// The question sits above the title, smaller and in secondary, so the
    /// reader sees what the slide answers before the answer.
    private var title: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let question = slide.question, !question.isEmpty {
                Text(question)
                    .font(.system(size: baseFontSize * 0.55, weight: .medium))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(slide.title)
                    .font(.system(size: baseFontSize * (slide.kind == .title ? 1.5 : 1.0), weight: .semibold))
                if !comments.isEmpty {
                    CommentBadge(count: comments.count)
                }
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
                    steps: slide.diagramSteps ?? [],
                    revealIndex: revealIndex,
                    // The diagram text used to sit at a fixed 16px while the
                    // rest of the slide scaled. Now it scales with it.
                    fontSize: baseFontSize * 0.38,
                    change: diagramChange,
                    onNodeClick: onCommentOnMermaidNode
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Color alone does not say what the mark means.
                if let diagramChange, !diagramChange.isEmpty {
                    Label("Green marks what this diagram adds.", systemImage: "plus.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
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

        case .quiz:
            QuizView(
                slide: slide,
                revealIndex: revealIndex,
                choice: quizChoice,
                onAnswer: onAnswer,
                onRevisit: onRevisit
            )
        }
    }

    /// Every item holds its place from the start. Hiding an item instead of
    /// dropping it keeps the block from growing downward and moving the text a
    /// person is reading.
    private var bullets: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array((slide.bullets ?? []).enumerated()), id: \.offset) { index, bullet in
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
                .modifier(Reveal(index: index, revealIndex: revealIndex, offset: reduceMotion ? 0 : 8))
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

/// Shows where the voice is. The current item is bright, the ones already
/// spoken are dim, and the ones still to come hold their space but stay
/// invisible.
private struct Reveal: ViewModifier {
    let index: Int
    let revealIndex: Int
    /// How far an item rises as it appears. Zero when Reduce Motion is on.
    let offset: CGFloat

    private var opacity: Double {
        if index > revealIndex { return 0 }
        return index == revealIndex ? 1 : 0.45
    }

    func body(content: Content) -> some View {
        content
            .opacity(opacity)
            .offset(y: index > revealIndex ? offset : 0)
            // An invisible item must not take clicks or a VoiceOver stop.
            .allowsHitTesting(index <= revealIndex)
            .accessibilityHidden(index > revealIndex)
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
