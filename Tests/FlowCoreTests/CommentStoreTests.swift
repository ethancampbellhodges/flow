import Foundation
import Testing
@testable import FlowCore

@Suite struct CommentStoreTests {

    /// A comment whose quoted text survives a rewrite keeps its anchor.
    @Test func keepsACommentWhoseQuoteSurvives() throws {
        try withTemporaryFlowHome { paths in
            let plans = PlanStore(paths: paths)
            let comments = CommentStore(paths: paths)
            let plan = makePlan()
            try plans.create(plan)

            let comment = Comment(
                planID: plan.id, planVersion: 1, slideID: plan.slides[1].id,
                slideTitle: "Steps",
                anchor: .bullet(index: 1, quote: "Watch the folder"),
                text: "Use FSEvents, not polling."
            )
            try comments.add(comment)

            // The slide is rewritten, but the bullet text is still there.
            var slides = plan.slides
            slides[1] = Slide(
                id: plan.slides[1].id, title: "Steps", kind: .bullets,
                bullets: ["Write the store", "Watch the folder with FSEvents", "Speak the notes"]
            )
            let revised = try plans.revise(id: plan.id, slides: slides)
            let after = try comments.reanchor(planID: plan.id, to: revised)

            #expect(after[0].status == .open)
        }
    }

    /// The case that matters: the text is gone, so the comment is reported as
    /// orphaned rather than silently dropped.
    @Test func orphansACommentWhoseQuoteIsGone() throws {
        try withTemporaryFlowHome { paths in
            let plans = PlanStore(paths: paths)
            let comments = CommentStore(paths: paths)
            let plan = makePlan()
            try plans.create(plan)

            try comments.add(Comment(
                planID: plan.id, planVersion: 1, slideID: plan.slides[1].id,
                slideTitle: "Steps",
                anchor: .bullet(index: 1, quote: "Watch the folder"),
                text: "Use FSEvents, not polling."
            ))

            var slides = plan.slides
            slides[1] = Slide(
                id: plan.slides[1].id, title: "Steps", kind: .bullets,
                bullets: ["Write the store", "Speak the notes"]
            )
            let revised = try plans.revise(id: plan.id, slides: slides)
            let after = try comments.reanchor(planID: plan.id, to: revised)

            #expect(after.count == 1)
            #expect(after[0].status == .orphaned)
            #expect(after[0].text == "Use FSEvents, not polling.")
        }
    }

    @Test func reopensAnOrphanWhoseTextComesBack() throws {
        try withTemporaryFlowHome { paths in
            let plans = PlanStore(paths: paths)
            let comments = CommentStore(paths: paths)
            let plan = makePlan()
            try plans.create(plan)
            try comments.add(Comment(
                planID: plan.id, planVersion: 1, slideID: plan.slides[1].id,
                slideTitle: "Steps",
                anchor: .bullet(index: 1, quote: "Watch the folder"),
                text: "note", status: .orphaned
            ))

            let revised = try plans.revise(id: plan.id, slides: plan.slides)
            let after = try comments.reanchor(planID: plan.id, to: revised)

            #expect(after[0].status == .open)
        }
    }

    /// A whole-slide comment has no quote, so nothing can make it stale.
    @Test func aWholeSlideCommentNeverGoesStale() throws {
        try withTemporaryFlowHome { paths in
            let plans = PlanStore(paths: paths)
            let comments = CommentStore(paths: paths)
            let plan = makePlan()
            try plans.create(plan)
            try comments.add(Comment(
                planID: plan.id, planVersion: 1, slideID: plan.slides[0].id,
                slideTitle: "Overview", anchor: .slide, text: "Too long."
            ))

            var slides = plan.slides
            slides[0] = Slide(id: plan.slides[0].id, title: "Overview", kind: .prose, body: "Completely different.")
            let revised = try plans.revise(id: plan.id, slides: slides)
            let after = try comments.reanchor(planID: plan.id, to: revised)

            #expect(after[0].status == .open)
        }
    }

