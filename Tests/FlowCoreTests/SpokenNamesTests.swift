import Foundation
import Testing
@testable import FlowCore

@Suite struct SpokenNamesTests {

    @Test func splitsCamelCaseIntoWords() {
        #expect(SpokenNames.words("PlanStore") == "Plan Store")
        #expect(SpokenNames.words("PresenterView") == "Presenter View")
        #expect(SpokenNames.words("Narrator") == "Narrator")
    }

    @Test func keepsKnownAcronymsWhole() {
        #expect(SpokenNames.words("JSON") == "JSON")
        #expect(SpokenNames.words("URL") == "URL")
        #expect(SpokenNames.words("MCPServer") == "MCP Server")
        #expect(SpokenNames.expand("The MCP tool reads JSON.") == "The MCP tool reads JSON.")
    }

    @Test func namesTheKindOfFile() {
        #expect(SpokenNames.expand("PlanWatcher.swift") == "the Plan Watcher class")
        #expect(SpokenNames.expand("plan.json holds it.") == "the plan file holds it.")
    }

    @Test func keepsOnlyTheLastPartOfAPath() {
        #expect(SpokenNames.expand("App/Flow/Presenter/PresenterView.swift")
            == "the Presenter View class")
        #expect(SpokenNames.expand("Sources/FlowCore/SpokenNames.swift")
            == "the Spoken Names class")
    }

    @Test func expandsToolNames() {
        #expect(SpokenNames.expand("Call present_plan again.") == "Call present plan again.")
        #expect(SpokenNames.expand("The flow-mcp binary") == "The flow M C P binary")
    }

    @Test func splitsLowerCamelCaseNames() {
        #expect(SpokenNames.expand("groupId") == "group I D")
        #expect(SpokenNames.expand("The getSets call") == "The get Sets call")
    }

    @Test func spellsShortPartsOut() {
        #expect(SpokenNames.words("groupId") == "group I D")
        #expect(SpokenNames.words("PlanUI") == "Plan U I")
        #expect(SpokenNames.spell(["group", "Id"]) == ["group", "I D"])
    }

    @Test func readsADottedChainAsOneName() {
        #expect(SpokenNames.expand("api.getSets") == "A P I dot get Sets")
        #expect(SpokenNames.dotted("store.planStore") == "store dot plan Store")
    }

    // The dotted rule runs after the file rules, so a file name survives it.
    @Test func keepsFileNamesAwayFromTheDottedRule() {
        #expect(SpokenNames.expand("PlanWatcher.swift") == "the Plan Watcher class")
        #expect(SpokenNames.expand("Sources/FlowCore/PlanWatcher.swift")
            == "the Plan Watcher class")
        #expect(SpokenNames.expand("plan.json holds it.") == "the plan file holds it.")
    }

    @Test func leavesPlainSentencesAlone() {
        let plain = "The voice reads a file name letter by letter."
        #expect(SpokenNames.expand(plain) == plain)
        // An abbreviation has one letter parts, so the dotted rule skips it.
        let short = "A rule, e.g. the dotted one, stays whole."
        #expect(SpokenNames.expand(short) == short)
    }
}
