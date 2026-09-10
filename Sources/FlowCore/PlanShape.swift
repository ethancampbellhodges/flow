import Foundation

/// Checks the parts of a plan's structure that a machine can count.
///
/// `SimplifiedEnglish` does this for the words. This does it for the shape: a
/// change plan needs a files slide, a sample of the code, and a picture of the
/// flow today and after the change. An explanation needs a diagram and the real
/// code it talks about.
///
/// Both checks only report. They never refuse a plan, because the rules that
/// need judgement — is this the right file, is this the right sample — live in
/// the skill, where a person and Claude can argue about them.
public enum PlanShape {

    /// A code slide shows the shape of an edit, not a whole file.
    public static let codeLineLimit = 20

    /// A bullet names a point. The spoken line explains it.
    public static let bulletWordLimit = 8

    /// More than this on one slide and the reader stops reading them.
    public static let bulletLimit = 5

    public struct Finding: Sendable, Hashable {
        public let message: String
        /// Extra lines printed under the message, one per item.
        public let detail: [String]

        public init(message: String, detail: [String] = []) {
            self.message = message
            self.detail = detail
        }
    }

    // MARK: Checking

    public static func findings(in plan: Plan) -> [Finding] {
        var found: [Finding] = []
        found += structure(of: plan)
        found += longCode(in: plan)
        found += missingPaths(in: plan)
        found += crowdedSlides(in: plan)
        found += longBullets(in: plan)
        found += missingStepNotes(in: plan)
        found += driftingStepNotes(in: plan)
        found += diagramWalk(in: plan)
        return found
    }

    private static func structure(of plan: Plan) -> [Finding] {
        var found: [Finding] = []
        let diagrams = plan.slides.filter { $0.kind == .diagram }.count
        let hasFiles = plan.slides.contains { $0.kind == .files }
        let hasCode = plan.slides.contains { $0.kind == .code }

        if plan.slides.first?.kind != .title {
            found.append(Finding(message: "No title slide first. Open with a title slide that names the subject."))
        }
        switch plan.purpose {
        case .change:
            if !hasFiles {
                found.append(Finding(message: "No files slide. Name the paths you change."))
            }
            if !hasCode {
                found.append(Finding(message: "No code slide. Show one sample edit, \(codeLineLimit) lines at most."))
            }
            if diagrams == 0 {
                found.append(Finding(message: "No diagram. Draw the flow today and after the change."))
            } else if diagrams == 1 {
                found.append(Finding(message: "Only one diagram. Draw the flow today and after the change."))
            }
        case .explanation:
            if diagrams == 0 {
                found.append(Finding(message: "No diagram. Draw the parts and the calls between them."))
            }
            if !hasCode {
                found.append(Finding(message: "No code slide. Show the real function or type."))
            }
            if !hasFiles {
                found.append(Finding(message: "No files slide. Name the files that hold the concept."))
            }
        }
        return found
    }

    // MARK: The narration matches the slide

    /// Slides with more points than a viewer holds at once.
    private static func crowdedSlides(in plan: Plan) -> [Finding] {
        let crowded = plan.slides.compactMap { slide -> String? in
            guard let bullets = slide.bullets, bullets.count > bulletLimit else { return nil }
            return "\(slide.title): \(bullets.count) bullets"
        }
        guard !crowded.isEmpty else { return [] }
        return [Finding(
            message: "Slides with more than \(bulletLimit) bullets. Split them:",
            detail: crowded
        )]
    }

    /// Bullets written as sentences. A bullet names the point; the spoken line
    /// explains it.
    private static func longBullets(in plan: Plan) -> [Finding] {
        var long: [String] = []
        for slide in plan.slides {
            for bullet in slide.bullets ?? [] where words(in: bullet).count > bulletWordLimit {
                long.append("\(slide.title): \(bullet)")
            }
        }
        guard !long.isEmpty else { return [] }
        return [Finding(
            message: "Bullets longer than \(bulletWordLimit) words. Cut each to a phrase and move the rest into its stepNotes line:",
            detail: long
        )]
    }

    /// A revealed slide with no line per item speaks one blob over every
    /// reveal, so the voice runs ahead of the screen.
    private static func missingStepNotes(in plan: Plan) -> [Finding] {
        var wrong: [String] = []
        for slide in plan.slides {
            let items = slide.bullets ?? slide.files
            guard let items, !items.isEmpty else { continue }
            let lines = slide.stepNotes ?? []
            let noun = items.count == 1 ? "item" : "items"
            if lines.isEmpty {
                wrong.append("\(slide.title): no stepNotes for \(items.count) \(noun)")
            } else if lines.count != items.count {
                wrong.append("\(slide.title): \(lines.count) stepNotes for \(items.count) \(noun)")
            }
        }
        guard !wrong.isEmpty else { return [] }
        return [Finding(
            message: "Write one stepNotes line for every bullet or file, in the same order:",
            detail: wrong
        )]
    }

