import SwiftUI
import FlowCore

struct LibraryView: View {

    let onPresent: (Plan) -> Void

    @Environment(PlanLibrary.self) private var library
    @State private var selection: UUID?
    @State private var search = ""
    @State private var creating = false

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 240, ideal: 280)
        } detail: {
            if let selection, let plan = library.plan(id: selection) {
                PlanDetailView(plan: plan, onPresent: { onPresent(plan) })
                    .id(plan.id)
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
        }
        .sheet(isPresented: $creating) { NewPlanView() }
        // ⌘N from anywhere in the library.
        .background {
            Button("") { creating = true }
                .keyboardShortcut("n", modifiers: .command)
                .opacity(0)
        }
    }

    private var sidebar: some View {
        List(selection: $selection) {
            if search.isEmpty {
                ForEach(library.groupedByProject, id: \.project) { group in
                    Section(group.project) {
                        ForEach(group.plans) { plan in
                            PlanRow(plan: plan, openComments: library.openCount(for: plan.id))
                                .tag(plan.id)
                        }
                    }
                }
            } else {
                ForEach(library.search(search)) { plan in
                    PlanRow(plan: plan, openComments: library.openCount(for: plan.id))
                        .tag(plan.id)
                }
            }
        }
        .listStyle(.sidebar)
        .contextMenu(forSelectionType: UUID.self) { ids in
            if let id = ids.first, let plan = library.plan(id: id) {
                Button("Present") { onPresent(plan) }
                Button("Delete", role: .destructive) { library.delete(plan) }
            }
        }
    }
}

struct PlanRow: View {
    let plan: Plan
    let openComments: Int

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
            }
            HStack(spacing: 6) {
                Text(plan.updatedAt, format: .relative(presentation: .named))
                Text("·")
                Text("\(plan.slides.count) slides")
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
        label += "\(plan.title), \(plan.slides.count) slides, version \(plan.version)"
        if openComments > 0 {
            label += ", \(openComments) open comment\(openComments == 1 ? "" : "s")"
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
