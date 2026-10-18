import Foundation

/// An append-only record of everything that ever happened to a plan, kept in
/// the plan's own folder as `history.jsonl` — one JSON object per line, so it
/// survives a crash mid-write, and `grep`, `tail` and `jq` all work on it.
///
/// Nothing here is ever rewritten or deleted. Deleting a plan removes its
/// folder; short of that, the record stands.
public struct HistoryEntry: Codable, Sendable, Identifiable {

    public enum Kind: String, Codable, Sendable {
        case created
        case revised
        case slideAdded
        case slideChanged
        case slideRemoved
        case commentAdded
        case commentAnswered
        case commentReopened
        case commentResolved
        case commentOrphaned
        case commentDeleted
        case archived
        case unarchived
    }

    public var id: UUID
    public var at: Date
    public var kind: Kind
    /// The plan version this happened to.
    public var version: Int
    /// One line a person can read.
    public var summary: String
    public var slideTitle: String?
    public var commentID: UUID?
    /// The comment text or Claude's reply, whichever the entry is about.
    public var detail: String?

    public init(
        id: UUID = UUID(),
        at: Date = Date(),
        kind: Kind,
        version: Int,
        summary: String,
        slideTitle: String? = nil,
        commentID: UUID? = nil,
        detail: String? = nil
    ) {
        self.id = id
        self.at = at
        self.kind = kind
        self.version = version
        self.summary = summary
        self.slideTitle = slideTitle
        self.commentID = commentID
        self.detail = detail
    }
}

/// Appends to and reads a plan's `history.jsonl`.
public struct HistoryLog: Sendable {

    private let file: URL

    public init(folder: PlanFolder) {
        self.file = folder.historyFile
    }

    /// Appends entries. A malformed entry is skipped rather than losing the
    /// whole batch.
    public func append(_ entries: [HistoryEntry]) {
        guard !entries.isEmpty else { return }
        let encoder = FlowJSON.lineEncoder
        var data = Data()
        for entry in entries {
            guard let line = try? encoder.encode(entry) else { continue }
            data.append(line)
            data.append(0x0A)
        }
        guard !data.isEmpty else { return }

        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: file, options: .atomic)
        }
    }

    public func append(_ entry: HistoryEntry) {
        append([entry])
    }

    /// Oldest first. An unreadable line is skipped, not fatal.
    public func read() -> [HistoryEntry] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        let decoder = FlowJSON.decoder
        return text.split(separator: "\n").compactMap { line in
            guard let data = line.data(using: .utf8) else { return nil }
            return try? decoder.decode(HistoryEntry.self, from: data)
        }
    }

    /// Describes what a revision did to each slide, for the log and for the
    /// change badges in the app.
    public static func slideEntries(from old: Plan, to new: Plan) -> [HistoryEntry] {
        var entries: [HistoryEntry] = []

        for slide in new.slides {
            let previous = old.slide(id: slide.id) ?? old.slides.first { $0.title == slide.title }
            if let previous {
                if previous.searchableText != slide.searchableText {
                    entries.append(HistoryEntry(
                        kind: .slideChanged,
                        version: new.version,
                        summary: "Changed slide “\(slide.title)”",
                        slideTitle: slide.title
                    ))
                }
            } else {
                entries.append(HistoryEntry(
                    kind: .slideAdded,
                    version: new.version,
                    summary: "Added slide “\(slide.title)”",
                    slideTitle: slide.title
                ))
            }
        }

        for slide in old.slides {
            let survives = new.slide(id: slide.id) != nil
                || new.slides.contains { $0.title == slide.title }
            if !survives {
                entries.append(HistoryEntry(
                    kind: .slideRemoved,
                    version: new.version,
                    summary: "Removed slide “\(slide.title)”",
                    slideTitle: slide.title
                ))
            }
        }

        return entries
    }
}
