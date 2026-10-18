import Foundation

/// Checks plan text against the parts of ASD-STE100 that can be measured.
///
/// Simplified Technical English has many rules; most of them — active voice,
/// one idea per sentence, approved vocabulary — need judgement, and a bad
/// automatic check is worse than none. Sentence length is different: the
/// standard gives hard limits, and a machine can count words exactly.
///
/// So this reports only what it can be sure of, and `present_plan` passes the
/// findings back so Claude can shorten the sentences itself. The rest of the
/// standard lives in the skill, where it belongs.
public enum SimplifiedEnglish {

    /// Instructions: a maximum of 20 words. Bullets and file notes are read as
    /// instructions.
    public static let instructionWordLimit = 20

    /// Descriptive text: a maximum of 25 words. Prose and spoken narration.
    public static let descriptionWordLimit = 25

    public struct Finding: Sendable, Hashable {
        public let slideTitle: String
        /// Where on the slide, for a message a person can act on.
        public let field: String
        public let sentence: String
        public let wordCount: Int
        public let limit: Int

        public var message: String {
            "\(slideTitle) · \(field): \(wordCount) words, limit \(limit) — “\(sentence)”"
        }
    }

    public static func findings(in plan: Plan) -> [Finding] {
        plan.slides.flatMap { findings(in: $0) }
    }

    public static func findings(in slide: Slide) -> [Finding] {
        var found: [Finding] = []

        for (index, bullet) in (slide.bullets ?? []).enumerated() {
            found += check(bullet, slide: slide, field: "bullet \(index + 1)", limit: instructionWordLimit)
        }
        if let question = slide.question {
            found += check(question, slide: slide, field: "question", limit: descriptionWordLimit)
        }
        if let body = slide.body {
            found += check(body, slide: slide, field: "body", limit: descriptionWordLimit)
        }
        if let notes = slide.notes {
            found += check(notes, slide: slide, field: "notes", limit: descriptionWordLimit)
        }
        for (index, line) in (slide.stepNotes ?? []).enumerated() {
            found += check(line, slide: slide, field: "stepNotes \(index + 1)", limit: descriptionWordLimit)
        }
        for (index, step) in (slide.diagramSteps ?? []).enumerated() {
            guard let line = step.notes else { continue }
            found += check(line, slide: slide, field: "diagramSteps \(index + 1)", limit: descriptionWordLimit)
        }
        // Code and diagram source are not prose, and file paths are not
        // sentences, so none of them are checked.
        return found
    }

    private static func check(_ text: String, slide: Slide, field: String, limit: Int) -> [Finding] {
        sentences(in: text).compactMap { sentence in
            let count = wordCount(of: sentence)
            guard count > limit else { return nil }
            return Finding(
                slideTitle: slide.title,
                field: field,
                sentence: sentence,
                wordCount: count,
                limit: limit
            )
        }
    }

    /// Splits on sentence-ending punctuation. A trailing fragment counts too,
    /// since a long line with no full stop is exactly what the limit is for.
    static func sentences(in text: String) -> [String] {
        var out: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if character == "." || character == "!" || character == "?" || character == ";" {
                let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { out.append(trimmed) }
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { out.append(tail) }
        return out
    }

    /// Counts words, ignoring markdown punctuation so `**this**` is one word.
    static func wordCount(of sentence: String) -> Int {
        sentence
            .split(whereSeparator: { $0.isWhitespace })
            .filter { piece in
                piece.contains { $0.isLetter || $0.isNumber }
            }
            .count
    }

    /// A note to hand back to Claude, or nil when the text already complies.
    public static func report(for plan: Plan) -> String? {
        let found = findings(in: plan)
        guard !found.isEmpty else { return nil }
        var text = "\(found.count) sentence(s) are longer than Simplified Technical English allows.\n"
        text += "Rewrite them as shorter sentences, one idea each, and call revise_plan:\n"
        text += found.prefix(12).map { "  - \($0.message)" }.joined(separator: "\n")
        if found.count > 12 {
            text += "\n  …and \(found.count - 12) more."
        }
        return text
    }
}
