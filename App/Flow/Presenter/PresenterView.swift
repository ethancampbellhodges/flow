import SwiftUI
import FlowCore

/// One slide at a time, revealed step by step, spoken aloud, and open to
/// comments.
struct PresenterView: View {

    let plan: Plan
    let onClose: () -> Void

    @Environment(PlanLibrary.self) private var library
    @Environment(Narrator.self) private var narrator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var slideIndex = 0
    @State private var revealIndex = 0
    @State private var showComments = false
    @State private var pendingComment: PendingComment?
    @State private var autoAdvance = false

    private var slide: Slide { plan.slides[min(slideIndex, plan.slides.count - 1)] }
    private var nextSlide: Slide? {
        slideIndex + 1 < plan.slides.count ? plan.slides[slideIndex + 1] : nil
    }
    private var changes: [UUID: SlideChange] { library.changes(in: plan) }

    var body: some View {
        HStack(spacing: 0) {
            stage
            if showComments {
                Divider()
                CommentSidebar(
                    plan: plan,
                    onJump: { jump(toSlideWith: $0) }
                )
                .frame(width: 300)
                .transition(.move(edge: .trailing))
            }
        }
        .background(.background)
        .toolbar(.hidden, for: .windowToolbar)
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(action: handle)
        .onAppear {
            narrator.pruneCache(for: plan)
            speakCurrent()
        }
        .onChange(of: slideIndex) { speakCurrent() }
        .sheet(item: $pendingComment) { pending in
            CommentComposer(pending: pending) { text in
                library.addComment(pending.makeComment(text: text, plan: plan))
                pendingComment = nil
            } onCancel: {
                pendingComment = nil
            }
        }
        .onChange(of: narrator.isSpeaking) { wasSpeaking, isSpeaking in
            // Auto-advance only when narration actually finished.
            if autoAdvance, wasSpeaking, !isSpeaking { advance() }
        }
    }

    // MARK: Stage

    private var stage: some View {
        VStack(spacing: 0) {
            topBar
            Spacer(minLength: 0)
            SlideView(
                slide: slide,
                revealIndex: revealIndex,
                comments: library.comments(forSlide: slide.id, in: plan.id),
                onCommentOnMermaidNode: { id, label in
                    pendingComment = PendingComment(
                        slide: slide,
                        anchor: .mermaidNode(id: id, label: label)
                    )
                },
                onCommentOnBullet: { index, quote in
                    pendingComment = PendingComment(
                        slide: slide,
                        anchor: .bullet(index: index, quote: quote)
                    )
                }
            )
            .id(slide.id)
            .transition(reduceMotion ? .opacity : .asymmetric(
                insertion: .opacity.combined(with: .offset(y: 12)),
                removal: .opacity
            ))
            .padding(.horizontal, 64)
            Spacer(minLength: 0)
            progressBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: slideIndex)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: revealIndex)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button("Close", systemImage: "xmark", action: onClose)
                .labelStyle(.iconOnly)
                .help("Close the presenter (Esc)")

            Text(plan.title).font(.headline).lineLimit(1)
            ChangeBadge(change: changes[slide.id])

            Spacer()

            Button {
                pendingComment = PendingComment(slide: slide, anchor: .slide)
            } label: {
                Label("Comment", systemImage: "bubble.left")
            }
            .help("Comment on this slide (⌘⇧M)")

            Button {
                narrator.toggle()
            } label: {
                Label("Speech", systemImage: narrator.enabled ? "speaker.wave.2.fill" : "speaker.slash")
            }
            .help(narrator.enabled ? "Turn speech off (S)" : "Turn speech on (S)")

            Toggle("Auto", isOn: $autoAdvance)
                .toggleStyle(.switch)
                .help("Advance when the narration ends (A)")

            Button {
                withAnimation { showComments.toggle() }
            } label: {
                Label("Comments", systemImage: "sidebar.right")
            }
            .help("Show comments (⌘⇧C)")
            .badge(library.comments(for: plan.id).filter { $0.status != .resolved }.count)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var progressBar: some View {
        VStack(spacing: 6) {
            if let status = narrator.status {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 3) {
                ForEach(Array(plan.slides.enumerated()), id: \.element.id) { index, item in
                    Capsule()
                        .fill(fill(for: index, slide: item))
                        .frame(height: 4)
                        .onTapGesture { go(to: index) }
                        .accessibilityLabel("Slide \(index + 1): \(item.title)")
                }
            }
            Text("\(slideIndex + 1) of \(plan.slides.count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
    }

    private func fill(for index: Int, slide item: Slide) -> Color {
        if index == slideIndex { return .accentColor }
        switch changes[item.id] {
        case .new: return .green.opacity(0.55)
        case .changed: return .orange.opacity(0.55)
        default: return index < slideIndex ? .secondary.opacity(0.6) : .secondary.opacity(0.22)
        }
    }

    // MARK: Navigation

    private func handle(_ press: KeyPress) -> KeyPress.Result {
        switch press.key {
        case .rightArrow, .space:
            advance(); return .handled
        case .leftArrow:
            retreat(); return .handled
        case .downArrow:
            go(to: slideIndex + 1); return .handled
        case .upArrow:
            go(to: slideIndex - 1); return .handled
        case .escape:
            onClose(); return .handled
        default:
            break
        }
        switch press.characters.lowercased() {
        case "s":
            narrator.toggle(); return .handled
        case "a":
            autoAdvance.toggle(); return .handled
        case "m" where press.modifiers.contains(.command) && press.modifiers.contains(.shift):
            pendingComment = PendingComment(slide: slide, anchor: .slide); return .handled
        case "c" where press.modifiers.contains(.command) && press.modifiers.contains(.shift):
            withAnimation { showComments.toggle() }; return .handled
        case let digits where digits.count == 1 && digits.first!.isNumber:
            if let number = Int(digits), number >= 1, number <= plan.slides.count {
                go(to: number - 1)
                return .handled
            }
        default:
            break
        }
        return .ignored
    }

    /// Steps through a slide's reveals first, then moves to the next slide.
    private func advance() {
        if revealIndex + 1 < slide.revealCount {
            revealIndex += 1
        } else {
            go(to: slideIndex + 1)
        }
    }

    private func retreat() {
        if revealIndex > 0 {
            revealIndex -= 1
        } else if slideIndex > 0 {
            slideIndex -= 1
            revealIndex = plan.slides[slideIndex].revealCount - 1
        }
    }

    private func go(to index: Int) {
        guard index >= 0, index < plan.slides.count else { return }
        slideIndex = index
        revealIndex = 0
    }

    private func jump(toSlideWith id: UUID) {
        guard let index = plan.slides.firstIndex(where: { $0.id == id }) else { return }
        go(to: index)
    }

    private func speakCurrent() {
        narrator.speak(slide: slide, next: nextSlide, planID: plan.id)
    }
}

/// A comment the user started but has not written yet.
struct PendingComment: Identifiable {
    let id = UUID()
    let slide: Slide
    let anchor: CommentAnchor

    func makeComment(text: String, plan: Plan) -> Comment {
        Comment(
            planID: plan.id,
            planVersion: plan.version,
            slideID: slide.id,
            slideTitle: slide.title,
            anchor: anchor,
            text: text
        )
    }
}
