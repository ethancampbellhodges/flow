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

    /// Every `plan.json` written before `kind` existed must still load, and
    /// must read as a change plan.
    @Test func loadsAPlanWrittenWithoutAKind() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let json = """
                {
                  "id": "\(UUID().uuidString)",
                  "title": "Written by an older build",
                  "createdAt": "2026-01-02T03:04:05.000Z",
                  "updatedAt": "2026-01-02T03:04:05.000Z",
                  "version": 1,
                  "tags": [],
                  "slides": [
                    { "id": "\(UUID().uuidString)", "title": "Overview", "kind": "title", "body": "Why." }
                  ]
                }
                """
            let file = paths.root.appendingPathComponent("old-plan.json")
            try Data(json.utf8).write(to: file)

            let loaded = try store.load(from: file)

            #expect(loaded.kind == nil)
            #expect(loaded.purpose == .change)
            #expect(loaded.title == "Written by an older build")
        }
    }

    /// An explanation keeps its kind through a write and a revision.
    @Test func keepsTheKindThroughARevision() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            var plan = makePlan(title: "How it works")
            plan.kind = .explanation
            try store.create(plan)

            let reloaded = try store.load(id: plan.id)
            #expect(reloaded.purpose == .explanation)

            let revised = try store.revise(id: plan.id, slides: plan.slides)
            #expect(revised.purpose == .explanation)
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

            // versions/ holds every version, current one included, so the
            // folder is the complete record on its own.
            let archived = store.archivedVersions(of: plan.id)
            #expect(archived.map(\.version) == [1, 2])
            #expect(archived[0].slides.count == 3)
            #expect(archived[1].slides.count == 1)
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

            #expect(paths.folder(for: plan.id) == nil)
            #expect(comments.load(planID: plan.id).isEmpty)
            #expect(store.list().isEmpty)
        }
    }

    @Test func findsAPlanEvenAfterItsFolderIsRenamed() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let plan = makePlan()
            let folder = try store.create(plan)
            let renamed = folder.url.deletingLastPathComponent()
                .appendingPathComponent("hand-renamed" + FlowPaths.idMarker(plan.id))
            try FileManager.default.moveItem(at: folder.url, to: renamed)

            #expect(try store.load(id: plan.id).title == plan.title)
        }
    }

    /// Everything about one plan lives in one folder, so it can be copied,
    /// backed up or moved on its own.
    @Test func keepsEverythingForOnePlanInOneFolder() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let comments = CommentStore(paths: paths)
            let plan = makePlan()
            let folder = try store.create(plan)

            try comments.add(Comment(
                planID: plan.id, planVersion: 1, slideID: plan.slides[1].id,
                slideTitle: "Steps", anchor: .slide, text: "note"
            ))
            try store.revise(id: plan.id, slides: plan.slides)

            let manager = FileManager.default
            #expect(manager.fileExists(atPath: folder.planFile.path))
            #expect(manager.fileExists(atPath: folder.markdownFile.path))
            #expect(manager.fileExists(atPath: folder.commentsFile.path))
            #expect(manager.fileExists(atPath: folder.historyFile.path))
            #expect(manager.fileExists(atPath: folder.versionFile(1).path))
            #expect(manager.fileExists(atPath: folder.versionFile(2).path))

            // Nothing about this plan is stored outside its folder.
            let atRoot = try manager.contentsOfDirectory(atPath: paths.plans.path)
            #expect(atRoot == [folder.url.lastPathComponent])
        }
    }

    @Test func writesAReadableMarkdownMirror() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let plan = makePlan()
            let folder = try store.create(plan)

            let markdown = try String(contentsOf: folder.markdownFile, encoding: .utf8)
            #expect(markdown.contains("# Test plan"))
            #expect(markdown.contains("## 2. Steps"))
            #expect(markdown.contains("- Watch the folder"))
            #expect(markdown.contains("```mermaid"))
        }
    }

    @Test(arguments: [
        ("Add the review loop", "add-the-review-loop"),
        ("  Spaces   everywhere  ", "spaces-everywhere"),
        ("Café / naïve?", "cafe-naive"),
        ("!!!", "plan"),
    ])
    func makesReadableSlugs(input: String, expected: String) {
        #expect(FlowPaths.slug(input) == expected)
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

    /// A plan written before the per-step narration existed must still load and
    /// still present, with one spoken passage per slide.
    @Test func loadsAPlanWrittenWithoutStepNotes() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let json = """
                {
                  "id": "\(UUID().uuidString)",
                  "title": "Written by an older build",
                  "createdAt": "2026-01-02T03:04:05.000Z",
                  "updatedAt": "2026-01-02T03:04:05.000Z",
                  "version": 1,
                  "tags": [],
                  "slides": [
                    {
                      "id": "\(UUID().uuidString)",
                      "title": "Three steps",
                      "kind": "bullets",
                      "bullets": ["One", "Two"],
                      "notes": "The app does one thing, then the other."
                    }
                  ]
                }
                """
            let file = paths.root.appendingPathComponent("older-plan.json")
            try Data(json.utf8).write(to: file)

            let slide = try store.load(from: file).slides[0]

            #expect(slide.stepNotes == nil)
            #expect(slide.diagramSteps == nil)
            #expect(slide.revealCount == 2)
            #expect(slide.narration(atStep: 0) == "The app does one thing, then the other.")
            #expect(slide.narration(atStep: 1) == nil)
        }
    }

    @Test func roundTripsStepNotesAndDiagramSteps() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let plan = Plan(
                kind: .change,
                title: "Sync the narration",
                slides: [
                    Slide(
                        title: "Three steps",
                        kind: .bullets,
                        bullets: ["Pin a comment"],
                        stepNotes: ["Pin a comment first."]
                    ),
                    Slide(
                        title: "Today",
                        kind: .diagram,
                        mermaid: "graph LR\n  app[App] --> plans[(plans)]",
                        diagramSteps: [DiagramStep(nodes: ["app"], notes: "The app reads the plan.")]
                    ),
                ]
            )
            try store.create(plan)

            let loaded = try store.load(id: plan.id)

            #expect(loaded.slides[0].stepNotes == ["Pin a comment first."])
            #expect(loaded.slides[1].diagramSteps?.first?.nodes == ["app"])
            #expect(loaded.slides[1].diagramSteps?.first?.notes == "The app reads the plan.")
        }
    }
}

