import Foundation
import Testing
@testable import FlowCore

@Suite struct SimplifiedEnglishTests {

    @Test func acceptsShortSentences() {
        let slide = Slide(
            title: "Steps",
            kind: .bullets,
            bullets: ["Write the store first.", "Then watch the folder."],
            notes: "Start with the store. Then watch the folder for changes."
        )
        #expect(SimplifiedEnglish.findings(in: slide).isEmpty)
    }

    /// A bullet is an instruction, so the limit is 20 words.
    @Test func flagsALongBullet() {
        let long = "Write the store and then watch the folder and also speak the notes "
            + "and remember to handle every possible error case along the way."
        let slide = Slide(title: "Steps", kind: .bullets, bullets: [long])

        let found = SimplifiedEnglish.findings(in: slide)
        #expect(found.count == 1)
        #expect(found[0].limit == SimplifiedEnglish.instructionWordLimit)
        #expect(found[0].wordCount > 20)
        #expect(found[0].field == "bullet 1")
    }

    /// Narration is descriptive, so it gets 25 words.
    @Test func allowsMoreWordsInDescriptions() {
        let twentyThree = Array(repeating: "word", count: 23).joined(separator: " ") + "."
        let asNotes = Slide(title: "T", kind: .prose, notes: twentyThree)
        let asBullet = Slide(title: "T", kind: .bullets, bullets: [twentyThree])

        #expect(SimplifiedEnglish.findings(in: asNotes).isEmpty)
        #expect(SimplifiedEnglish.findings(in: asBullet).count == 1)
    }

    /// A long line with no full stop is exactly what the limit exists for, so
    /// it must not slip through as "no sentences".
    @Test func countsATrailingFragment() {
        let long = Array(repeating: "word", count: 30).joined(separator: " ")
        let slide = Slide(title: "T", kind: .prose, body: long)
        #expect(SimplifiedEnglish.findings(in: slide).count == 1)
    }

    @Test func splitsOnEveryTerminator() {
        let sentences = SimplifiedEnglish.sentences(in: "One. Two! Three? Four; Five")
        #expect(sentences.count == 5)
    }

    /// Markdown emphasis is not extra words, and a lone dash is not a word.
    @Test func countsWordsNotPunctuation() {
        #expect(SimplifiedEnglish.wordCount(of: "**Write** the store — now.") == 4)
        #expect(SimplifiedEnglish.wordCount(of: "a b c") == 3)
        #expect(SimplifiedEnglish.wordCount(of: "   ") == 0)
    }

    /// Diagrams, code and paths are not prose and must never be flagged.
    @Test func ignoresCodeDiagramsAndPaths() {
        let mermaid = Slide(
            title: "Shape",
            kind: .diagram,
            mermaid: "graph LR\n  a[A very long node label that goes on and on and on and on] --> b[B]"
        )
        let code = Slide(
            title: "Code",
            kind: .code,
            code: CodeBlock(language: "swift", text: Array(repeating: "let x = 1", count: 30).joined(separator: "; "))
        )
        let files = Slide(
            title: "Files",
            kind: .bullets,
            bullets: Array(repeating: "Sources/FlowCore/AVeryLongFileNameIndeed.swift", count: 30)
        )
        #expect(SimplifiedEnglish.findings(in: mermaid).isEmpty)
        #expect(SimplifiedEnglish.findings(in: code).isEmpty)
        #expect(SimplifiedEnglish.findings(in: files).isEmpty)
    }

    @Test func reportsNothingForACompliantPlan() {
        let plan = Plan(title: "Fine", slides: [
            Slide(title: "Overview", kind: .title, body: "This plan is short."),
        ])
        #expect(SimplifiedEnglish.report(for: plan) == nil)
    }

    @Test func reportNamesTheSlideAndTheField() {
        let long = Array(repeating: "word", count: 30).joined(separator: " ") + "."
        let plan = Plan(title: "Wordy", slides: [
            Slide(title: "Steps", kind: .bullets, bullets: [long]),
        ])
        let report = SimplifiedEnglish.report(for: plan)
        #expect(report?.contains("Steps") == true)
        #expect(report?.contains("bullet 1") == true)
        #expect(report?.contains("revise_plan") == true)
    }
}
