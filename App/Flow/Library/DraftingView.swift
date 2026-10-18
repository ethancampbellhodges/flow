import SwiftUI
import FlowCore

/// Shows the plan Claude is writing right now, on the main screen.
///
/// The New Plan sheet used to hold this. A sheet blocks the window, so a
/// person who asked for a plan could do nothing else until it arrived. The
/// sheet now closes at once, and the work appears here instead.
struct DraftingView: View {

    let draft: ClaudeSession.Draft

    @Environment(ClaudeSession.self) private var session

    private var explaining: Bool { draft.kind == .explanation }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                request
                if !draft.imagePaths.isEmpty { images }
                if session.isWorking(onDraft: draft.id) {
                    AgentActivityView()
                }
                buttons
            }
            .padding(24)
            .frame(maxWidth: 900, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
        .navigationTitle(explaining ? "New Explanation" : "New Plan")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(explaining ? "Writing the explanation" : "Writing the plan")
                .font(.largeTitle.weight(.semibold))
            Text(explaining
                 ? "Claude reads the project and writes the explanation. It opens here when it is ready."
                 : "Claude reads the project and writes the plan. It opens here when it is ready.")
                .font(.title3)
                .foregroundStyle(.secondary)
            Label((draft.projectPath as NSString).lastPathComponent, systemImage: "folder")
                .font(.callout)
                .foregroundStyle(.secondary)
                .help(draft.projectPath)
        }
    }

    private var request: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("What you asked for")
                .font(.headline)
            Text(draft.request)
                .font(.body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private var images: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(draft.imagePaths.count) image\(draft.imagePaths.count == 1 ? "" : "s") attached")
                .font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(draft.imagePaths, id: \.self) { path in
                        ImageThumbnail(url: URL(fileURLWithPath: path), height: 96)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        if case .failed = session.state {
            HStack {
                Button("Discard") { session.clearDraft() }
                Spacer()
            }
        }
    }
}
