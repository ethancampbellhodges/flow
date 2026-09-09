import Foundation

/// One JSON file per plan, in `FlowPaths.comments`. The app owns writes here;
/// `flow-mcp` reads them and writes back only `status` and `reply`.
public struct CommentStore: Sendable {

    public let paths: FlowPaths

    public init(paths: FlowPaths = .default) {
        self.paths = paths
    }

    public func load(planID: UUID) -> [Comment] {
        let url = paths.commentsFile(for: planID)
        guard let data = try? Data(contentsOf: url) else { return [] }
        let comments = (try? FlowJSON.decoder.decode([Comment].self, from: data)) ?? []
        return comments.sorted { $0.createdAt < $1.createdAt }
    }

    public func save(_ comments: [Comment], planID: UUID) throws {
        try paths.createDirectories()
        try FlowJSON.writeAtomically(comments, to: paths.commentsFile(for: planID))
    }

    public func add(_ comment: Comment) throws {
        var comments = load(planID: comment.planID)
        comments.append(comment)
        try save(comments, planID: comment.planID)
    }

    public func remove(id: UUID, planID: UUID) throws {
        let comments = load(planID: planID).filter { $0.id != id }
        try save(comments, planID: planID)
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
        for (id, reply) in replies {
            guard let index = comments.firstIndex(where: { $0.id == id }) else {
                unknown.append(id)
                continue
            }
            comments[index].status = status
            comments[index].reply = reply.isEmpty ? nil : reply
        }
        try save(comments, planID: planID)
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
            case (.orphaned, false):
                break
            case (_, false):
                comments[index].status = .orphaned
            case (_, true):
                break
            }
        }

        try save(comments, planID: planID)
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
