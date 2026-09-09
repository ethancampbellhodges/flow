import Foundation
import Testing
@testable import FlowCore

/// Gives a test its own scratch library. Each test gets a fresh directory, so
/// the suite is safe to run in parallel and never touches the real library.
func withTemporaryFlowHome<T>(_ body: (FlowPaths) throws -> T) rethrows -> T {
    let paths = FlowPaths(root: URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("flow-tests-\(UUID().uuidString)", isDirectory: true))
    defer { try? FileManager.default.removeItem(at: paths.root) }
    try? paths.createDirectories()
    return try body(paths)
}

func makePlan(title: String = "Test plan") -> Plan {
    Plan(
        title: title,
        summary: "A plan for testing.",
        project: "/tmp/project",
        slides: [
            Slide(title: "Overview", kind: .title, body: "Why we are doing this."),
            Slide(title: "Steps", kind: .bullets, bullets: ["Write the store", "Watch the folder", "Speak the notes"]),
            Slide(title: "Shape", kind: .diagram, mermaid: "graph TD\n  app[Flow app] --> mcp[flow-mcp]"),
        ]
    )
}

@Suite struct PlanStoreTests {

    /// Dates go through a text format, so they come back to the millisecond,
    /// not to the bit. Everything else must survive exactly.
    @Test func roundTripsAPlan() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let plan = makePlan()
            try store.create(plan)

            let loaded = try store.load(id: plan.id)

            #expect(loaded.id == plan.id)
            #expect(loaded.title == plan.title)
            #expect(loaded.summary == plan.summary)
            #expect(loaded.project == plan.project)
            #expect(loaded.tags == plan.tags)
            #expect(loaded.version == 1)
            #expect(loaded.slides == plan.slides)
            #expect(abs(loaded.createdAt.timeIntervalSince(plan.createdAt)) < 0.001)
            #expect(abs(loaded.updatedAt.timeIntervalSince(plan.updatedAt)) < 0.001)
        }
    }

    /// Two plans written inside the same second must still sort correctly,
    /// which is why the stored timestamps keep fractional seconds.
    @Test func keepsSubSecondOrdering() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let base = Date()
            let first = Plan(title: "First", createdAt: base, updatedAt: base, slides: makePlan().slides)
            let second = Plan(
                title: "Second",
                createdAt: base.addingTimeInterval(0.4),
                updatedAt: base.addingTimeInterval(0.4),
                slides: makePlan().slides
            )
            try store.create(first)
            try store.create(second)

            #expect(store.list().map(\.title) == ["Second", "First"])
        }
    }

    @Test func listsNewestFirst() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let older = Plan(title: "Older", updatedAt: Date(timeIntervalSince1970: 1_000), slides: makePlan().slides)
            let newer = Plan(title: "Newer", updatedAt: Date(timeIntervalSince1970: 2_000), slides: makePlan().slides)
            try store.create(older)
            try store.create(newer)

            #expect(store.list().map(\.title) == ["Newer", "Older"])
        }
    }

    @Test func reviseArchivesThePreviousVersion() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let plan = makePlan()
            try store.create(plan)

            let revised = try store.revise(
                id: plan.id,
                slides: [Slide(title: "Only slide", kind: .prose, body: "Rewritten.")]
            )

            #expect(revised.version == 2)
            #expect(revised.slides.count == 1)

            let archived = store.archivedVersions(of: plan.id)
            #expect(archived.count == 1)
            #expect(archived[0].version == 1)
            #expect(archived[0].slides.count == 3)
        }
    }

    @Test func rejectsAnEmptyPlan() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            #expect(throws: PlanStoreError.self) {
                try store.create(Plan(title: "Empty", slides: []))
            }
        }
    }

    @Test func deleteRemovesVersionsAndComments() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let comments = CommentStore(paths: paths)
            let plan = makePlan()
            try store.create(plan)
            try store.revise(id: plan.id, slides: plan.slides)
            try comments.add(Comment(
                planID: plan.id, planVersion: 1, slideID: plan.slides[1].id,
                slideTitle: "Steps", anchor: .slide, text: "note"
            ))

            try store.delete(id: plan.id)

            #expect(store.url(for: plan.id) == nil)
            #expect(comments.load(planID: plan.id).isEmpty)
            #expect(!FileManager.default.fileExists(atPath: paths.versionsDirectory(for: plan.id).path))
        }
    }

    @Test func findsAPlanEvenAfterItsFileIsRenamed() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let plan = makePlan()
            let url = try store.create(plan)
            let renamed = url.deletingLastPathComponent()
                .appendingPathComponent("hand-renamed" + PlanStore.idMarker(plan.id))
            try FileManager.default.moveItem(at: url, to: renamed)

            #expect(try store.load(id: plan.id).title == plan.title)
        }
    }

    @Test(arguments: [
        ("Add the review loop", "add-the-review-loop"),
        ("  Spaces   everywhere  ", "spaces-everywhere"),
        ("Café / naïve?", "cafe-naive"),
        ("!!!", "plan"),
    ])
    func makesReadableSlugs(input: String, expected: String) {
        #expect(PlanStore.slug(input) == expected)
    }

    @Test func countsRevealsPerSlide() {
        let plan = makePlan()
        // title(1) + bullets(3) + diagram(1)
        #expect(plan.totalReveals == 5)
    }

    @Test func narrationFallsBackWhenNotesAreMissing() {
        let withNotes = Slide(title: "T", kind: .prose, body: "Body.", notes: "Spoken.")
        #expect(withNotes.narration == "Spoken.")

        let withBody = Slide(title: "T", kind: .prose, body: "Body.")
        #expect(withBody.narration == "Body.")

        let bare = Slide(title: "Just a title", kind: .title)
        #expect(bare.narration == "Just a title")
    }
}
