import Foundation
import Testing
@testable import FlowCore

@Suite struct MarkdownBlocksTests {

    /// The bug this was written for: several paragraphs must stay several
    /// paragraphs, not run together into one.
    @Test func keepsParagraphsSeparate() {
        let blocks = MarkdownParser.blocks(from: """
            The first paragraph says one thing.

            The second paragraph says another.

            And a third.
            """)

        #expect(blocks == [
            .paragraph("The first paragraph says one thing."),
            .paragraph("The second paragraph says another."),
            .paragraph("And a third."),
        ])
    }

    /// A paragraph that is soft-wrapped across lines is still one paragraph.
    @Test func joinsSoftWrappedLines() {
        let blocks = MarkdownParser.blocks(from: """
            This sentence was wrapped
            across two lines in the source.

            This is a new paragraph.
            """)

        #expect(blocks == [
            .paragraph("This sentence was wrapped across two lines in the source."),
            .paragraph("This is a new paragraph."),
        ])
    }

    @Test func readsListsAsLists() {
        let blocks = MarkdownParser.blocks(from: """
            Before the list.

            - First
            - Second
            * Third

            1. One
            2) Two
            """)

        #expect(blocks == [
            .paragraph("Before the list."),
            .bullets(["First", "Second", "Third"]),
            .numbered(["One", "Two"]),
        ])
    }

    @Test func readsHeadingsAndQuotes() {
        let blocks = MarkdownParser.blocks(from: """
            # Title
            ### Smaller

            > A quoted line.
            """)

        #expect(blocks == [
            .heading(level: 1, text: "Title"),
            .heading(level: 3, text: "Smaller"),
            .quote("A quoted line."),
        ])
    }

    /// A hash without a space is a word, not a heading.
    @Test func doesNotTreatAHashtagAsAHeading() {
        #expect(MarkdownParser.blocks(from: "#notaheading") == [.paragraph("#notaheading")])
        #expect(MarkdownParser.headingLevel(of: "####### too many") == nil)
    }

    @Test func keepsCodeVerbatim() {
        let blocks = MarkdownParser.blocks(from: """
            Before.

            ```swift
            let a = 1
              let b = 2
            ```

            After.
            """)

        #expect(blocks == [
            .paragraph("Before."),
            .code(language: "swift", text: "let a = 1\n  let b = 2"),
            .paragraph("After."),
        ])
    }

    /// Content is never dropped, even when the markup is malformed.
    @Test func keepsContentFromAnUnterminatedFence() {
        let blocks = MarkdownParser.blocks(from: """
            ```
            still here
            """)
        #expect(blocks == [.code(language: "", text: "still here")])
    }

    @Test func handlesEmptyAndBlankInput() {
        #expect(MarkdownParser.blocks(from: "").isEmpty)
        #expect(MarkdownParser.blocks(from: "\n\n   \n").isEmpty)
    }

    @Test func saysWhatToSpeak() {
        #expect(MarkdownBlock.paragraph("Hello.").spokenText == "Hello.")
        #expect(MarkdownBlock.bullets(["One", "Two"]).spokenText == "One. Two")
        #expect(MarkdownBlock.code(language: "swift", text: "let a = 1").spokenText == nil)
    }
}

@Suite struct RealisticSlideBodyTests {

    /// The exact body used to check the fix on screen, so what the app renders
    /// stays pinned to what this asserts.
    @Test func parsesARealisticSlideBody() {
        let body = """
            The first paragraph states the problem plainly. It should stand on its own, with clear space beneath it.

            The second paragraph follows, separated by a real gap rather than running straight into the sentence above.

            Some structure inside a slide body:

            - A bulleted point
            - Another one, with `inline code` and **bold** text

            1. A numbered step
            2. And the step after it

            > A quoted aside, set off from the rest.

            ```swift
            let blocks = MarkdownParser.blocks(from: body)
            ```

            A closing paragraph after the code.
            """

        let blocks = MarkdownParser.blocks(from: body)

        #expect(blocks.count == 8)
        #expect(blocks[0] == .paragraph("The first paragraph states the problem plainly. It should stand on its own, with clear space beneath it."))
        #expect(blocks[1] == .paragraph("The second paragraph follows, separated by a real gap rather than running straight into the sentence above."))
        #expect(blocks[2] == .paragraph("Some structure inside a slide body:"))
        #expect(blocks[3] == .bullets(["A bulleted point", "Another one, with `inline code` and **bold** text"]))
        #expect(blocks[4] == .numbered(["A numbered step", "And the step after it"]))
        #expect(blocks[5] == .quote("A quoted aside, set off from the rest."))
        #expect(blocks[6] == .code(language: "swift", text: "let blocks = MarkdownParser.blocks(from: body)"))
        #expect(blocks[7] == .paragraph("A closing paragraph after the code."))
    }

    /// The regression in one line: this used to come back as a single block.
    @Test func twoParagraphsAreTwoBlocks() {
        let blocks = MarkdownParser.blocks(from: "First one.\n\nSecond one.")
        #expect(blocks.count == 2)
    }
}
