import Foundation

/// What a slide shows. The presenter picks a layout from this.
public enum SlideKind: String, Codable, Sendable, CaseIterable {
    case title
    case bullets
    case prose
    case diagram
    case code
    /// A question after the last slide. The bullets hold the choices.
    case quiz
}

/// The part a slide plays in the story of a change plan.
///
/// Barbara Minto's Pyramid Principle puts the problem before the answer. A
/// change plan tells its story in this order: the situation today, the
/// complication that makes it wrong, the resolution, and the risks of that
/// resolution.
public enum StoryBeat: String, Codable, Sendable, CaseIterable, Comparable {
    case situation
    case complication
    case resolution
    case risk

    /// The name the presenter shows as the chapter.
    public var label: String { rawValue.capitalized }

    public static func < (lhs: StoryBeat, rhs: StoryBeat) -> Bool {
        let order = allCases
        return order.firstIndex(of: lhs)! < order.firstIndex(of: rhs)!
    }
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
    /// Spoken narration. Falls back to `body`, then `bullets`, then `title`.
    public var notes: String?
    /// One spoken line per bullet, in order. The presenter speaks
    /// `stepNotes[i]` when it reveals bullet i.
    public var stepNotes: [String]?
    /// Walks a diagram one group of nodes at a time. One reveal per step.
    public var diagramSteps: [DiagramStep]?
    /// On a quiz slide, the index of the right choice in `bullets`.
    public var answer: Int?
    /// On a quiz slide, why the right choice is right. It shows with the answer.
    public var reason: String?
    /// On a quiz slide, the title of the slide that taught the point. A wrong
    /// answer offers a jump back to it.
    public var source: String?
    /// The part this slide plays in the story. Optional, so every plan written
    /// before beats existed still decodes. A quiz slide has none.
    public var beat: StoryBeat?
    /// The question this slide answers. Flow shows it above the title and
    /// speaks it first. Optional, so every plan written before questions
    /// existed still decodes.
    public var question: String?

    public init(
        id: UUID = UUID(),
        title: String,
        kind: SlideKind,
        body: String? = nil,
        bullets: [String]? = nil,
        mermaid: String? = nil,
        code: CodeBlock? = nil,
        notes: String? = nil,
        stepNotes: [String]? = nil,
        diagramSteps: [DiagramStep]? = nil,
        answer: Int? = nil,
        reason: String? = nil,
        source: String? = nil,
        beat: StoryBeat? = nil,
        question: String? = nil
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.body = body
        self.bullets = bullets
        self.mermaid = mermaid
        self.code = code
        self.notes = notes
        self.stepNotes = stepNotes
        self.diagramSteps = diagramSteps
        self.answer = answer
        self.reason = reason
        self.source = source
        self.beat = beat
        self.question = question
    }

    /// `files` is gone from the type, but an archived plan on disk still holds
    /// it, so the decoder still needs the key.
    private enum CodingKeys: String, CodingKey {
        case id, title, kind, body, bullets, mermaid, code, files, notes
        case stepNotes, diagramSteps, answer, reason, source, beat, question
    }

    /// Reads a slide written before the files kind went away.
    ///
    /// Every archived plan on disk still holds `"kind": "files"` and a list of
    /// paths. The paths become the bullets, so an old plan opens with its
    /// content rather than an empty slide.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try container.decode(String.self, forKey: .title)
        // An unknown kind reads as bullets, which every layout can draw.
        let raw = try container.decode(String.self, forKey: .kind)
        kind = SlideKind(rawValue: raw) ?? .bullets
        body = try container.decodeIfPresent(String.self, forKey: .body)
        let paths = try container.decodeIfPresent([String].self, forKey: .files)
        bullets = try container.decodeIfPresent([String].self, forKey: .bullets) ?? paths
        mermaid = try container.decodeIfPresent(String.self, forKey: .mermaid)
        code = try container.decodeIfPresent(CodeBlock.self, forKey: .code)
        notes = try container.decodeIfPresent(String.self, forKey: .notes)
        stepNotes = try container.decodeIfPresent([String].self, forKey: .stepNotes)
        diagramSteps = try container.decodeIfPresent([DiagramStep].self, forKey: .diagramSteps)
        answer = try container.decodeIfPresent(Int.self, forKey: .answer)
        reason = try container.decodeIfPresent(String.self, forKey: .reason)
        source = try container.decodeIfPresent(String.self, forKey: .source)
        // An unknown beat reads as none, so a newer plan still opens.
        beat = try container.decodeIfPresent(String.self, forKey: .beat).flatMap(StoryBeat.init(rawValue:))
        question = try container.decodeIfPresent(String.self, forKey: .question)
    }

    /// Writes every field but `files`, which no longer exists. The encoder is
    /// explicit because `CodingKeys` still carries that old key.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(kind, forKey: .kind)
        try container.encodeIfPresent(body, forKey: .body)
        try container.encodeIfPresent(bullets, forKey: .bullets)
        try container.encodeIfPresent(mermaid, forKey: .mermaid)
        try container.encodeIfPresent(code, forKey: .code)
        try container.encodeIfPresent(notes, forKey: .notes)
        try container.encodeIfPresent(stepNotes, forKey: .stepNotes)
        try container.encodeIfPresent(diagramSteps, forKey: .diagramSteps)
        try container.encodeIfPresent(answer, forKey: .answer)
        try container.encodeIfPresent(reason, forKey: .reason)
        try container.encodeIfPresent(source, forKey: .source)
        try container.encodeIfPresent(beat, forKey: .beat)
        try container.encodeIfPresent(question, forKey: .question)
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
    /// The first step says the question before its own line, so the listener
    /// knows what to listen for.
    public func narration(atStep step: Int) -> String? {
        let line = spokenLine(atStep: step)
        guard step == 0, let question, !question.isEmpty else { return line }
        guard let line, !line.isEmpty else { return question }
        return "\(question) \(line)"
    }

    /// The line the author wrote for one step, without the question.
    ///
    /// A slide with `stepNotes` or `diagramSteps` says one line per reveal, so
    /// the voice and the screen stay together. Everything else says its whole
    /// narration on the first step and nothing after that.
    public func spokenLine(atStep step: Int) -> String? {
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
        if let question { out.append(question) }
        if let body { out.append(body) }
        if let bullets { out.append(contentsOf: bullets) }
        if let code { out.append(code.text) }
        if let mermaid { out.append(mermaid) }
        if let notes { out.append(notes) }
        if let stepNotes { out.append(contentsOf: stepNotes) }
        if let diagramSteps { out.append(contentsOf: diagramSteps.compactMap(\.notes)) }
        if let reason { out.append(reason) }
        return out
    }

    /// How many advances this slide takes before the presenter moves on.
    public var revealCount: Int {
        switch kind {
        case .bullets: return max(1, bullets?.count ?? 1)
        case .diagram: return max(1, diagramSteps?.count ?? 1)
        // The first reveal asks the question. The second shows the answer.
        case .quiz: return 2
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

    /// The slides the presenter walks. The quiz is optional, so the listener
    /// can leave it out.
    public func slides(includingQuiz: Bool) -> [Slide] {
        includingQuiz ? slides : slides.filter { $0.kind != .quiz }
    }

    /// Total advances to walk the whole plan.
    public var totalReveals: Int {
        slides.reduce(0) { $0 + $1.revealCount }
    }
}