@Suite struct HistoryTests {

    /// The history log is the record of what happened to a plan. It is
    /// append-only, and nothing that ever happened is rewritten.
    @Test func recordsTheWholeLifeOfAPlan() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let comments = CommentStore(paths: paths)
            let plan = makePlan()
            try store.create(plan)

            let comment = Comment(
                planID: plan.id, planVersion: 1, slideID: plan.slides[1].id,
                slideTitle: "Steps",
                anchor: .bullet(index: 1, quote: "Watch the folder"),
                text: "Use FSEvents."
            )
            try comments.add(comment)

            var slides = plan.slides
            slides[1] = Slide(
                id: plan.slides[1].id, title: "Steps", kind: .bullets,
                bullets: ["Write the store", "Watch the folder with FSEvents"]
            )
            slides.append(Slide(title: "Testing", kind: .prose, body: "How we check it."))
            let revised = try store.revise(id: plan.id, slides: slides)
            try comments.reanchor(planID: plan.id, to: revised)
            try comments.apply(replies: [comment.id: "Switched to FSEvents."], status: .addressed, planID: plan.id)

            let kinds = store.history(of: plan.id).map(\.kind)
            #expect(kinds.contains(.created))
            #expect(kinds.contains(.commentAdded))
            #expect(kinds.contains(.revised))
            #expect(kinds.contains(.slideChanged))
            #expect(kinds.contains(.slideAdded))
            #expect(kinds.contains(.commentAnswered))

            let answered = store.history(of: plan.id).first { $0.kind == .commentAnswered }
            #expect(answered?.detail == "Switched to FSEvents.")
            #expect(answered?.commentID == comment.id)
        }
    }

    @Test func recordsWhenARevisionOrphansAComment() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let comments = CommentStore(paths: paths)
            let plan = makePlan()
            try store.create(plan)
            try comments.add(Comment(
                planID: plan.id, planVersion: 1, slideID: plan.slides[1].id,
                slideTitle: "Steps",
                anchor: .bullet(index: 1, quote: "Watch the folder"),
                text: "note"
            ))

            var slides = plan.slides
            slides[1] = Slide(id: plan.slides[1].id, title: "Steps", kind: .bullets, bullets: ["Something else"])
            let revised = try store.revise(id: plan.id, slides: slides)
            try comments.reanchor(planID: plan.id, to: revised)

            #expect(store.history(of: plan.id).contains { $0.kind == .commentOrphaned })
        }
    }

    /// Old entries are never rewritten when new ones arrive.
    @Test func appendsWithoutRewritingEarlierEntries() throws {
        try withTemporaryFlowHome { paths in
            let store = PlanStore(paths: paths)
            let plan = makePlan()
            let folder = try store.create(plan)

            let first = store.history(of: plan.id)
            try store.revise(id: plan.id, slides: plan.slides)
            let second = store.history(of: plan.id)

            #expect(second.count > first.count)
            #expect(Array(second.prefix(first.count)).map(\.id) == first.map(\.id))

            // It really is one JSON object per line.
            let text = try String(contentsOf: folder.historyFile, encoding: .utf8)
            let lines = text.split(separator: "\n")
            #expect(lines.count == second.count)
            #expect(lines.allSatisfy { $0.hasPrefix("{") && $0.hasSuffix("}") })
        }
    }
}
