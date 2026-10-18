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
    @AppStorage("presenter.autoAdvance") private var autoAdvance = true
    /// Plays the quiz slides after the last slide. Off skips them.
    @AppStorage("presenter.quiz") private var quizEnabled = true
    /// Shows two words at one spot, in step with the voice.
    @AppStorage("presenter.speedReader") private var speedReaderEnabled = true
    /// The choice the listener picked on each quiz slide.
    @State private var quizChoices: [UUID: Int] = [:]
    /// Moves past a reveal that says nothing, so auto-advance does not stall on
    /// a slide written before every step had its own line.
    @State private var silentStep: Task<Void, Never>?
    /// Holds the last spoken reveal on screen for a beat before auto-advance
    /// moves on. Without it the slide changes on the frame the voice stops.
    @State private var hold: Task<Void, Never>?
    /// The presenter only receives a key press while it holds the focus.
    @FocusState private var focused: Bool

    /// The slides this walk shows. Every reader of the plan's slides reads
    /// this instead, so the Quiz toggle reaches the bar, the keys and the
    /// readout alike.
    private var slides: [Slide] {
        let shown = plan.slides(includingQuiz: quizEnabled)
        // A plan made only of quiz slides still shows them.
        return shown.isEmpty ? plan.slides : shown
    }

    private var slide: Slide { slides[min(slideIndex, slides.count - 1)] }

    /// True while a quiz question waits for the listener. Auto-advance must
    /// not show the answer before the listener picks a choice.
    private var awaitingAnswer: Bool {
        slide.kind == .quiz && revealIndex == 0 && quizChoices[slide.id] == nil
    }

    /// The reveal that follows the current one: the next step of this slide, or
    /// the first step of the next slide. The narrator synthesises it early.
    private var nextStep: (slide: Slide, step: Int)? {
        if revealIndex + 1 < slide.revealCount { return (slide, revealIndex + 1) }
        guard slideIndex + 1 < slides.count else { return nil }
        return (slides[slideIndex + 1], 0)
    }
    private var changes: [UUID: SlideChange] { library.changes(in: plan) }

    /// What this diagram adds to the diagram slide before it: the flow after
    /// the change, against the flow today.
    ///
    /// Only a change plan has a today and an after. Two diagrams with no actor
    /// in common show two subjects, not one change, so they get no marks.
    private var diagramChange: MermaidSource.DiagramChange? {
        guard plan.purpose == .change, slide.kind == .diagram, let after = slide.mermaid,
              let index = plan.slides.firstIndex(where: { $0.id == slide.id }),
              let before = plan.slides[..<index].last(where: { $0.kind == .diagram })?.mermaid
        else { return nil }
        let shared = Set(MermaidSource.participants(in: before))
            .intersection(MermaidSource.participants(in: after))
        guard !shared.isEmpty else { return nil }
        return MermaidSource.change(from: before, to: after)
    }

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
        .focused($focused)
        .onKeyPress(action: handle)
        .onAppear {
            focused = true
            narrator.pruneCache(for: plan)
            speakCurrent()
        }
        // Every reveal speaks its own line, so the voice never runs ahead of
        // the screen.
        .onChange(of: slideIndex) { speakCurrent() }
        .onChange(of: revealIndex) { speakCurrent() }
        // Turning the quiz off on a quiz slide leaves the index past the end.
        .onChange(of: quizEnabled) {
            if slideIndex >= slides.count { go(to: slides.count - 1) }
        }
        .sheet(item: $pendingComment) { pending in
            CommentComposer(pending: pending) { text, images in
                library.addComment(pending.makeComment(text: text, plan: plan), images: images)
                pendingComment = nil
            } onCancel: {
                pendingComment = nil
            }
        }
        .onDisappear {
            silentStep?.cancel()
            hold?.cancel()
        }
        .onChange(of: narrator.isSpeaking) { wasSpeaking, isSpeaking in
            // Auto-advance only when narration actually finished, and give the
            // listener a gap first.
            if autoAdvance, wasSpeaking, !isSpeaking { holdThenAdvance() }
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
                },
                quizChoice: quizChoices[slide.id],
                onAnswer: { answer($0) },
                onRevisit: { revisit(title: $0) },
                diagramChange: diagramChange
            )
            .id(slide.id)
            .transition(reduceMotion ? .opacity : .asymmetric(
                insertion: .opacity.combined(with: .offset(y: 12)),
                removal: .opacity
            ))
            .padding(.horizontal, 64)
            Spacer(minLength: 0)
            if speedReaderEnabled, narrator.enabled {
                SpeedReaderView(slide: slide, step: revealIndex)
                    .frame(maxWidth: 980)
                    .padding(.horizontal, 64)
                    .padding(.bottom, 10)
            }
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

            speedMenu

            Toggle("Auto", isOn: $autoAdvance)
                .toggleStyle(.switch)
                .help("Advance when the narration ends (A)")

            Toggle("Reader", isOn: $speedReaderEnabled)
                .toggleStyle(.switch)
                .help("Show two words at one spot, in step with the voice (R)")

            if plan.slides.contains(where: { $0.kind == .quiz }) {
                Toggle("Quiz", isOn: $quizEnabled)
                    .toggleStyle(.switch)
                    .help("Ask the quiz questions after the last slide (Q)")
            }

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

    /// Speed belongs where the presentation is, not in the Settings window.
    /// The rate applies on playback, so a change is heard at once.
    private var speedMenu: some View {
        @Bindable var narrator = narrator
        return Picker("Speed", selection: $narrator.speed) {
            ForEach(Self.speeds, id: \.self) { rate in
                Text(Self.label(for: rate)).tag(rate)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .frame(width: 80)
        .help("Speak faster or slower ([ and ])")
    }

    /// The steps the menu offers, from the slowest to the fastest the narrator
    /// allows.
    static let speeds: [Float] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    static func label(for rate: Float) -> String {
        let text = rate.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(rate))
            : String(format: "%.2g", rate)
        return "\(text)x"
    }

    private var progressBar: some View {
        VStack(spacing: 6) {
            if let status = narrator.status {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 3) {
                ForEach(Array(slides.enumerated()), id: \.element.id) { index, item in
                    Capsule()
                        .fill(fill(for: index, slide: item))
                        .frame(height: 4)
                        .onTapGesture { go(to: index) }
                        .accessibilityLabel("Slide \(index + 1): \(item.title)")
                }
            }
            HStack(spacing: 6) {
                // A slide with no beat, such as a quiz slide or a slide from an
                // old plan, shows no chapter.
                if let beat = slide.beat {
                    Text(beat.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityLabel("Chapter: \(beat.label)")
                }
                Text("\(slideIndex + 1) of \(slides.count), \(timeLeft) left")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
    }

    /// The time still to come from this reveal, at the chosen speed.
    private var timeLeft: String {
        let seconds = ReadingTime.secondsLeft(
            in: slides, slide: slideIndex, step: revealIndex, speed: Double(narrator.speed)
        )
        return ReadingTime.label(seconds: seconds)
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
        // A key press beats the gap, so manual control stays instant.
        hold?.cancel()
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
        case "r":
            speedReaderEnabled.toggle(); return .handled
        case "q" where plan.slides.contains(where: { $0.kind == .quiz }):
            quizEnabled.toggle(); return .handled
        case "]":
            changeSpeed(by: 1); return .handled
        case "[":
            changeSpeed(by: -1); return .handled
        case "m" where press.modifiers.contains(.command) && press.modifiers.contains(.shift):
            pendingComment = PendingComment(slide: slide, anchor: .slide); return .handled
        case "c" where press.modifiers.contains(.command) && press.modifiers.contains(.shift):
            withAnimation { showComments.toggle() }; return .handled
        // On an open question, a digit picks a choice instead of a slide.
        case let digits where awaitingAnswer && Int(digits) != nil:
            if let number = Int(digits), number >= 1, number <= (slide.bullets?.count ?? 0) {
                answer(number - 1)
                return .handled
            }
        case let digits where digits.count == 1 && digits.first!.isNumber:
            if let number = Int(digits), number >= 1, number <= slides.count {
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
            revealIndex = slides[slideIndex].revealCount - 1
        }
    }

    /// Moves one step up or down the speed menu, so the user changes the speed
    /// without the pointer.
    private func changeSpeed(by step: Int) {
        let steps = Self.speeds
        let current = steps.enumerated()
            .min(by: { abs($0.element - narrator.speed) < abs($1.element - narrator.speed) })?
            .offset ?? 0
        let next = min(max(current + step, 0), steps.count - 1)
        narrator.speed = steps[next]
    }

    private func go(to index: Int) {
        guard index >= 0, index < slides.count else { return }
        slideIndex = index
        revealIndex = 0
    }

    private func jump(toSlideWith id: UUID) {
        guard let index = slides.firstIndex(where: { $0.id == id }) else { return }
        go(to: index)
    }

    /// Records the listener's choice and shows the answer.
    private func answer(_ choice: Int) {
        guard slide.kind == .quiz else { return }
        quizChoices[slide.id] = choice
        if revealIndex == 0 { revealIndex = 1 }
    }

    /// Goes back to the slide that taught the point of a quiz question.
    private func revisit(title: String) {
        guard let index = slides.firstIndex(where: { $0.title == title }) else { return }
        go(to: index)
    }

    private func speakCurrent() {
        silentStep?.cancel()
        hold?.cancel()
        narrator.speak(slide: slide, step: revealIndex, next: nextStep, planID: plan.id)
        guard slide.narration(atStep: revealIndex) == nil else { return }
        // Nothing to say here, so no speech ever ends and the auto-advance hook
        // never fires. Hold the reveal for a beat, then move on.
        let held = (slideIndex, revealIndex)
        silentStep = Task {
            try? await Task.sleep(for: .seconds(Self.silentStepPause))
            guard !Task.isCancelled, autoAdvance, !awaitingAnswer,
                  (slideIndex, revealIndex) == held else { return }
            advance()
        }
    }

    /// Waits a beat, then advances. The voice and the next reveal used to land
    /// on the same frame, which left the listener no gap to take the point in.
    private func holdThenAdvance() {
        let held = (slideIndex, revealIndex)
        let atSlideEnd = revealIndex + 1 >= slide.revealCount
        // A fixed gap drags at a slow speed and disappears at a fast one, so
        // the pause follows the speed the user chose.
        // ReadingTime owns the gaps, so the time readout and the real hold
        // cannot drift apart.
        let pause = (atSlideEnd ? ReadingTime.slidePause : ReadingTime.bulletPause)
            / Double(max(narrator.speed, 0.25))
        hold?.cancel()
        hold = Task {
            try? await Task.sleep(for: .seconds(pause))
            guard !Task.isCancelled, autoAdvance, !awaitingAnswer,
                  (slideIndex, revealIndex) == held else { return }
            advance()
        }
    }

    /// How long a reveal with no narration stays on screen under auto-advance.
    private static let silentStepPause = 2.5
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
