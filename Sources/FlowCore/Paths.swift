import Foundation

/// One folder per plan, holding everything about that plan: the current
/// version, every earlier version, the comments, the revision history, and the
/// Claude session id. A plan is self-contained, so it can be copied, backed up,
/// zipped or moved on its own.
///
///     ~/Library/Application Support/Flow/plans/
///       2026-09-09-074521-add-the-review-loop-f6a33dff/
///         plan.json          the current version
///         plan.md            the same thing, readable in Finder
///         comments.json
///         session.json       which Claude session revises this plan
///         history.jsonl      append-only: everything that ever happened
///         archived.json      present only while the plan is archived
///         images/            pictures attached to the plan or its comments
///         versions/
///           v1.json
///           v2.json
public struct PlanFolder: Sendable, Hashable {

    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public var planFile: URL { url.appendingPathComponent("plan.json") }
    public var markdownFile: URL { url.appendingPathComponent("plan.md") }
    public var commentsFile: URL { url.appendingPathComponent("comments.json") }
    public var sessionFile: URL { url.appendingPathComponent("session.json") }
    public var historyFile: URL { url.appendingPathComponent("history.jsonl") }
    public var versionsDirectory: URL { url.appendingPathComponent("versions", isDirectory: true) }
    /// Every picture attached to this plan or to one of its comments.
    public var imagesDirectory: URL { url.appendingPathComponent("images", isDirectory: true) }
    /// Present only while the plan is archived. The file holds the date.
    public var archiveFile: URL { url.appendingPathComponent("archived.json") }

    /// True while the marker file is on disk.
    public var isArchived: Bool {
        FileManager.default.fileExists(atPath: archiveFile.path)
    }

    public func versionFile(_ version: Int) -> URL {
        versionsDirectory.appendingPathComponent("v\(version).json")
    }

    public func create() throws {
        try FileManager.default.createDirectory(at: versionsDirectory, withIntermediateDirectories: true)
    }

    public var exists: Bool {
        FileManager.default.fileExists(atPath: planFile.path)
    }
}

/// Where Flow keeps everything.
public struct FlowPaths: Sendable, Hashable {

    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    /// `~/Library/Application Support/Flow`, unless `FLOW_HOME` overrides it.
    public static let `default`: FlowPaths = {
        if let override = ProcessInfo.processInfo.environment["FLOW_HOME"], !override.isEmpty {
            return FlowPaths(root: URL(fileURLWithPath: override, isDirectory: true))
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return FlowPaths(root: support.appendingPathComponent(libraryName, isDirectory: true))
    }()

    /// A development build keeps its own library, so testing a half-finished
    /// change cannot damage the plans you actually depend on. Flow is used to
    /// change Flow, so the two really do run side by side.
    ///
    /// `flow-mcp` has no bundle and falls through to the stable name; the app
    /// passes `FLOW_HOME` when it wants the server pointed elsewhere.
    private static var libraryName: String {
        guard let identifier = Bundle.main.bundleIdentifier else { return "Flow" }
        return identifier.hasSuffix(".dev") ? "Flow-dev" : "Flow"
    }

    /// Holds one folder per plan.
    public var plans: URL { root.appendingPathComponent("plans", isDirectory: true) }
    public var models: URL { root.appendingPathComponent("models", isDirectory: true) }

    /// Holds images attached to a plan that does not exist yet. `flow-mcp`
    /// makes the plan folder, so a new plan's pictures wait here first.
    public var staging: URL { root.appendingPathComponent("staging", isDirectory: true) }

    /// `present_plan` writes here. The app treats a change as "open this now".
    public var presentSignal: URL { root.appendingPathComponent("present.json") }

    /// MCP config the app hands to its own embedded Claude session.
    public var mcpConfig: URL { root.appendingPathComponent("flow-mcp.json") }

    /// Every plan folder on disk, unordered.
    public func planFolders() -> [PlanFolder] {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: plans,
            includingPropertiesForKeys: [.isDirectoryKey]
        )) ?? []
        return contents
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map(PlanFolder.init(url:))
            .filter(\.exists)
    }

    /// Finds a plan's folder by the id in its name, so renaming the readable
    /// part of the folder cannot lose the plan.
    public func folder(for id: UUID) -> PlanFolder? {
        let marker = Self.idMarker(id)
        return planFolders().first { $0.url.lastPathComponent.hasSuffix(marker) }
    }

    /// Names a new folder: sortable date, readable title, then the id.
    public func newFolder(for plan: Plan) -> PlanFolder {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        formatter.timeZone = .current
        let name = formatter.string(from: plan.createdAt) + "-" + Self.slug(plan.title) + Self.idMarker(plan.id)
        return PlanFolder(url: plans.appendingPathComponent(name, isDirectory: true))
    }

    public func createDirectories() throws {
        for directory in [root, plans, models, staging] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    // MARK: Naming

    static func idMarker(_ id: UUID) -> String {
        "-" + id.uuidString.prefix(8).lowercased()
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

/// Shared JSON settings, so a file written by one process always decodes in the
/// other. ISO-8601 keeps the files readable by a person.
public enum FlowJSON {

    /// Fractional seconds are kept on purpose. Plans sort by `updatedAt`, and
    /// two writes inside the same second must still order correctly.
    ///
    /// `ISO8601FormatStyle` is used rather than `ISO8601DateFormatter` because
    /// it is `Sendable`, and these coders are captured by `@Sendable` closures.
    private static let precise = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let plain = Date.ISO8601FormatStyle()

    public static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(precise.format(date))
        }
        return encoder
    }

    /// One line per record, for the history log.
    public static var lineEncoder: JSONEncoder {
        let encoder = Self.encoder
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = try? precise.parse(text) { return date }
            // Accept a plain ISO-8601 stamp too, so a file edited by hand still loads.
            if let date = try? plain.parse(text) { return date }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Not an ISO-8601 date: \(text)"
            )
        }
        return decoder
    }

    /// Writes to a temporary file in the same directory, then swaps it in, so a
    /// reader never sees a half-written plan.
    public static func writeAtomically<T: Encodable>(_ value: T, to url: URL) throws {
        try write(encoder.encode(value), to: url)
    }

    public static func write(_ data: Data, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appendingPathComponent(".\(UUID().uuidString).tmp")
        try data.write(to: temporary, options: .atomic)
        #if canImport(Darwin)
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: url)
        }
        #else
        // swift-corelibs-foundation's replaceItemAt fails on Linux. POSIX
        // rename(2) replaces the target atomically, which is what we want.
        if rename(temporary.path, url.path) != 0 {
            let code = errno
            try? FileManager.default.removeItem(at: temporary)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
        }
        #endif
    }
}
