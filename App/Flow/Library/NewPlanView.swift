import SwiftUI
import FlowCore
import AppKit

/// Asks Claude for a new plan, without leaving Flow.
///
/// This is what lets Flow be used to plan changes to itself: describe the
/// change, pick the project, and the finished plan appears in the library and
/// opens in the presenter.
struct NewPlanView: View {

    @Environment(ClaudeSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    /// Remembered so the common case — planning the same project again — is
    /// two clicks.
    @AppStorage("newPlan.projectPath") private var projectPath = ""
    @AppStorage("newPlan.recentProjects") private var recentsRaw = ""

    @State private var request = ""
    @State private var sent = false
    @FocusState private var focused: Bool

    private var recents: [String] {
        recentsRaw.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    private var canSend: Bool {
        !request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !projectPath.isEmpty
            && !session.isRunning
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            projectRow
            editor
            if sent { AgentActivityView() }
            Divider()
            buttons
        }
        .padding(20)
        .frame(width: 560)
        .onAppear {
            if projectPath.isEmpty { projectPath = recents.first ?? "" }
            focused = true
        }
        // The plan lands on disk, the watcher notices, and the presenter opens.
        .onChange(of: session.state) { _, state in
            if sent, state == .idle { dismiss() }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("New Plan").font(.title2.weight(.semibold))
            Text("Describe the change. Claude reads the project, writes the plan, and presents it here.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var projectRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "folder")
                .foregroundStyle(.secondary)
            if recents.isEmpty {
                Text(projectPath.isEmpty ? "No project chosen" : projectPath)
                    .font(.callout)
                    .foregroundStyle(projectPath.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.head)
            } else {
                Picker("", selection: $projectPath) {
                    ForEach(recents, id: \.self) { path in
                        Text((path as NSString).lastPathComponent).tag(path)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 260)
            }
            Button("Choose…", action: chooseProject)
                .controlSize(.small)
            Spacer()
        }
        .help(projectPath)
    }

    private var editor: some View {
        TextEditor(text: $request)
            .font(.body)
            .frame(minHeight: 120)
            .focused($focused)
            .disabled(sent)
            .overlay(alignment: .topLeading) {
                if request.isEmpty {
                    Text("What should change, and why?")
                        .foregroundStyle(.tertiary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityLabel("What to plan")
    }

    private var buttons: some View {
        HStack {
            if case .failed = session.state {
                Button("Try Again") { create() }
            }
            Spacer()
            Button("Cancel", role: .cancel) {
                if session.isRunning { session.stop() }
                dismiss()
            }
            .keyboardShortcut(.escape, modifiers: [])

            Button(sent ? "Working…" : "Create Plan") { create() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canSend)
        }
    }

    // MARK: Actions

    private func create() {
        guard canSend else { return }
        remember(projectPath)
        sent = true
        session.createPlan(
            request: request.trimmingCharacters(in: .whitespacesAndNewlines),
            projectPath: projectPath
        )
    }

    private func chooseProject() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose Project"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        projectPath = url.path
        remember(url.path)
    }

    /// Most recent first, capped, no duplicates.
    private func remember(_ path: String) {
        var list = recents.filter { $0 != path }
        list.insert(path, at: 0)
        recentsRaw = list.prefix(6).joined(separator: "\n")
    }
}
