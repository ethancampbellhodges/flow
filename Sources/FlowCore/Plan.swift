import Foundation

/// What a slide shows. The presenter picks a layout from this.
public enum SlideKind: String, Codable, Sendable, CaseIterable {
    case title
    case bullets
    case prose
    case diagram
    case code
    case files
}

/// Walks a diagram one group of nodes at a time.
public struct DiagramStep: Codable, Sendable, Hashable {
    /// Mermaid node ids this step highlights.
    public var nodes: [String]
    /// The spoken line for this step.
    public var notes: String?

    public init(nodes: [String], notes: String? = nil) {
        self.nodes = nodes
        self.notes = notes
    }
}

public struct CodeBlock: Codable, Sendable, Hashable {
    public var language: String
    public var text: String

    public init(language: String, text: String) {
        self.language = language
        self.text = text
    }
}

/// One idea. The presenter shows exactly one of these at a time.
public struct Slide: Codable, Identifiable, Sendable, Hashable {
    public var id: UUID
    public var title: String
    public var kind: SlideKind
    /// Markdown prose.
    public var body: String?
    /// Revealed one at a time as the presenter advances.
    public var bullets: [String]?
    public var mermaid: String?
    public var code: CodeBlock?
    /// Paths this slide is about.
    public var files: [String]?
    /// Spoken narration. Falls back to `body`, then `bullets`, then `title`.
    public var notes: String?
    /// One spoken line per bullet or file, in order. The presenter speaks
    /// `stepNotes[i]` when it reveals item i.
    public var stepNotes: [String]?
    /// Walks a diagram one group of nodes at a time. One reveal per step.
    public var diagramSteps: [DiagramStep]?

    public init(
        id: UUID = UUID(),
        title: String,
        kind: SlideKind,
        body: String? = nil,
        bullets: [String]? = nil,
        mermaid: String? = nil,
        code: CodeBlock? = nil,
        files: [String]? = nil,
        notes: String? = nil,
        stepNotes: [String]? = nil,
        diagramSteps: [DiagramStep]? = nil
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.body = body
        self.bullets = bullets
        self.mermaid = mermaid
        self.code = code
        self.files = files
        self.notes = notes
        self.stepNotes = stepNotes
        self.diagramSteps = diagramSteps
    }

    /// The text the narrator speaks for this slide.
    public var narration: String {
        if let notes, !notes.isEmpty { return notes }
        if let body, !body.isEmpty { return body }
        if let bullets, !bullets.isEmpty { return ([title] + bullets).joined(separator: ". ") }
        return title
    }

    /// The text the narrator speaks at one step.
    ///
    /// A slide with `stepNotes` or `diagramSteps` says one line per reveal, so
    /// the voice and the screen stay together. Everything else says its whole
    /// narration on the first step and nothing after that.
    public func narration(atStep step: Int) -> String? {
        if let stepNotes, !stepNotes.isEmpty {
            return step < stepNotes.count ? stepNotes[step] : nil
        }
        if let diagramSteps, !diagramSteps.isEmpty {
            return step < diagramSteps.count ? diagramSteps[step].notes : nil
        }
        return step == 0 ? narration : nil
    }

    /// Every line this slide can speak, in order. The speech cache prunes
    /// against this.
    public var narrations: [String] {
        (0..<revealCount).compactMap { narration(atStep: $0) }
    }

    /// Every piece of prose on the slide, in reading order. Comment anchoring
    /// and search both work from this.
    public var searchableText: [String] {
        var out = [title]
        if let body { out.append(body) }
        if let bullets { out.append(contentsOf: bullets) }
        if let files { out.append(contentsOf: files) }
        if let code { out.append(code.text) }
        if let mermaid { out.append(mermaid) }
        if let notes { out.append(notes) }
        if let stepNotes { out.append(contentsOf: stepNotes) }
        if let diagramSteps { out.append(contentsOf: diagramSteps.compactMap(\.notes)) }
        return out
    }

    /// How many advances this slide takes before the presenter moves on.
    public var revealCount: Int {
        switch kind {
        case .bullets: return max(1, bullets?.count ?? 1)
        case .files: return max(1, files?.count ?? 1)
        case .diagram: return max(1, diagramSteps?.count ?? 1)
        default: return 1
        }
    }
}

/// What a document in the library is for.
///
/// A change plan says what to do to the code. An explanation teaches a concept
/// that already exists in the code.
public enum PlanKind: String, Codable, Sendable, CaseIterable {
    case change
    case explanation
}

public struct Plan: Codable, Identifiable, Sendable, Hashable {
    public var id: UUID
    /// Optional, so every `plan.json` written before this field existed still
    /// decodes. Read `purpose` instead of this.
    public var kind: PlanKind?
    public var title: String
    public var summary: String?
    /// Working directory of the Claude session that wrote the plan.
    public var project: String?
    public var createdAt: Date
    public var updatedAt: Date
    /// Starts at 1. `revise_plan` increments it and archives the previous copy.
    public var version: Int
    public var tags: [String]
    public var slides: [Slide]

    public init(
        id: UUID = UUID(),
        kind: PlanKind? = nil,
        title: String,
        summary: String? = nil,
        project: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        version: Int = 1,
        tags: [String] = [],
        slides: [Slide]
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.summary = summary
        self.project = project
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.version = version
        self.tags = tags
        self.slides = slides
    }

    /// What this document is for. A plan written before `kind` existed is a
    /// change plan.
    public var purpose: PlanKind { kind ?? .change }

    public func slide(id: UUID) -> Slide? {
        slides.first { $0.id == id }
    }

    /// Total advances to walk the whole plan.
    public var totalReveals: Int {
        slides.reduce(0) { $0 + $1.revealCount }
    }
}
