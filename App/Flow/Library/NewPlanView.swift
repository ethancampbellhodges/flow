import SwiftUI
import FlowCore
import AppKit

/// Asks Claude for a new plan, or for an explanation, without leaving Flow.
///
/// This is what lets Flow be used to plan changes to itself: describe the
/// change, pick the project, and the finished plan appears in the library and
/// opens in the presenter. Explain mode asks the same session a question about
/// the code instead.
struct NewPlanView: View {

    @Environment(ClaudeSession.self) private var session
    @Environment(PlanLibrary.self) private var library
    @Environment(AgentSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    /// Remembered so the common case — planning the same project again — is
    /// two clicks.
    @AppStorage("newPlan.projectPath") private var projectPath = ""
    @AppStorage("newPlan.recentProjects") private var recentsRaw = ""

    /// Remembered too, since a person tends to do several of one kind.
    @AppStorage("newPlan.kind") private var kindRaw = PlanKind.change.rawValue

    @State private var request = ""
    @State private var images: [URL] = []
    @FocusState private var focused: Bool

    private var kind: PlanKind { PlanKind(rawValue: kindRaw) ?? .change }
    private var explaining: Bool { kind == .explanation }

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
            modeRow
            projectRow
            editor
            // A picture is evidence. Claude reads each one before it plans.
            ImageWell(urls: $images)
            Divider()
            buttons
        }
        .padding(20)
        .frame(width: 560)
        .onAppear {
            if projectPath.isEmpty { projectPath = recents.first ?? "" }
            focused = true
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(explaining ? "New Explanation" : "New Plan").font(.title2.weight(.semibold))
            Text(explaining
                 ? "Ask a question. Claude reads the project and writes the explanation. This box closes at once."
                 : "Describe the change. Claude reads the project and writes the plan. This box closes at once.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    /// Plan a change, or explain what is already there.
    private var modeRow: some View {
        Picker("", selection: $kindRaw) {
            Text("Plan a change").tag(PlanKind.change.rawValue)
            Text("Explain the code").tag(PlanKind.explanation.rawValue)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityLabel("What to make")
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
            modelPicker
        }
        .help(projectPath)
    }

    /// The model Claude plans with. The choice is the same setting as in
    /// Settings, so it stays for the next plan.
    private var modelPicker: some View {
        @Bindable var settings = settings
        return Picker("Model", selection: $settings.model) {
            ForEach(AgentSettings.models, id: \.alias) { model in
                Text(model.name).tag(model.alias)
            }
        }
        .labelsHidden()
        .fixedSize()
        .help("The model Claude uses to write this plan")
        .accessibilityLabel("Model")
    }

    private var editor: some View {
        PromptEditor(
            text: $request,
            placeholder: explaining ? "What do you want explained?" : "What should change, and why?",
            minHeight: 120
        )
        .focused($focused)
        .accessibilityLabel("What to plan")
    }

    private var buttons: some View {
        HStack {
            Text("The main screen shows the work.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.escape, modifiers: [])

            Button(explaining ? "Explain" : "Create Plan") { create() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canSend)
        }
    }

    // MARK: Actions

    /// Sends the request and leaves. The plan does not exist yet, so there is
    /// nothing here to wait for; DraftingView takes over on the main screen.
    private func create() {
        guard canSend else { return }
        remember(projectPath)
        let text = request.trimmingCharacters(in: .whitespacesAndNewlines)
        // The plan has no folder yet, so the pictures wait under the Flow root.
        let store = AttachmentStore(paths: library.paths)
        store.clearStaging()
        let staged = (try? store.stage(images)) ?? []
        let paths = staged.map(\.path)
        if explaining {
            session.explain(request: text, projectPath: projectPath, imagePaths: paths)
        } else {
            session.createPlan(request: text, projectPath: projectPath, imagePaths: paths)
        }
        dismiss()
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
