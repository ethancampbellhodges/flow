import Foundation
import FlowCore

/// The app's view of the plan store. It reloads whenever `flow-mcp` writes to
/// disk, which is how a plan Claude just published appears without a relaunch.
@MainActor
@Observable
final class PlanLibrary {

    private(set) var plans: [Plan] = []
    private(set) var comments: [UUID: [Comment]] = [:]

    /// Set when `present_plan` asks for a plan to open. The root view watches
    /// this and pushes the presenter.
    var planToPresent: Plan?

    let paths: FlowPaths
    private let planStore: PlanStore
    private let commentStore: CommentStore
    private let watcher: PlanWatcher
    private var lastPresentSignal: Date?

    init(paths: FlowPaths = .default) {
        self.paths = paths
        self.planStore = PlanStore(paths: paths)
        self.commentStore = CommentStore(paths: paths)
        self.watcher = PlanWatcher(paths: paths)
        reload()
        startWatching()
    }

    // MARK: Loading

    func reload() {
        planStore.refreshMarkdownIfMissing()
        plans = planStore.list()
        comments = Dictionary(uniqueKeysWithValues: plans.map { ($0.id, commentStore.load(planID: $0.id)) })
    }

    private func startWatching() {
        watcher.start { [weak self] change in
            Task { @MainActor in
                guard let self else { return }
                switch change {
                case .plans:
                    self.reload()
                case .comments:
                    self.reloadComments()
                case .presentRequested:
                    self.reload()
                    self.honourPresentSignal()
                }
            }
        }
    }

    private func reloadComments() {
        comments = Dictionary(uniqueKeysWithValues: plans.map { ($0.id, commentStore.load(planID: $0.id)) })
    }

    /// `present_plan` writes a timestamped signal file. Acting only on a newer
    /// timestamp stops a stale file re-opening the presenter at launch.
    private func honourPresentSignal() {
        guard let data = try? Data(contentsOf: paths.presentSignal),
              let signal = try? FlowJSON.decoder.decode(PresentSignal.self, from: data) else { return }
        if let last = lastPresentSignal, signal.at <= last { return }
        lastPresentSignal = signal.at
        guard let plan = plans.first(where: { $0.id == signal.planID }) else { return }
        planToPresent = plan
    }

    // MARK: Queries

    func plan(id: UUID) -> Plan? { plans.first { $0.id == id } }

    func comments(for planID: UUID) -> [Comment] { comments[planID] ?? [] }

    func comments(forSlide slideID: UUID, in planID: UUID) -> [Comment] {
        comments(for: planID).filter { $0.slideID == slideID && $0.status != .resolved }
    }

    func openCount(for planID: UUID) -> Int {
        comments(for: planID).filter { $0.status == .open }.count
    }

    /// Plans grouped by project, for the sidebar. Plans with no project fall
    /// into a final "Other" group.
    var groupedByProject: [(project: String, plans: [Plan])] {
        let groups = Dictionary(grouping: plans) { plan in
            plan.project.map { ($0 as NSString).lastPathComponent } ?? "Other"
        }
        return groups
            .map { (project: $0.key, plans: $0.value.sorted { $0.updatedAt > $1.updatedAt }) }
            .sorted { $0.project < $1.project }
    }

    func search(_ query: String) -> [Plan] {
        guard !query.isEmpty else { return plans }
        let needle = query.lowercased()
        return plans.filter { plan in
            if plan.title.lowercased().contains(needle) { return true }
            if plan.summary?.lowercased().contains(needle) == true { return true }
            return plan.slides.contains { slide in
                slide.searchableText.contains { $0.lowercased().contains(needle) }
            }
        }
    }

    // MARK: Comments

    func addComment(_ comment: Comment) {
        try? commentStore.add(comment)
        reloadComments()
    }

    func deleteComment(_ comment: Comment) {
        try? commentStore.remove(id: comment.id, planID: comment.planID)
        reloadComments()
    }

    /// Reopens a comment the user is not satisfied with, so the next revision
    /// picks it up again.
    func reopen(_ comment: Comment) {
        try? commentStore.setStatus(.open, id: comment.id, planID: comment.planID)
        reloadComments()
    }

    func resolve(_ comment: Comment) {
        try? commentStore.setStatus(.resolved, id: comment.id, planID: comment.planID)
        reloadComments()
    }

    // MARK: Versions and diffs

    func versions(of planID: UUID) -> [Plan] {
        planStore.archivedVersions(of: planID)
    }

    /// Everything that ever happened to this plan, newest first.
    func history(of planID: UUID) -> [HistoryEntry] {
        planStore.history(of: planID).reversed()
    }

    /// The plan's folder on disk, for the "Show in Finder" button.
    func folderURL(of planID: UUID) -> URL? {
        paths.folder(for: planID)?.url
    }

    /// How each slide changed against the previous version, for the badges in
    /// the library and the presenter progress bar.
    func changes(in plan: Plan) -> [UUID: SlideChange] {
        guard plan.version > 1,
              let previous = versions(of: plan.id).first(where: { $0.version == plan.version - 1 }) else {
            return [:]
        }
        var result: [UUID: SlideChange] = [:]
        for slide in plan.slides {
            if let old = previous.slide(id: slide.id) {
                result[slide.id] = old == slide ? .unchanged : .changed
            } else if let old = previous.slides.first(where: { $0.title == slide.title }) {
                result[slide.id] = old.searchableText == slide.searchableText ? .unchanged : .changed
            } else {
                result[slide.id] = .new
            }
        }
        return result
    }

    func delete(_ plan: Plan) {
        try? planStore.delete(id: plan.id)
        reload()
    }
}

enum SlideChange {
    case new
    case changed
    case unchanged
}
