import Foundation

public enum PlanStoreError: Error, CustomStringConvertible {
    case notFound(UUID)
    case emptyPlan
    case tooManySlides(Int)

    public var description: String {
        switch self {
        case .notFound(let id): return "No plan with id \(id.uuidString)."
        case .emptyPlan: return "A plan needs at least one slide."
        case .tooManySlides(let count): return "A plan is limited to \(PlanStore.maximumSlides) slides; got \(count)."
        }
    }
}

/// Reads and writes plan folders. `flow-mcp` owns writes to `plan.json` and
/// `versions/`; the app owns `comments.json`. They never write the same file.
public struct PlanStore: Sendable {
    public static let maximumSlides = 120

    public let paths: FlowPaths

    public init(paths: FlowPaths = .default) {
        self.paths = paths
    }

    // MARK: Reading

    public func list() -> [Plan] {
        paths.planFolders()
            .compactMap { try? load(from: $0.planFile) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    public func load(id: UUID) throws -> Plan {
        guard let folder = paths.folder(for: id) else { throw PlanStoreError.notFound(id) }
        return try load(from: folder.planFile)
    }

    public func load(from url: URL) throws -> Plan {
        try FlowJSON.decoder.decode(Plan.self, from: Data(contentsOf: url))
    }

    public func folder(for id: UUID) throws -> PlanFolder {
        guard let folder = paths.folder(for: id) else { throw PlanStoreError.notFound(id) }
        return folder
    }

    // MARK: Writing

    /// Creates the plan's folder and writes the first version.
    @discardableResult
    public func create(_ plan: Plan) throws -> PlanFolder {
        try validate(plan)
        try paths.createDirectories()

        let folder = paths.newFolder(for: plan)
        try folder.create()
        try write(plan, to: folder)
        try folder.versionFile(1).write(plan)

        HistoryLog(folder: folder).append(HistoryEntry(
            at: plan.createdAt,
            kind: .created,
            version: 1,
            summary: "Created “\(plan.title)” with \(plan.slides.count) slides"
        ))
        return folder
    }

    /// Archives the current version, writes the replacement with an incremented
    /// version number, and records what changed.
    @discardableResult
    public func revise(id: UUID, slides: [Slide], title: String? = nil, summary: String? = nil) throws -> Plan {
        let folder = try folder(for: id)
        let previous = try load(from: folder.planFile)
        try validate(slides: slides)

        // Keep the version that is being replaced, in case it was never saved.
        try folder.versionFile(previous.version).write(previous)

        var plan = previous
        plan.slides = slides
        if let title { plan.title = title }
        if let summary { plan.summary = summary }
        plan.version += 1
        plan.updatedAt = Date()

        try write(plan, to: folder)
        try folder.versionFile(plan.version).write(plan)

        var entries = [HistoryEntry(
            kind: .revised,
            version: plan.version,
            summary: "Revised to version \(plan.version) — \(plan.slides.count) slides"
        )]
        entries += HistoryLog.slideEntries(from: previous, to: plan)
        HistoryLog(folder: folder).append(entries)

        return plan
    }

    private func write(_ plan: Plan, to folder: PlanFolder) throws {
        try FlowJSON.writeAtomically(plan, to: folder.planFile)
        // A readable mirror, so the folder is useful in Finder and to grep.
        try FlowJSON.write(Data(PlanMarkdown.render(plan).utf8), to: folder.markdownFile)
    }

    public func archivedVersions(of id: UUID) -> [Plan] {
        guard let folder = paths.folder(for: id) else { return [] }
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder.versionsDirectory,
            includingPropertiesForKeys: nil
        )) ?? []
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { try? load(from: $0) }
            .sorted { $0.version < $1.version }
    }

    /// Rewrites `plan.md` for any folder missing it. The Markdown is a mirror,
    /// so it can always be rebuilt from `plan.json`.
    public func refreshMarkdownIfMissing() {
        for folder in paths.planFolders() where !FileManager.default.fileExists(atPath: folder.markdownFile.path) {
            guard let plan = try? load(from: folder.planFile) else { continue }
            try? FlowJSON.write(Data(PlanMarkdown.render(plan).utf8), to: folder.markdownFile)
        }
    }

    public func history(of id: UUID) -> [HistoryEntry] {
        guard let folder = paths.folder(for: id) else { return [] }
        return HistoryLog(folder: folder).read()
    }

    // MARK: The archive

    /// Marks a plan archived, or brings it back.
    ///
    /// The mark is a file in the plan's own folder, not a field in `plan.json`.
    /// The app writes it, `flow-mcp` only reads it, so neither one writes the
    /// other's file.
    public func setArchived(_ archived: Bool, id: UUID) throws {
        let folder = try folder(for: id)
        let plan = try load(from: folder.planFile)
        if archived {
            try FlowJSON.writeAtomically(ArchiveMark(at: Date()), to: folder.archiveFile)
        } else if folder.isArchived {
            try FileManager.default.removeItem(at: folder.archiveFile)
        }
        HistoryLog(folder: folder).append(HistoryEntry(
            kind: archived ? .archived : .unarchived,
            version: plan.version,
            summary: archived ? "Archived “\(plan.title)”" : "Brought “\(plan.title)” back from the archive"
        ))
    }

    public func isArchived(id: UUID) -> Bool {
        paths.folder(for: id)?.isArchived ?? false
    }

    /// The id of every archived plan, for the sidebar and for `list_plans`.
    public func archivedIDs() -> Set<UUID> {
        var ids: Set<UUID> = []
        for folder in paths.planFolders() where folder.isArchived {
            guard let plan = try? load(from: folder.planFile) else { continue }
            ids.insert(plan.id)
        }
        return ids
    }

    /// Removes the whole folder: plan, versions, comments and history.
    public func delete(id: UUID) throws {
        let folder = try folder(for: id)
        try FileManager.default.removeItem(at: folder.url)
    }

    /// Tells the app to open a plan in the presenter.
    public func signalPresent(id: UUID) throws {
        try paths.createDirectories()
        try FlowJSON.writeAtomically(PresentSignal(planID: id, at: Date()), to: paths.presentSignal)
    }

    // MARK: Validation

    public func validate(_ plan: Plan) throws {
        try validate(slides: plan.slides)
    }

    public func validate(slides: [Slide]) throws {
        guard !slides.isEmpty else { throw PlanStoreError.emptyPlan }
        guard slides.count <= Self.maximumSlides else { throw PlanStoreError.tooManySlides(slides.count) }
    }
}

/// The contents of `archived.json`. It records when the plan was archived.
public struct ArchiveMark: Codable, Sendable {
    public let at: Date

    public init(at: Date) {
        self.at = at
    }
}

public struct PresentSignal: Codable, Sendable {
    public let planID: UUID
    public let at: Date

    public init(planID: UUID, at: Date) {
        self.planID = planID
        self.at = at
    }
}

private extension URL {
    func write(_ plan: Plan) throws {
        try FlowJSON.writeAtomically(plan, to: self)
    }
}
