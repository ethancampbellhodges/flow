import SwiftUI
import FlowCore

struct LibraryView: View {

    let onPresent: (Plan) -> Void

    @Environment(PlanLibrary.self) private var library
    @Environment(ClaudeSession.self) private var session
    /// A set, so the context menu can act on many plans. The detail column
    /// shows a plan only when exactly one is selected.
    @State private var selection: Set<UUID> = []
    @State private var search = ""
    @State private var creating = false
    @State private var archiveOpen = false

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 240, ideal: 280)
        } detail: {
            if selection.count == 1, let id = selection.first, let plan = library.plan(id: id) {
                PlanDetailView(plan: plan, onPresent: { onPresent(plan) })
                    .id(plan.id)
            } else if let draft = session.draft {
                // The New Plan sheet has closed. The work shows here instead.
                DraftingView(draft: draft)
                    .id(draft.id)
            } else {
                EmptyLibraryView(hasPlans: !library.plans.isEmpty)
            }
        }
        .searchable(text: $search, placement: .sidebar, prompt: "Search plans")
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button("New Plan", systemImage: "plus") { creating = true }
                    .help("Ask Claude for a new plan (⌘N)")
            }
            ToolbarItem(placement: .navigation) {
                archiveOldButton
            }
        }
        .sheet(isPresented: $creating) { NewPlanView() }
        // A new draft takes the detail column, so the work is what you see.
        .onChange(of: session.draft?.id) { _, id in
            if id != nil { selection = [] }
        }
        // ⌘N from anywhere in the library.
        .background {
            Button("") { creating = true }
                .keyboardShortcut("n", modifiers: .command)
                .opacity(0)
        }
    }

    /// True when the last run ended in a failure. The row that owns the job
    /// shows it, so a user on another screen still sees the error.
    private var failed: Bool {
        if case .failed = session.state { return true }
        return false
    }

    /// True when this row must show the session. A finished run keeps its job,
    /// so the row also asks whether the session still runs or has failed.
    private func showsActivity(for plan: Plan) -> Bool {
        session.isWorking(on: plan.id) && (session.isRunning || failed)
    }

    private var sidebar: some View {
        List(selection: $selection) {
            if search.isEmpty {
                ForEach(library.groupedByProject, id: \.project) { group in
                    Section(group.project) {
                        ForEach(group.plans) { plan in
                            PlanRow(
                                plan: plan,
                                openComments: library.openCount(for: plan.id),
                                working: showsActivity(for: plan),
                                failed: failed
                            )
                            .tag(plan.id)
                        }
                    }
                }
                archivedSection
            } else {
                ForEach(library.search(search)) { plan in
                    PlanRow(
                        plan: plan,
                        openComments: library.openCount(for: plan.id),
                        working: showsActivity(for: plan),
                        failed: failed
                    )
                    .tag(plan.id)
                }
            }
        }
        .listStyle(.sidebar)
        .contextMenu(forSelectionType: UUID.self) { ids in
            let chosen = ids.compactMap { library.plan(id: $0) }
            if chosen.count == 1, let plan = chosen.first {
                Button("Present") { onPresent(plan) }
                if library.isArchived(plan) {
                    Button("Unarchive") { library.setArchived(false, plan: plan) }
                } else {
                    Button("Archive") { library.setArchived(true, plan: plan) }
                }
                Button("Delete", role: .destructive) { library.delete(plan) }
            } else if chosen.count > 1 {
                let active = chosen.filter { !library.isArchived($0) }
                let archived = chosen.filter { library.isArchived($0) }
                if !active.isEmpty {
                    Button("Archive \(active.count) Plans") { library.setArchived(true, plans: active) }
                }
                if !archived.isEmpty {
                    Button("Unarchive \(archived.count) Plans") { library.setArchived(false, plans: archived) }
                }
            }
        }
    }

    /// Archives every plan nobody changed for thirty days. A plan with a
    /// comment that still waits for work stays in the sidebar.
    private var archiveOldButton: some View {
        let count = library.oldPlans().count
        return Button("Archive Old Plans", systemImage: "archivebox") {
            library.archiveOldPlans()
        }
        .disabled(count == 0)
        .help(count == 0
            ? "No plan is older than 30 days without open comments"
            : "Archive \(count) plan\(count == 1 ? "" : "s") nobody changed for 30 days. Plans with open comments stay.")
    }

    /// Old plans, out of the way but not gone. The section appears only when
    /// something is in it, and it starts closed.
    @ViewBuilder
    private var archivedSection: some View {
        if !library.archivedPlans.isEmpty {
            Section(isExpanded: $archiveOpen) {
                ForEach(library.archivedPlans) { plan in
                    PlanRow(
                        plan: plan,
                        openComments: library.openCount(for: plan.id),
                        working: showsActivity(for: plan),
                        failed: failed
                    )
                    .tag(plan.id)
                }
            } header: {
                Text("Archived (\(library.archivedPlans.count))")
            }
        }
    }
}

struct PlanRow: View {
    let plan: Plan
    let openComments: Int
    /// True when the session works on this plan right now.
    var working = false
    /// True when the session's work on this plan ended in a failure.
    var failed = false

    @Environment(Narrator.self) private var narrator
    @AppStorage("presenter.quiz") private var quizEnabled = true

    private var length: String {
        ReadingTime.label(for: plan, includingQuiz: quizEnabled, speed: Double(narrator.speed))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                if plan.purpose == .explanation {
                    Image(systemName: "lightbulb")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(plan.title)
                    .font(.body.weight(.medium))
                    .lineLimit(2)
                if working {
                    if failed {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    } else {
                        ProgressView()
                            .controlSize(.mini)
                    }
                }
            }
            HStack(spacing: 6) {
                Text(plan.updatedAt, format: .relative(presentation: .named))
                Text("·")
                Text("\(plan.slides.count) slides")
                Text("·")
                Text(length)
                if plan.version > 1 {
                    Text("·")
                    Text("v\(plan.version)")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .badge(openComments)
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        var label = plan.purpose == .explanation ? "Explanation, " : ""
        label += "\(plan.title), \(plan.slides.count) slides, \(length), version \(plan.version)"
        if openComments > 0 {
            label += ", \(openComments) open comment\(openComments == 1 ? "" : "s")"
        }
        if working {
            label += failed ? ", failed" : ", working"
        }
        return label
    }
}

struct EmptyLibraryView: View {
    let hasPlans: Bool

    var body: some View {
        ContentUnavailableView {
            Label(hasPlans ? "No plan selected" : "No plans yet", systemImage: "rectangle.on.rectangle")
        } description: {
            if hasPlans {
                Text("Pick a plan from the sidebar.")
            } else {
                Text("Press New Plan, or ask Claude Code to present one. Either way it appears here.")
            }
        }
    }
}