    /// A diagram comment stays anchored while the node id survives, which is
    /// why the skill tells Claude to keep node ids stable.
    @Test func diagramCommentFollowsAStableNodeID() throws {
        try withTemporaryFlowHome { paths in
            let plans = PlanStore(paths: paths)
            let comments = CommentStore(paths: paths)
            let plan = makePlan()
            try plans.create(plan)
            try comments.add(Comment(
                planID: plan.id, planVersion: 1, slideID: plan.slides[2].id,
                slideTitle: "Shape",
                anchor: .mermaidNode(id: "mcp", label: "flow-mcp"),
                text: "Show the comments path too."
            ))

            var slides = plan.slides
            // Same node id, relabelled, plus a new node.
            slides[2] = Slide(
                id: plan.slides[2].id, title: "Shape", kind: .diagram,
                mermaid: "graph TD\n  app[Flow app] --> mcp[MCP server]\n  mcp --> store[(files)]"
            )
            let revised = try plans.revise(id: plan.id, slides: slides)
            let after = try comments.reanchor(planID: plan.id, to: revised)

            #expect(after[0].status == .open)
        }
    }

    /// A comment follows its slide when a revision rebuilds it with a new id
    /// but the same title.
    @Test func followsASlideThatWasRebuiltWithANewID() throws {
        try withTemporaryFlowHome { paths in
            let plans = PlanStore(paths: paths)
            let comments = CommentStore(paths: paths)
            let plan = makePlan()
            try plans.create(plan)
            try comments.add(Comment(
                planID: plan.id, planVersion: 1, slideID: plan.slides[1].id,
                slideTitle: "Steps",
                anchor: .bullet(index: 0, quote: "Write the store"),
                text: "note"
            ))

            var slides = plan.slides
            slides[1] = Slide(title: "Steps", kind: .bullets, bullets: ["Write the store", "And more"])
            let revised = try plans.revise(id: plan.id, slides: slides)
            let after = try comments.reanchor(planID: plan.id, to: revised)

            #expect(after[0].status == .open)
            #expect(after[0].slideID == slides[1].id)
        }
    }

    @Test func matchesAcrossReflowedWhitespace() {
        let slide = Slide(title: "T", kind: .prose, body: "the app\n  watches   the folder")
        #expect(CommentStore.anchorStillMatches(.selection(quote: "watches the folder"), in: slide))
        #expect(!CommentStore.anchorStillMatches(.selection(quote: "watches the file"), in: slide))
    }

    @Test func recordsRepliesAndReportsUnknownIDs() throws {
        try withTemporaryFlowHome { paths in
            let plans = PlanStore(paths: paths)
            let comments = CommentStore(paths: paths)
            let plan = makePlan()
            try plans.create(plan)
            let planID = plan.id
            let comment = Comment(
                planID: planID, planVersion: 1, slideID: plan.slides[1].id,
                slideTitle: "Steps", anchor: .slide, text: "note"
            )
            try comments.add(comment)

            let stranger = UUID()
            let unknown = try comments.apply(
                replies: [comment.id: "Split slide 2 in half.", stranger: "?"],
                status: .addressed,
                planID: planID
            )

            #expect(unknown == [stranger])
            let saved = comments.load(planID: planID)
            #expect(saved[0].status == .addressed)
            #expect(saved[0].reply == "Split slide 2 in half.")
            #expect(comments.openCount(planID: planID) == 0)
        }
    }

    @Test func leavesResolvedCommentsAlone() throws {
        try withTemporaryFlowHome { paths in
            let plans = PlanStore(paths: paths)
            let comments = CommentStore(paths: paths)
            let plan = makePlan()
            try plans.create(plan)
            try comments.add(Comment(
                planID: plan.id, planVersion: 1, slideID: plan.slides[1].id,
                slideTitle: "Steps",
                anchor: .bullet(index: 0, quote: "Write the store"),
                text: "note", status: .resolved
            ))

            let revised = try plans.revise(
                id: plan.id,
                slides: [Slide(title: "Nothing alike", kind: .prose, body: "x")]
            )
            let after = try comments.reanchor(planID: plan.id, to: revised)

            #expect(after[0].status == .resolved)
        }
    }
}
