import Foundation

/// Where a comment points. Anchors store the *content* they refer to, never a
/// character offset — a quote either still matches after a rewrite, or the
/// comment is honestly reported as orphaned.
public enum CommentAnchor: Codable, Sendable, Hashable {
    case slide
    case bullet(index: Int, quote: String)
    case paragraph(index: Int, quote: String)
    case selection(quote: String)
    case mermaidNode(id: String, label: String)
    case codeLine(line: Int, quote: String)

    /// The text this anchor must still find on the slide to stay valid.
    /// `nil` means the anchor is the whole slide and cannot go stale.
    public var quote: String? {
        switch self {
        case .slide: return nil
        case .bullet(_, let quote): return quote
        case .paragraph(_, let quote): return quote
        case .selection(let quote): return quote
        case .mermaidNode(_, let label): return label
        case .codeLine(_, let quote): return quote
        }
    }

    /// A short human description, used in the sidebar and sent to Claude.
    public var describedLocation: String {
        switch self {
        case .slide: return "the whole slide"
        case .bullet(let index, _): return "bullet \(index + 1)"
        case .paragraph(let index, _): return "paragraph \(index + 1)"
        case .selection: return "selected text"
        case .mermaidNode(let id, let label): return "diagram node \(id) (\"\(label)\")"
        case .codeLine(let line, _): return "code line \(line)"
        }
    }
}

public enum CommentStatus: String, Codable, Sendable {
    /// Waiting for Claude.
    case open
    /// Claude changed the plan and left a reply.
    case addressed
    /// The user accepted the change and closed the thread.
    case resolved
    /// A revision removed the text this comment pointed at.
    case orphaned
}

public struct Comment: Codable, Identifiable, Sendable, Hashable {
    public var id: UUID
    public var planID: UUID
    /// The plan version the comment was written against.
    public var planVersion: Int
    public var slideID: UUID
    /// Kept so an orphaned comment can still say what it was about.
    public var slideTitle: String
    public var anchor: CommentAnchor
    public var text: String
    public var createdAt: Date
    public var status: CommentStatus
    /// Claude's one-line explanation of what it changed.
    public var reply: String?
    /// Pictures the user pinned with the comment. Optional, so every
    /// `comments.json` written before this field still decodes.
    public var images: [Attachment]?

    public init(
        id: UUID = UUID(),
        planID: UUID,
        planVersion: Int,
        slideID: UUID,
        slideTitle: String,
        anchor: CommentAnchor,
        text: String,
        createdAt: Date = Date(),
        status: CommentStatus = .open,
        reply: String? = nil,
        images: [Attachment]? = nil
    ) {
        self.id = id
        self.planID = planID
        self.planVersion = planVersion
        self.slideID = slideID
        self.slideTitle = slideTitle
        self.anchor = anchor
        self.text = text
        self.createdAt = createdAt
        self.status = status
        self.reply = reply
        self.images = images
    }
}
