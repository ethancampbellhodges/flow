import Foundation
import Testing
@testable import FlowCore

@Suite struct PlanShapeTests {

    // MARK: Helpers

    private func title(_ text: String = "A change") -> Slide {
        Slide(title: text, kind: .title, body: "Short.")
    }

    private func diagram(_ text: String) -> Slide {
        Slide(
            title: text,
            kind: .diagram,
            mermaid: "graph LR\n  a[A] --> b[B]",
            diagramSteps: [
                DiagramStep(nodes: ["a"], notes: "A starts the work."),
                DiagramStep(nodes: ["b"], notes: "B finishes the work."),
            ]
        )
    }

    private func code(lines: Int = 3) -> Slide {
        Slide(
            title: "Sample edit",
            kind: .code,
            code: CodeBlock(language: "swift", text: Array(repeating: "let x = 1", count: lines).joined(separator: "\n"))
        )
    }

    private func files(_ paths: [String]) -> Slide {
        Slide(
            title: "Files",
            kind: .files,
            files: paths,
            stepNotes: paths.map { "The plan edits \($0). It is a small edit." }
        )
    }

    /// A change plan with everything the shape check asks for.
    private func completeChangePlan(project: String? = nil, paths: [String] = ["a.swift"]) -> Plan {
        Plan(
            kind: .change,
            title: "A change",
            project: project,
            slides: [title(), diagram("Today"), diagram("After"), code(), files(paths)]
        )
    }

    // MARK: Change plans

    @Test func acceptsACompleteChangePlan() {
        #expect(PlanShape.findings(in: completeChangePlan()).isEmpty)
        #expect(PlanShape.report(for: completeChangePlan()) == nil)
    }

    @Test func asksForFilesCodeAndTwoDiagrams() {
        let plan = Plan(kind: .change, title: "Thin", slides: [title(), diagram("Today")])
        let report = PlanShape.report(for: plan)

        #expect(PlanShape.findings(in: plan).count == 3)
        #expect(report?.contains("No files slide") == true)
        #expect(report?.contains("No code slide") == true)
        #expect(report?.contains("Only one diagram") == true)
        #expect(report?.contains("change plan") == true)
    }

    @Test func asksForADiagramWhenThereIsNone() {
        let plan = Plan(kind: .change, title: "Flat", slides: [title(), code(), files(["a.swift"])])
        #expect(PlanShape.report(for: plan)?.contains("No diagram") == true)
    }

    /// A plan written before `kind` existed is a change plan, so it gets the
    /// change plan rules.
    @Test func treatsAPlanWithNoKindAsAChange() {
        let plan = Plan(title: "Old", slides: [title()])
        #expect(plan.purpose == .change)
        #expect(PlanShape.report(for: plan)?.contains("change plan") == true)
    }

    @Test func wantsATitleSlideFirst() {
        let plan = Plan(kind: .change, title: "No opening", slides: [
            diagram("Today"), diagram("After"), code(), files(["a.swift"]),
        ])
        #expect(PlanShape.report(for: plan)?.contains("No title slide first") == true)
    }

    // MARK: Explanations

    @Test func acceptsACompleteExplanation() {
        let plan = Plan(
            kind: .explanation,
            title: "How it works",
            slides: [title("How it works"), diagram("The parts"), code(), files(["a.swift"])]
        )
        #expect(PlanShape.findings(in: plan).isEmpty)
    }

    /// An explanation describes what exists, so one diagram is enough.
    @Test func acceptsOneDiagramInAnExplanation() {
        let plan = Plan(
            kind: .explanation,
            title: "How it works",
            slides: [title("How it works"), diagram("The parts"), code(), files(["a.swift"])]
        )
        #expect(PlanShape.report(for: plan) == nil)
    }

    @Test func asksAnExplanationForCodeAndFiles() {
        let plan = Plan(kind: .explanation, title: "Words only", slides: [title("Words only"), diagram("Parts")])
        let report = PlanShape.report(for: plan)
        #expect(report?.contains("explanation") == true)
        #expect(report?.contains("No code slide") == true)
        #expect(report?.contains("No files slide") == true)
    }

    // MARK: Code length

    @Test func flagsALongCodeSlide() {
        var plan = completeChangePlan()
        plan.slides.append(code(lines: PlanShape.codeLineLimit + 1))
        let report = PlanShape.report(for: plan)
        #expect(report?.contains("Code slides longer than 20 lines") == true)
        #expect(report?.contains("21 lines") == true)
    }

    // MARK: Paths

    @Test func flagsAPathThatIsNotInTheProject() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("PlanShapeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("x".utf8).write(to: root.appendingPathComponent("here.swift"))

        let plan = completeChangePlan(project: root.path, paths: ["here.swift", "gone.swift"])
        let report = PlanShape.report(for: plan)
        #expect(report?.contains("gone.swift") == true)
        #expect(report?.contains("here.swift") == false)
    }

    /// With no project on disk there is nothing to compare paths against.
    @Test func checksNoPathsWithoutAProject() {
        let plan = completeChangePlan(paths: ["nowhere/at/all.swift"])
        #expect(PlanShape.findings(in: plan).isEmpty)
    }
}

