import Foundation

/// Every location Flow reads or writes. The app and `flow-mcp` are separate
/// processes, so this is the only thing that keeps them pointed at the same
/// files.
///
/// The root is a value, not a global, so tests (and a second library on disk)
/// can point at a different directory without racing each other.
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
        return FlowPaths(root: support.appendingPathComponent("Flow", isDirectory: true))
    }()

    public var plans: URL { root.appendingPathComponent("plans", isDirectory: true) }
    public var versions: URL { root.appendingPathComponent("versions", isDirectory: true) }
    public var comments: URL { root.appendingPathComponent("comments", isDirectory: true) }
    public var sessions: URL { root.appendingPathComponent("sessions", isDirectory: true) }
    public var models: URL { root.appendingPathComponent("models", isDirectory: true) }

    /// `present_plan` writes here. The app treats a change as "open this now".
    public var presentSignal: URL { root.appendingPathComponent("present.json") }

    /// MCP config the app hands to its own embedded Claude session.
    public var mcpConfig: URL { root.appendingPathComponent("flow-mcp.json") }

    public func versionsDirectory(for planID: UUID) -> URL {
        versions.appendingPathComponent(planID.uuidString, isDirectory: true)
    }

    public func commentsFile(for planID: UUID) -> URL {
        comments.appendingPathComponent("\(planID.uuidString).json")
    }

    public func sessionFile(for planID: UUID) -> URL {
        sessions.appendingPathComponent("\(planID.uuidString).json")
    }

    /// Creates every directory Flow needs. Safe to call repeatedly.
    public func createDirectories() throws {
        for directory in [root, plans, versions, comments, sessions, models] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }
}

/// Shared JSON settings, so a file written by one process always decodes in the
/// other. ISO-8601 keeps the files readable by a person.
public enum FlowJSON {

    /// Fractional seconds are kept on purpose. Plans sort by `updatedAt`, and
    /// two writes inside the same second must still order correctly.
    /// Each coder gets its own formatter, so nothing is shared across threads.
    private static func makeDateFormatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }

    public static var encoder: JSONEncoder {
        let formatter = makeDateFormatter()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(formatter.string(from: date))
        }
        return encoder
    }

    public static var decoder: JSONDecoder {
        let formatter = makeDateFormatter()
        let plain = ISO8601DateFormatter()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = formatter.date(from: text) { return date }
            // Accept a plain ISO-8601 stamp too, so a file edited by hand still loads.
            if let date = plain.date(from: text) { return date }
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
        let data = try encoder.encode(value)
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appendingPathComponent(".\(UUID().uuidString).tmp")
        try data.write(to: temporary, options: .atomic)
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: url)
        }
    }
}
