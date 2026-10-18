import SwiftUI
import FlowCore
import AppKit

struct PlanDetailView: View {

    let plan: Plan
    let onPresent: () -> Void

    @Environment(PlanLibrary.self) private var library
    @Environment(ClaudeSession.self) private var session
    @Environment(Narrator.self) private var narrator
    @AppStorage("presenter.quiz") private var quizEnabled = true
    @State private var copiedPrompt = false
    @State private var confirmingBuild = false
    @State private var status: ProjectStatus?

    private var openComments: Int { library.openCount(for: plan.id) }
    private var changes: [UUID: SlideChange] { library.changes(in: plan) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if session.isWorking(on: plan.id) {
                    AgentActivityView()
                }
                commentsSection
                slidesSection
                Divider()
                HistoryView(planID: plan.id)
            }
            .padding(24)
            .frame(maxWidth: 900, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
        .navigationTitle(plan.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Present", systemImage: "play.fill", action: onPresent)
            }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(plan.title).font(.largeTitle.weight(.semibold))
            if let summary = plan.summary {
                Text(summary).font(.title3).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                if plan.purpose == .explanation {
                    Label("Explanation", systemImage: "lightbulb")
                }
                Label("\(plan.slides.count) slides", systemImage: "rectangle.stack")
                Label(
                    ReadingTime.label(for: plan, includingQuiz: quizEnabled, speed: Double(narrator.speed)),
                    systemImage: "clock"
                )
                if plan.version > 1 {
                    Label("Version \(plan.version)", systemImage: "clock.arrow.circlepath")
                }
                if let project = plan.project {
                    Label((project as NSString).lastPathComponent, systemImage: "folder")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack {
                Button("Present", systemImage: "play.fill", action: onPresent)
                    .buttonStyle(.borderedProminent)
                reviseButton
                // An explanation describes code that exists, so there is
                // nothing to build.
                if plan.purpose == .change {
                    implementButton
                }
            }
            .padding(.top, 4)
        }
    }

    /// Sends the user's comments into Flow's own Claude session. No clipboard,
    /// no switching to the terminal.
    ///
    /// On an explanation the same loop answers questions, so the button says
    /// what it does there.
    private var reviseButton: some View {
        let explaining = plan.purpose == .explanation
        let noun = explaining ? "question" : "comment"
        let idle = explaining ? "Answer My Questions" : "Revise"
        return Button {
            session.revise(plan: plan, openComments: openComments)
        } label: {
            Label(
                openComments > 0
                    ? "\(explaining ? "Answer" : "Revise with") \(openComments) \(noun)\(openComments == 1 ? "" : "s")"
                    : idle,
                systemImage: explaining ? "questionmark.bubble" : "arrow.triangle.2.circlepath"
            )
        }
        .disabled(openComments == 0 || session.isRunning)
        .help(openComments == 0
              ? "Pin a \(noun) to a slide first."
              : "Ask Claude to \(explaining ? "answer your questions" : "revise this plan from your comments").")
    }

    /// Builds the plan in Flow itself. This is the one action that lets Flow
    /// change the user's files, so it confirms first and says what state the
    /// working tree is in.
    private var implementButton: some View {
        Button {
            status = ProjectStatus.read(at: plan.project ?? "")
            confirmingBuild = true
        } label: {
            Label("Build", systemImage: "hammer")
        }
        .disabled(plan.project == nil || session.isRunning)
        .help(plan.project.map { "Let Claude build this plan in \($0)" }
              ?? "This plan has no project directory")
        .confirmationDialog(
            "Build “\(plan.title)”?",
            isPresented: $confirmingBuild,
            titleVisibility: .visible
        ) {
            Button("Build") { session.build(plan: plan) }
            Button("Copy Prompt Instead") { copyTerminalPrompt() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("""
                Claude will edit files in \(plan.project ?? "—") and run builds and tests there.

                \(status?.summary ?? "")
                """)
        }
    }

    /// The other way to build it: hand the plan to the user's own terminal
    /// session by id.
    private func copyTerminalPrompt() {
        let prompt = """
            Read plan \(plan.id.uuidString) from Flow with get_plan, then implement it. \
            Work through the slides in order. If something in the plan turns out to be \
            wrong, say so rather than quietly doing something else.
            """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt, forType: .string)
        copiedPrompt = true
    }

    // MARK: Comments

    @ViewBuilder
    private var commentsSection: some View {
        let comments = library.comments(for: plan.id).filter { $0.status != .resolved }
        if !comments.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Comments").font(.headline)
                ForEach(comments) { comment in
                    CommentCard(comment: comment)
                }
            }
        }
    }

    // MARK: Slides

    private var slidesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Slides").font(.headline)
            ForEach(Array(plan.slides.enumerated()), id: \.element.id) { index, slide in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(index + 1)")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 22, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(slide.title).font(.body.weight(.medium))
                            ChangeBadge(change: changes[slide.id])
                        }
                        Text(slide.kind.rawValue)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    let count = library.comments(forSlide: slide.id, in: plan.id).count
                    if count > 0 {
                        Label("\(count)", systemImage: "bubble.left")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

/// Says what a revision did to a slide, so the user does not have to re-read
/// the whole plan.
struct ChangeBadge: View {
    let change: SlideChange?

    var body: some View {
        switch change {
        case .new:
            badge("New", .green)
        case .changed:
            badge("Changed", .orange)
        case .unchanged, .none:
            EmptyView()
        }
    }

    private func badge(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

struct CommentCard: View {
    let comment: Comment
    @Environment(PlanLibrary.self) private var library

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                StatusChip(status: comment.status)
                Text("\(comment.slideTitle) · \(comment.anchor.describedLocation)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            if let quote = comment.anchor.quote {
                Text("“\(quote)”")
                    .font(.callout.italic())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Text(comment.text).font(.body)

            // The pictures the user pinned with the comment.
            if let images = comment.images, !images.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(images) { image in
                            if let url = library.imageURL(image, planID: comment.planID) {
                                ImageThumbnail(url: url, height: 72)
                            }
                        }
                    }
                }
            }

            if let reply = comment.reply {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "arrow.turn.down.right").foregroundStyle(.secondary)
                    Text(reply).font(.callout).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Reopen") { library.reopen(comment) }
                    Button("Looks good") { library.resolve(comment) }
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct StatusChip: View {
    let status: CommentStatus

    var body: some View {
        Text(label)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }

    private var label: String {
        switch status {
        case .open: return "Open"
        case .addressed: return "Answered"
        case .resolved: return "Done"
        case .orphaned: return "Text gone"
        }
    }

    private var color: Color {
        switch status {
        case .open: return .orange
        case .addressed: return .blue
        case .resolved: return .green
        case .orphaned: return .red
        }
    }
}
