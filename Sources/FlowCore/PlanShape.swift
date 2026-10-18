import Foundation

/// Checks the parts of a plan's structure that a machine can count.
///
/// `SimplifiedEnglish` does this for the words. This does it for the shape: a
/// change plan needs a sample of the code, and a picture of the flow today and
/// after the change. An explanation needs a diagram and the real code it talks
/// about.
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

    /// A change plan ends with this many quiz questions. More than the top
    /// tempts the author to pad the plan with easy questions.
    public static let quizRange = 3...5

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
        found += crowdedSlides(in: plan)
        found += longBullets(in: plan)
        found += missingStepNotes(in: plan)
        found += driftingStepNotes(in: plan)
        found += diagramWalk(in: plan)
        found += flowcharts(in: plan)
        found += missingSignposts(in: plan)
        found += quiz(in: plan)
        found += storyArc(in: plan)
        found += questions(in: plan)
        return found
    }

    private static func structure(of plan: Plan) -> [Finding] {
        var found: [Finding] = []
        let diagrams = plan.slides.filter { $0.kind == .diagram }.count
        let hasCode = plan.slides.contains { $0.kind == .code }

        if plan.slides.first?.kind != .title {
            found.append(Finding(message: "No title slide first. Open with a title slide that names the subject."))
        }
        // A reader who does not know the subject needs it before the detail.
        let second = plan.slides.count > 1 ? plan.slides[1] : nil
        if let second, second.kind != .prose, second.kind != .bullets {
            found.append(Finding(
                message: "No context slide second. Follow the title with prose or bullets that say why this matters."
            ))
        }
        switch plan.purpose {
        case .change:
            if !endsWithRisks(plan) {
                found.append(Finding(
                    message: "No risks slide last. End with a slide titled Risks that names what could go wrong."
                ))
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
        }
        return found
    }

    /// A change plan ends on what could go wrong, so the reader leaves with it
    /// in mind. The quiz follows the risks, so it does not count here.
    private static func endsWithRisks(_ plan: Plan) -> Bool {
        guard let last = plan.slides(includingQuiz: false).last else { return false }
        return words(in: last.title).contains { $0.hasPrefix("risk") }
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

    /// A revealed slide with no line per bullet speaks one blob over every
    /// reveal, so the voice runs ahead of the screen.
    private static func missingStepNotes(in plan: Plan) -> [Finding] {
        var wrong: [String] = []
        for slide in plan.slides where slide.kind != .quiz {
            guard let items = slide.bullets, !items.isEmpty else { continue }
            let lines = slide.stepNotes ?? []
            let noun = items.count == 1 ? "bullet" : "bullets"
            if lines.isEmpty {
                wrong.append("\(slide.title): no stepNotes for \(items.count) \(noun)")
            } else if lines.count != items.count {
                wrong.append("\(slide.title): \(lines.count) stepNotes for \(items.count) \(noun)")
            }
        }
        guard !wrong.isEmpty else { return [] }
        return [Finding(
            message: "Write one stepNotes line for every bullet, in the same order:",
            detail: wrong
        )]
    }

    /// A spoken line that shares no word with its bullet has drifted off the
    /// point. That is what makes a slide hard to follow.
    private static func driftingStepNotes(in plan: Plan) -> [Finding] {
        var drifting: [String] = []
        // A quiz line asks or explains. It need not repeat a choice.
        for slide in plan.slides where slide.kind != .quiz {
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

    /// Reports a flowchart. A sequence diagram shows an order of calls far
    /// better, and most of what a plan explains has an order. A flowchart stays
    /// right for a structure that has none, so this only reports it.
    private static func flowcharts(in plan: Plan) -> [Finding] {
        let charts = plan.slides
            .filter { $0.kind == .diagram && MermaidSource.isFlowchart($0.mermaid ?? "") }
            .map(\.title)
        guard !charts.isEmpty else { return [] }
        return [Finding(
            message: "Flowchart diagrams. Use a sequence diagram unless the subject has no order:",
            detail: charts
        )]
    }

    /// Reports a first spoken line that only says the title again.
    ///
    /// A listener needs a signpost: the first line says what the slide covers,
    /// in words the title does not already hold.
    private static func missingSignposts(in plan: Plan) -> [Finding] {
        var flat: [String] = []
        for slide in plan.slides {
            // The question always adds words, so the check reads the line alone.
            guard let line = slide.spokenLine(atStep: 0), !line.isEmpty else { continue }
            let fresh = contentWords(in: line).subtracting(contentWords(in: slide.title))
            guard fresh.isEmpty else { continue }
            flat.append("\(slide.title): \"\(line)\"")
        }
        guard !flat.isEmpty else { return [] }
        return [Finding(
            message: "First spoken lines that only repeat the title. Open each slide with a signpost:",
            detail: flat
        )]
    }

    // MARK: The quiz

    /// The quiz closes a change plan: a few questions, after the last slide,
    /// each with a line that asks and a line that explains.
    private static func quiz(in plan: Plan) -> [Finding] {
        var found: [Finding] = []
        let questions = plan.slides.filter { $0.kind == .quiz }

        if plan.purpose == .change, !quizRange.contains(questions.count) {
            let have = questions.isEmpty ? "No quiz" : "\(questions.count) quiz slides"
            found.append(Finding(
                message: "\(have). End with \(quizRange.lowerBound) to \(quizRange.upperBound) quiz slides after the risks slide, on the important points only."
            ))
        }

        // Every quiz slide comes after the last slide that teaches.
        if let lastTaught = plan.slides.lastIndex(where: { $0.kind != .quiz }) {
            let early = plan.slides[..<lastTaught].filter { $0.kind == .quiz }.map(\.title)
            if !early.isEmpty {
                found.append(Finding(
                    message: "Quiz slides in the middle of the plan. Move each one after the last slide:",
                    detail: early
                ))
            }
        }

        let wrongLines = questions.compactMap { slide -> String? in
            let count = slide.stepNotes?.count ?? 0
            return count == 2 ? nil : "\(slide.title): \(count) stepNotes"
        }
        if !wrongLines.isEmpty {
            found.append(Finding(
                message: "Write two stepNotes lines on every quiz slide: one asks the question, one explains the answer:",
                detail: wrongLines
            ))
        }

        let titles = Set(plan.slides.map(\.title))
        let lost = questions.compactMap { slide -> String? in
            guard let source = slide.source, !titles.contains(source) else { return nil }
            return "\(slide.title): \(source)"
        }
        if !lost.isEmpty {
            found.append(Finding(
                message: "Quiz slides whose source names no slide title. Name the slide that teaches the point:",
                detail: lost
            ))
        }
        return found
    }

    // MARK: The story

    /// A change plan tells a story: the situation, the complication, the
    /// resolution, then the risks. Every slide but a quiz slide carries a
    /// beat, every beat appears, and no beat comes before one it follows.
    ///
    /// An explanation describes code that exists. It has no complication to
    /// resolve, so this check skips it.
    private static func storyArc(in plan: Plan) -> [Finding] {
        guard plan.purpose == .change else { return [] }
        var found: [Finding] = []
        let taught = plan.slides(includingQuiz: false)

        let untagged = taught.filter { $0.beat == nil }.map(\.title)
        if untagged.count == taught.count {
            found.append(Finding(
                message: "No story beats. Give each slide a beat: situation, complication, resolution or risk."
            ))
            return found
        }
        if !untagged.isEmpty {
            found.append(Finding(message: "Slides with no story beat. Give each one a beat:", detail: untagged))
        }

        let present = Set(taught.compactMap(\.beat))
        let missing = StoryBeat.allCases.filter { !present.contains($0) }.map(\.rawValue)
        if !missing.isEmpty {
            found.append(Finding(
                message: "Missing story beats. Tell the whole story, in order:",
                detail: missing
            ))
        }

        var furthest: StoryBeat?
        var early: [String] = []
        for slide in taught {
            guard let beat = slide.beat else { continue }
            if let furthest, beat < furthest {
                early.append("\(slide.title): \(beat.rawValue) after \(furthest.rawValue)")
            }
            furthest = max(furthest ?? beat, beat)
        }
        if !early.isEmpty {
            found.append(Finding(
                message: "Story beats out of order. Keep situation, complication, resolution, then risk:",
                detail: early
            ))
        }
        return found
    }

    // MARK: Questions

    /// Every slide answers a question, and says it first. A quiz slide
    /// already asks one, so it needs no other.
    private static func questions(in plan: Plan) -> [Finding] {
        let missing = plan.slides
            .filter { $0.kind != .quiz && ($0.question?.isEmpty ?? true) }
            .map(\.title)
        guard !missing.isEmpty else { return [] }
        return [Finding(
            message: "Slides with no question. Give each one the question it answers, high level first:",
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