    /// A spoken line that shares no word with its bullet has drifted off the
    /// point. That is what makes a slide hard to follow.
    private static func driftingStepNotes(in plan: Plan) -> [Finding] {
        var drifting: [String] = []
        for slide in plan.slides {
            guard let items = slide.bullets, let lines = slide.stepNotes else { continue }
            for (index, item) in items.enumerated() {
                guard index < lines.count else { continue }
                let bulletWords = contentWords(in: item)
                guard !bulletWords.isEmpty else { continue }
                if bulletWords.isDisjoint(with: contentWords(in: lines[index])) {
                    drifting.append("\(slide.title): \"\(item)\" -> \"\(lines[index])\"")
                }
            }
        }
        guard !drifting.isEmpty else { return [] }
        return [Finding(
            message: "Spoken lines that share no word with their bullet. Open each line with the bullet's own words:",
            detail: drifting
        )]
    }

    /// A diagram the reader has to take in at once, and steps that name a node
    /// the picture does not hold.
    private static func diagramWalk(in plan: Plan) -> [Finding] {
        var found: [Finding] = []
        let unwalked = plan.slides
            .filter { $0.kind == .diagram && ($0.diagramSteps?.isEmpty ?? true) }
            .map(\.title)
        if !unwalked.isEmpty {
            found.append(Finding(
                message: "Diagram slides with no diagramSteps. Walk each one node by node:",
                detail: unwalked
            ))
        }

        var unknown: [String] = []
        for slide in plan.slides {
            guard let source = slide.mermaid, let steps = slide.diagramSteps else { continue }
            for node in steps.flatMap(\.nodes) where !source.contains(node) {
                unknown.append("\(slide.title): \(node)")
            }
        }
        if !unknown.isEmpty {
            found.append(Finding(
                message: "diagramSteps name nodes the Mermaid source does not hold:",
                detail: unknown
            ))
        }
        return found
    }

    /// Words, lowercased, with punctuation and Markdown marks stripped.
    private static func words(in text: String) -> [String] {
        text.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map { $0.lowercased() }
    }

    /// Words worth matching on. Short function words appear in every sentence,
    /// so they would hide real drift.
    private static func contentWords(in text: String) -> Set<String> {
        Set(words(in: text).filter { $0.count > 3 })
    }

    private static func longCode(in plan: Plan) -> [Finding] {
        let long = plan.slides.compactMap { slide -> String? in
            guard let code = slide.code else { return nil }
            let lines = code.text.split(separator: "\n", omittingEmptySubsequences: false).count
            guard lines > codeLineLimit else { return nil }
            return "\(slide.title): \(lines) lines"
        }
        guard !long.isEmpty else { return [] }
        return [Finding(
            message: "Code slides longer than \(codeLineLimit) lines. Show the shape, not the whole file:",
            detail: long
        )]
    }

    /// Reports paths that are not in the project. A new file is fine; the
    /// message asks the author to say which ones are new.
    private static func missingPaths(in plan: Plan) -> [Finding] {
        guard let project = plan.project, !project.isEmpty else { return [] }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: project, isDirectory: &isDirectory),
              isDirectory.boolValue else { return [] }

        let root = URL(fileURLWithPath: project)
        let paths = plan.slides.flatMap { $0.files ?? [] }
        let missing = paths.filter { path in
            let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : root.appendingPathComponent(path)
            return !FileManager.default.fileExists(atPath: url.path)
        }
        guard !missing.isEmpty else { return [] }
        return [Finding(
            message: "Paths not found in the project, mark them new if they are new:",
            detail: missing
        )]
    }

    // MARK: Reporting

    /// A note to hand back to Claude, or nil when the shape is already right.
    public static func report(for plan: Plan) -> String? {
        let found = findings(in: plan)
        guard !found.isEmpty else { return nil }

        let noun = plan.purpose == .change ? "a change plan" : "an explanation"
        var text = "This plan is missing \(found.count) thing\(found.count == 1 ? "" : "s") "
        text += "\(noun) needs.\n"
        for finding in found {
            text += "  - \(finding.message)\n"
            for line in finding.detail {
                text += "      \(line)\n"
            }
        }
        text += "\nAdd what is missing and call revise_plan."
        return text
    }
}