@Suite struct SlideNarrationTests {

    // MARK: One line per step

    @Test func speaksOneLinePerBullet() {
        let slide = Slide(
            title: "Three steps",
            kind: .bullets,
            bullets: ["Pin a comment", "Store it", "Rewrite the slide"],
            stepNotes: ["Pin a comment first.", "Store it beside the plan.", "Rewrite the slide it points at."]
        )
        #expect(slide.revealCount == 3)
        #expect(slide.narration(atStep: 0) == "Pin a comment first.")
        #expect(slide.narration(atStep: 2) == "Rewrite the slide it points at.")
        #expect(slide.narration(atStep: 3) == nil)
        #expect(slide.narrations.count == 3)
    }

    @Test func speaksTheWholeNoteOnceWithoutStepNotes() {
        let slide = Slide(
            title: "Three steps",
            kind: .bullets,
            bullets: ["Pin a comment", "Store it"],
            notes: "The user pins a comment, and Flow stores it."
        )
        #expect(slide.narration(atStep: 0) == "The user pins a comment, and Flow stores it.")
        #expect(slide.narration(atStep: 1) == nil)
    }

    @Test func walksADiagramOneStepAtATime() {
        let slide = Slide(
            title: "The flow today",
            kind: .diagram,
            mermaid: "graph LR\n  app[App] --> plans[(plans)]",
            diagramSteps: [
                DiagramStep(nodes: ["app"], notes: "The app reads the plan."),
                DiagramStep(nodes: ["plans"], notes: "The plans live on disk."),
            ]
        )
        #expect(slide.revealCount == 2)
        #expect(slide.narration(atStep: 1) == "The plans live on disk.")
    }

    @Test func aDiagramWithNoStepsStillShowsAtOnce() {
        let slide = Slide(title: "A picture", kind: .diagram, mermaid: "graph LR\n  a --> b")
        #expect(slide.revealCount == 1)
    }

    @Test func spokenLinesAreSearchable() {
        let slide = Slide(
            title: "Three steps",
            kind: .bullets,
            bullets: ["Pin a comment"],
            stepNotes: ["Pin a comment first."]
        )
        #expect(slide.searchableText.contains("Pin a comment first."))
    }

    // MARK: What the shape check reports

    private func plan(_ slides: [Slide]) -> Plan {
        Plan(kind: .change, title: "A change", slides: slides)
    }

    private func messages(_ slides: [Slide]) -> [String] {
        PlanShape.findings(in: plan(slides)).map(\.message)
    }

    @Test func reportsABulletWrittenAsASentence() {
        let long = "Store the comment beside the plan so that every revision keeps it anchored"
        let found = messages([Slide(
            title: "Steps",
            kind: .bullets,
            bullets: [long],
            stepNotes: ["Store the comment beside the plan. It stays anchored."]
        )])
        #expect(found.contains { $0.contains("longer than \(PlanShape.bulletWordLimit) words") })
    }

    @Test func reportsACrowdedSlide() {
        let bullets = (1...6).map { "Step \($0)" }
        let found = messages([Slide(
            title: "Steps",
            kind: .bullets,
            bullets: bullets,
            stepNotes: bullets.map { "\($0) happens here." }
        )])
        #expect(found.contains { $0.contains("more than \(PlanShape.bulletLimit) bullets") })
    }

    @Test func reportsAMissingSpokenLine() {
        let found = messages([Slide(
            title: "Steps",
            kind: .bullets,
            bullets: ["Pin a comment", "Store it"],
            stepNotes: ["Pin a comment first."]
        )])
        #expect(found.contains { $0.contains("one stepNotes line for every bullet") })
    }

    @Test func reportsALineThatIgnoresItsBullet() {
        let found = messages([Slide(
            title: "Steps",
            kind: .bullets,
            bullets: ["Prune the speech cache"],
            stepNotes: ["Nothing here resembles the point above."]
        )])
        #expect(found.contains { $0.contains("share no word with their bullet") })
    }

    @Test func acceptsALineThatOpensWithItsBullet() {
        let found = messages([Slide(
            title: "Steps",
            kind: .bullets,
            bullets: ["Prune the speech cache"],
            stepNotes: ["Prune the speech cache. A revision leaves audio nothing speaks any more."]
        )])
        #expect(!found.contains { $0.contains("share no word with their bullet") })
    }

    @Test func reportsADiagramWithNoWalk() {
        let found = messages([Slide(title: "Today", kind: .diagram, mermaid: "graph LR\n  a --> b")])
        #expect(found.contains { $0.contains("no diagramSteps") })
    }

    @Test func reportsAStepNamingAMissingNode() {
        let found = messages([Slide(
            title: "Today",
            kind: .diagram,
            mermaid: "graph LR\n  app[App] --> plans[(plans)]",
            diagramSteps: [DiagramStep(nodes: ["ghost"], notes: "This node is not there.")]
        )])
        #expect(found.contains { $0.contains("does not hold") })
    }
}
