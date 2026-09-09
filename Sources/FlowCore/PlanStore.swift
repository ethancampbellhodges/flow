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

/// One JSON file per plan, in `paths.plans`. `flow-mcp` owns writes here;
/// the app reads and watches. Comments live in a separate file so the two
/// processes never write the same path.
public struct PlanStore: Sendable {
    public static let maximumSlides = 120

    public let paths: FlowPaths

    public init(paths: FlowPaths = .default) {
        self.paths = paths
    }

    // MARK: Reading

    public func list() -> [Plan] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: paths.plans,
            includingPropertiesForKeys: nil
        )) ?? []
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { try? load(from: $0) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    public func load(id: UUID) throws -> Plan {
        guard let url = url(for: id) else { throw PlanStoreError.notFound(id) }
        return try load(from: url)
    }

    public func load(from url: URL) throws -> Plan {
        try FlowJSON.decoder.decode(Plan.self, from: Data(contentsOf: url))
    }

    /// Finds a plan's file by scanning for its id suffix, so a rename of the
    /// human-readable part of the filename cannot lose the plan.
    public func url(for id: UUID) -> URL? {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: paths.plans,
            includingPropertiesForKeys: nil
        )) ?? []
        let marker = Self.idMarker(id)
        return urls.first { $0.pathExtension == "json" && $0.lastPathComponent.contains(marker) }
    }

    // MARK: Writing

    @discardableResult
    public func create(_ plan: Plan) throws -> URL {
        try validate(plan)
        try paths.createDirectories()
        let url = paths.plans.appendingPathComponent(Self.filename(for: plan))
        try FlowJSON.writeAtomically(plan, to: url)
        return url
    }

    /// Archives the current version, then writes the replacement with an
    /// incremented version number. Returns the saved plan.
    @discardableResult
    public func revise(id: UUID, slides: [Slide], title: String? = nil, summary: String? = nil) throws -> Plan {
        guard let url = url(for: id) else { throw PlanStoreError.notFound(id) }
        var plan = try load(from: url)
        try validate(slides: slides)

        try archive(plan)

        plan.slides = slides
        if let title { plan.title = title }
        if let summary { plan.summary = summary }
        plan.version += 1
        plan.updatedAt = Date()
        try FlowJSON.writeAtomically(plan, to: url)
        return plan
    }

    /// Copies the plan as it stands into `versions/<id>/v<n>.json`.
    public func archive(_ plan: Plan) throws {
        let directory = paths.versionsDirectory(for: plan.id)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("v\(plan.version).json")
        try FlowJSON.writeAtomically(plan, to: url)
    }

    public func archivedVersions(of id: UUID) -> [Plan] {
        let directory = paths.versionsDirectory(for: id)
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { try? load(from: $0) }
            .sorted { $0.version < $1.version }
    }

    public func delete(id: UUID) throws {
        guard let url = url(for: id) else { throw PlanStoreError.notFound(id) }
        try FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: paths.versionsDirectory(for: id))
        try? FileManager.default.removeItem(at: paths.commentsFile(for: id))
        try? FileManager.default.removeItem(at: paths.sessionFile(for: id))
    }

    /// Tells the app to open a plan in the presenter.
    public func signalPresent(id: UUID) throws {
        try paths.createDirectories()
        struct Signal: Codable { let planID: UUID; let at: Date }
        try FlowJSON.writeAtomically(Signal(planID: id, at: Date()), to: paths.presentSignal)
    }

    // MARK: Validation

    public func validate(_ plan: Plan) throws {
        try validate(slides: plan.slides)
    }

    public func validate(slides: [Slide]) throws {
        guard !slides.isEmpty else { throw PlanStoreError.emptyPlan }
        guard slides.count <= Self.maximumSlides else { throw PlanStoreError.tooManySlides(slides.count) }
    }

    // MARK: Filenames

    static func idMarker(_ id: UUID) -> String {
        "-" + id.uuidString.prefix(8).lowercased() + ".json"
    }

    static func filename(for plan: Plan) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        formatter.timeZone = .current
        return formatter.string(from: plan.createdAt) + "-" + slug(plan.title) + idMarker(plan.id)
    }

    /// Lowercase, hyphenated, ASCII only, trimmed to a sane length.
    static func slug(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        var pieces: [String] = []
        var current = ""
        for character in folded {
            if character.isLetter || character.isNumber, character.isASCII {
                current.append(Character(character.lowercased()))
            } else if !current.isEmpty {
                pieces.append(current)
                current = ""
            }
        }
        if !current.isEmpty { pieces.append(current) }
        let joined = pieces.joined(separator: "-")
        if joined.isEmpty { return "plan" }
        return String(joined.prefix(60))
    }
}
