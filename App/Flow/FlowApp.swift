import SwiftUI
import FlowCore

@main
struct FlowApp: App {

    @State private var library = PlanLibrary()
    @State private var narrator = Narrator()
    @State private var session = ClaudeSession()
    @State private var settings = AgentSettings.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(narrator)
                .environment(session)
                .environment(settings)
                .task {
                    // The app is usable on the system voice while this runs.
                    await narrator.prepareEngine()
                }
        }
        .defaultSize(width: 1180, height: 760)
        .commands { PresenterCommands() }

        Settings {
            SettingsView()
                .environment(narrator)
                .environment(settings)
        }
    }
}

/// Menu items that mirror the presenter's keyboard shortcuts, so every action
/// is discoverable and reachable without a pointer.
///
/// Next and Previous are not here. macOS gives a key to a menu shortcut before
/// any view sees it, so an unmodified arrow in the menu stopped the presenter
/// from ever receiving one.
struct PresenterCommands: Commands {
    var body: some Commands {
        CommandMenu("Present") {
            Button("Add Comment") {}.keyboardShortcut("m", modifiers: [.command, .shift])
            Button("Show Comments") {}.keyboardShortcut("c", modifiers: [.command, .shift])
        }
    }
}

struct RootView: View {
    @Environment(PlanLibrary.self) private var library
    @Environment(Narrator.self) private var narrator
    @Environment(ClaudeSession.self) private var session

    @State private var presenting: Plan?

    var body: some View {
        LibraryView(onPresent: { presenting = $0 })
            .fullScreenPresenter(plan: $presenting)
            // `present_plan` asked for a plan to open.
            .onChange(of: library.planToPresent) { _, plan in
                guard let plan else { return }
                // The plan asked for in the sheet has landed. Its pictures move
                // from the staging directory into the plan's own folder.
                if session.draft != nil {
                    library.adoptStagedImages(into: plan.id)
                    session.clearDraft()
                }
                presenting = plan
                library.planToPresent = nil
            }
            .onChange(of: presenting) { _, plan in
                if plan == nil {
                    narrator.stop()
                    narrator.clearCache()
                }
            }
    }
}

private extension View {
    /// The presenter takes the whole window rather than a sheet, so a slide is
    /// not boxed inside a smaller card.
    func fullScreenPresenter(plan: Binding<Plan?>) -> some View {
        overlay {
            if let value = plan.wrappedValue {
                PresenterView(plan: value, onClose: { plan.wrappedValue = nil })
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: plan.wrappedValue)
    }
}
