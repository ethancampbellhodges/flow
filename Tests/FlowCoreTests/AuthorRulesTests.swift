import Foundation
import Testing
@testable import FlowCore

/// The skill is the one copy of the author rules that cannot read
/// `AuthorRules`, because it is Markdown. These tests keep it in step.
@Suite struct AuthorRulesTests {

    private var skill: String {
        get throws {
            let url = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .appendingPathComponent("../../skill/flow/SKILL.md")
                .standardized
            return try String(contentsOf: url, encoding: .utf8)
        }
    }

    /// The skill wraps its lines, so the compare ignores how the space falls.
    private func flattened(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    @Test func theSkillHoldsEveryRuleWordForWord() throws {
        let text = flattened(try skill)
        for rule in AuthorRules.all {
            // A plain Bool keeps the failure short. The whole skill is long.
            let holds = text.contains(flattened(rule))
            #expect(holds, "SKILL.md no longer holds: \(rule.prefix(60))…")
        }
    }

    /// The JSON block under "### The template".
    private func template() throws -> Plan {
        let text = try skill
        let heading = try #require(text.range(of: "### The template"))
        let open = try #require(text.range(of: "```json\n", range: heading.upperBound..<text.endIndex))
        let close = try #require(text.range(of: "\n```", range: open.upperBound..<text.endIndex))
        let json = Data(text[open.upperBound..<close.lowerBound].utf8)

        struct Arguments: Decodable {
            let title: String
            let slides: [Slide]
        }
        let arguments = try JSONDecoder().decode(Arguments.self, from: json)
        return Plan(kind: .change, title: arguments.title, slides: arguments.slides)
    }

    @Test func theTemplatePassesTheShapeCheck() throws {
        let plan = try template()
        #expect(PlanShape.findings(in: plan).map(\.message) == [])
    }

    @Test func theTemplateKeepsItsSentencesShort() throws {
        let plan = try template()
        #expect(SimplifiedEnglish.findings(in: plan).map(\.message) == [])
    }

    @Test func theTemplateTellsTheWholeStory() throws {
        let beats = try template().slides.compactMap(\.beat)
        #expect(Set(beats) == Set(StoryBeat.allCases))
        #expect(beats == beats.sorted())
    }
}
