import Foundation
import Testing
@testable import FlowCore

@Suite struct MermaidSourceTests {

    private let sequence = """
        sequenceDiagram
          participant app as Flow app
          participant mcp as flow-mcp
          app->>mcp: asks for a plan
          mcp-->>app: the plan
        """

    @Test func namesTheKindOfDiagram() {
        #expect(MermaidSource.isSequence(sequence))
        #expect(!MermaidSource.isFlowchart(sequence))
        #expect(MermaidSource.isFlowchart("flowchart LR\n  a --> b"))
        #expect(MermaidSource.isFlowchart("graph TD\n  a --> b"))
        #expect(!MermaidSource.isFlowchart(""))
    }

    @Test func readsTheMessagesInOrder() {
        let messages = MermaidSource.messages(in: sequence)
        #expect(messages.count == 2)
        #expect(messages.first == MermaidSource.Message(from: "app", to: "mcp"))
        #expect(messages.last == MermaidSource.Message(from: "mcp", to: "app"))
    }

    /// A participant line and a note carry no arrow, so they are not messages.
    @Test func skipsTheLinesThatAreNotMessages() {
        let source = """
            sequenceDiagram
              participant a as A
              Note over a: a note
              activate a
              a->>a: the only message
            """
        #expect(MermaidSource.messages(in: source).count == 1)
    }

    @Test func readsNoMessagesFromAFlowchart() {
        #expect(MermaidSource.messages(in: "flowchart LR\n  a --> b").isEmpty)
    }

    // MARK: Participants

    @Test func readsTheParticipantsInOrder() {
        #expect(MermaidSource.participants(in: sequence) == ["app", "mcp"])
    }

    /// Mermaid creates an actor the first time a message names it.
    @Test func readsAnActorThatOnlyAMessageNames() {
        let source = """
            sequenceDiagram
              actor user as The user
              user->>app: opens a plan
            """
        #expect(MermaidSource.participants(in: source) == ["user", "app"])
    }

    @Test func readsNoParticipantsFromAFlowchart() {
        #expect(MermaidSource.participants(in: "flowchart LR\n  a --> b").isEmpty)
    }

    // MARK: Change

    @Test func findsTheNewActorAndTheNewArrow() {
        let after = """
            sequenceDiagram
              participant app as Flow app
              participant mcp as flow-mcp
              participant store as PlanStore
              app->>mcp: asks for a plan
              mcp->>store: reads the plan
              mcp-->>app: the plan
            """
        let change = MermaidSource.change(from: sequence, to: after)
        #expect(change.addedNodes == ["store"])
        #expect(change.addedMessages == [1])
    }

    /// A message compares only its two ends. This is a known limit.
    @Test func readsANewLabelOnAnOldArrowAsUnchanged() {
        let after = sequence.replacingOccurrences(of: "asks for a plan", with: "asks for two plans")
        #expect(MermaidSource.change(from: sequence, to: after).isEmpty)
    }
}
