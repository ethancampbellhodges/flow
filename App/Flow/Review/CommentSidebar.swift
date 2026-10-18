import SwiftUI
import FlowCore

/// Every comment on the plan, grouped by state. Orphaned comments get their
/// own section rather than being hidden, because the user still wrote them.
struct CommentSidebar: View {

    let plan: Plan
    let onJump: (UUID) -> Void

    @Environment(PlanLibrary.self) private var library
    @Environment(ClaudeSession.self) private var session

    private var comments: [Comment] { library.comments(for: plan.id) }

    var body: some View {
        VStack(spacing: 0) {
            List {
                section("Waiting for Claude", comments.filter { $0.status == .open })
                section("Text no longer in the plan", comments.filter { $0.status == .orphaned })
                section("Answered", comments.filter { $0.status == .addressed })
                section("Done", comments.filter { $0.status == .resolved })
            }
            .listStyle(.inset)

            Divider()
            footer
        }
        .accessibilityLabel("Comments")
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [Comment]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { comment in
                    Button {
                        onJump(comment.slideID)
                    } label: {
                        CommentCard(comment: comment)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Delete", role: .destructive) { library.deleteComment(comment) }
                    }
                }
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if session.isWorking(on: plan.id), case .working(let what) = session.state {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(what).font(.caption).foregroundStyle(.secondary)
                }
            }
            let open = library.openCount(for: plan.id)
            Button {
                session.revise(plan: plan, openComments: open)
            } label: {
                let noun = plan.purpose == .explanation ? "question" : "comment"
                Label("Send \(open) \(noun)\(open == 1 ? "" : "s") to Claude",
                      systemImage: plan.purpose == .explanation
                          ? "questionmark.bubble" : "arrow.triangle.2.circlepath")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(open == 0 || session.isRunning)
        }
        .padding(12)
    }
}
