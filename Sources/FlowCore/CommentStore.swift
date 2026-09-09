import Foundation

/// `comments.json` inside each plan's own folder. The app owns writes here;
/// `flow-mcp` reads them and writes back only `status` and `reply`. Every
/// change is also appended to the plan's `history.jsonl`.
public struct CommentStore: Sendable {

    public let paths: FlowPaths

    public init(paths: FlowPaths = .default) {
        self.paths = paths
    }

    public func load(planID: UUID) -> [Comment] {
        guard let folder = paths.folder(for: planID),
              let data = try? Data(contentsOf: folder.commentsFile) else { return [] }
        let comments = (try? FlowJSON.decoder.decode([Comment].self, from: data)) ?? []
        return comments.sorted { $0.createdAt < $1.createdAt }
    }

    public func save(_ comments: [Comment], planID: UUID) throws {
        guard let folder = paths.folder(for: planID) else { return }
        try folder.create()
        try FlowJSON.writeAtomically(comments, to: folder.commentsFile)
    }

    /// The history log for a plan, or `nil` if the plan folder is gone.
    private func log(for planID: UUID) -> HistoryLog? {
        paths.folder(for: planID).map(HistoryLog.init(folder:))
    }

    public func add(_ comment: Comment) throws {
        var comments = load(planID: comment.planID)
        comments.append(comment)
        try save(comments, planID: comment.planID)
        log(for: comment.planID)?.append(HistoryEntry(
            at: comment.createdAt,
            kind: .commentAdded,
            version: comment.planVersion,
            summary: "Comment on \(comment.anchor.describedLocation) of “\(comment.slideTitle)”",
            slideTitle: comment.slideTitle,
            commentID: comment.id,
            detail: comment.text
        ))
    }

    public func remove(id: UUID, planID: UUID) throws {
        let all = load(planID: planID)
        guard let removed = all.first(where: { $0.id == id }) else { return }
        try save(all.filter { $0.id != id }, planID: planID)
        log(for: planID)?.append(HistoryEntry(
            kind: .commentDeleted,
            version: removed.planVersion,
            summary: "Deleted a comment on “\(removed.slideTitle)”",
            slideTitle: removed.slideTitle,
            commentID: removed.id,
            detail: removed.text
        ))
    }

    /// Changes one comment's status, recording it. Used by the app for Reopen
    /// and for accepting Claude's answer.
    public func setStatus(_ status: CommentStatus, id: UUID, planID: UUID) throws {
        var all = load(planID: planID)
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].status = status
        try save(all, planID: planID)

        let comment = all[index]
        let kind: HistoryEntry.Kind = status == .open ? .commentReopened : .commentResolved
        log(for: planID)?.append(HistoryEntry(
            kind: kind,
            version: comment.planVersion,
            summary: status == .open
                ? "Reopened a comment on “\(comment.slideTitle)”"
                : "Accepted the answer on “\(comment.slideTitle)”",
            slideTitle: comment.slideTitle,
            commentID: comment.id,
            detail: comment.text
        ))
    }

    public func openCount(planID: UUID) -> Int {
        load(planID: planID).filter { $0.status == .open }.count
    }

    /// Marks comments addressed and records what Claude changed. Ids that do
    /// not exist are returned so the caller can report them.
    @discardableResult
    public func apply(replies: [UUID: String], status: CommentStatus, planID: UUID) throws -> [UUID] {
        var comments = load(planID: planID)
        var unknown: [UUID] = []
        var entries: [HistoryEntry] = []
        for (id, reply) in replies {
            guard let index = comments.firstIndex(where: { $0.id == id }) else {
                unknown.append(id)
                continue
            }
            comments[index].status = status
            comments[index].reply = reply.isEmpty ? nil : reply
            entries.append(HistoryEntry(
                kind: .commentAnswered,
                version: comments[index].planVersion,
                summary: "Claude answered a comment on “\(comments[index].slideTitle)”",
                slideTitle: comments[index].slideTitle,
                commentID: id,
                detail: reply
            ))
        }
        try save(comments, planID: planID)
        log(for: planID)?.append(entries)
        return unknown
    }

    // MARK: Re-anchoring

    /// Runs after a plan is revised. A comment whose quoted text still appears
    /// on its slide keeps its anchor. One whose text is gone becomes
    /// `orphaned` — it is never deleted, because the user still wrote it.
    /// An orphaned comment whose text comes back is reopened.
    @discardableResult
    public func reanchor(planID: UUID, to plan: Plan) throws -> [Comment] {
        var comments = load(planID: planID)
        guard !comments.isEmpty else { return comments }
        var entries: [HistoryEntry] = []

        for index in comments.indices {
            let comment = comments[index]
            guard comment.status != .resolved else { continue }

            let slide = plan.slide(id: comment.slideID)
                ?? plan.slides.first { $0.title == comment.slideTitle }

            guard let slide else {
                comments[index].status = .orphaned
                continue
            }

            // Follow the slide if it was rebuilt with a new id but the same title.
            comments[index].slideID = slide.id
            comments[index].slideTitle = slide.title

            let stillPresent = Self.anchorStillMatches(comment.anchor, in: slide)
            switch (comment.status, stillPresent) {
            case (.orphaned, true):
                comments[index].status = .open
                entries.append(HistoryEntry(
                    kind: .commentReopened,
                    version: plan.version,
                    summary: "A comment's text came back on “\(slide.title)”",
                    slideTitle: slide.title,
                    commentID: comment.id,
                    detail: comment.text
                ))
            case (.orphaned, false):
                break
            case (_, false):
                comments[index].status = .orphaned
                entries.append(HistoryEntry(
                    kind: .commentOrphaned,
                    version: plan.version,
                    summary: "A revision removed the text a comment pointed at on “\(slide.title)”",
                    slideTitle: slide.title,
                    commentID: comment.id,
                    detail: comment.text
                ))
            case (_, true):
                break
            }
        }

        try save(comments, planID: planID)
        log(for: planID)?.append(entries)
        return comments
    }

    static func anchorStillMatches(_ anchor: CommentAnchor, in slide: Slide) -> Bool {
        guard let quote = anchor.quote else { return true }  // whole-slide anchor
        let needle = normalize(quote)
        guard !needle.isEmpty else { return true }
        if case .mermaidNode(let id, _) = anchor {
            // A diagram anchor survives if either the node id or its label is
            // still in the source.
            let source = normalize(slide.mermaid ?? "")
            if source.contains(normalize(id)) { return true }
            return source.contains(needle)
        }
        return slide.searchableText.contains { normalize($0).contains(needle) }
    }

    /// Collapses whitespace and case so a reflowed line still matches.
    static func normalize(_ text: String) -> String {
        text.lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }
}
