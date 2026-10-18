import Foundation
import Testing
@testable import FlowCore

@Suite struct PlanShapeTests {

    // MARK: Helpers

    private func title(_ text: String = "A change") -> Slide {
        Slide(title: text, kind: .title, body: "Short.", beat: .situation, question: "What does this change do?")
    }

    private func diagram(_ text: String) -> Slide {
        Slide(
            title: text,
            kind: .diagram,
            mermaid: "sequenceDiagram\n  participant a as A\n  participant b as B\n  a->>b: the work",
            diagramSteps: [
                DiagramStep(nodes: ["a"], notes: "A starts the work."),
                DiagramStep(nodes: ["b"], notes: "B finishes the work."),
            ],
            beat: .resolution,
            question: "How does the work travel?"
        )
    }

    private func code(lines: Int = 3) -> Slide {
        Slide(
            title: "Sample edit",
            kind: .code,
            code: CodeBlock(language: "swift", text: Array(repeating: "let x = 1", count: lines).joined(separator: "\n")),
            notes: "This sample shows the shape of the edit. The next slide names the paths.",
            beat: .resolution,
            question: "What does the edit look like?"
        )
    }

    /// The paths a change touches, as bullets. The files slide kind is gone.
    private func paths(_ items: [String]) -> Slide {
        Slide(
            title: "Files",
            kind: .bullets,
            bullets: items,
            stepNotes: items.map { "The plan edits \($0). It is a small edit." },
            beat: .resolution,
            question: "Which files change?"
        )
    }

    private func context(_ text: String = "Why this change") -> Slide {
        Slide(title: text, kind: .prose, body: "The reader needs the reason first.", beat: .complication, question: "Why does this matter?")
    }

    private func risks() -> Slide {
        Slide(
            title: "Risks",
            kind: .bullets,
            bullets: ["The cache keeps old audio"],
            stepNotes: ["The cache keeps old audio until a voice change clears it."],
            beat: .risk,
            question: "What could go wrong?"
        )
    }

    private func quiz(_ text: String = "Where the cache lives", answer: Int = 1, source: String? = "Risks") -> Slide {
        Slide(
            title: text,
            kind: .quiz,
            bullets: ["In plan.json", "Beside the plan", "In memory", "In git"],
            stepNotes: ["Where does the cache live? Pick a choice.", "The cache lives beside the plan, in its own folder."],
            answer: answer,
            reason: "The cache sits beside the plan, so a revision can prune it.",
            source: source
        )
    }

    private func quizzes(_ count: Int = 3) -> [Slide] {
        (1...count).map { quiz("Question \($0)") }
    }

    /// A change plan with everything the shape check asks for.
    private func completeChangePlan(project: String? = nil, items: [String] = ["a.swift"]) -> Plan {
        Plan(
            kind: .change,
            title: "A change",
            project: project,
            slides: [title(), context(), diagram("Today"), diagram("After"), code(), paths(items), risks()] + quizzes()
        )
    }

    // MARK: Change plans

    @Test func acceptsACompleteChangePlan() {
        #expect(PlanShape.findings(in: completeChangePlan()).isEmpty)
        #expect(PlanShape.report(for: completeChangePlan()) == nil)
    }

    @Test func asksForCodeAndTwoDiagrams() {
        let plan = Plan(
            kind: .change,
            title: "Thin",
            slides: [title(), context(), diagram("Today"), risks()] + quizzes()
        )
        let report = PlanShape.report(for: plan)

        #expect(PlanShape.findings(in: plan).count == 2)
        #expect(report?.contains("No code slide") == true)
        #expect(report?.contains("Only one diagram") == true)
        #expect(report?.contains("change plan") == true)
    }

    @Test func asksForADiagramWhenThereIsNone() {
        let plan = Plan(
            kind: .change,
            title: "Flat",
            slides: [title(), context(), code(), paths(["a.swift"]), risks()]
        )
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
            context(), diagram("Today"), diagram("After"), code(), paths(["a.swift"]), risks(),
        ])
        #expect(PlanShape.report(for: plan)?.contains("No title slide first") == true)
    }

    // MARK: Explanations

    @Test func acceptsACompleteExplanation() {
        let plan = Plan(
            kind: .explanation,
            title: "How it works",
            slides: [title("How it works"), context("What it does"), diagram("The parts"), code(), paths(["a.swift"])]
        )
        #expect(PlanShape.findings(in: plan).isEmpty)
    }

    /// An explanation describes what exists, so one diagram is enough.
    @Test func acceptsOneDiagramInAnExplanation() {
        let plan = Plan(
            kind: .explanation,
            title: "How it works",
            slides: [title("How it works"), context("What it does"), diagram("The parts"), code(), paths(["a.swift"])]
        )
        #expect(PlanShape.report(for: plan) == nil)
    }

    @Test func asksAnExplanationForCode() {
        let plan = Plan(
            kind: .explanation,
            title: "Words only",
            slides: [title("Words only"), context("What it does"), diagram("Parts")]
        )
        let report = PlanShape.report(for: plan)
        #expect(report?.contains("explanation") == true)
        #expect(report?.contains("No code slide") == true)
    }

    // MARK: Code length

    @Test func flagsALongCodeSlide() {
        var plan = completeChangePlan()
        plan.slides.append(code(lines: PlanShape.codeLineLimit + 1))
        let report = PlanShape.report(for: plan)
        #expect(report?.contains("Code slides longer than 20 lines") == true)
        #expect(report?.contains("21 lines") == true)
    }

    // MARK: Context and risks

    @Test func wantsAContextSlideSecond() {
        var plan = completeChangePlan()
        plan.slides[1] = diagram("Straight to the picture")
        #expect(PlanShape.report(for: plan)?.contains("No context slide second") == true)
    }

    @Test func wantsAChangePlanToEndWithRisks() {
        var plan = completeChangePlan()
        plan.slides.removeAll { $0.title == "Risks" }
        #expect(PlanShape.report(for: plan)?.contains("No risks slide last") == true)
    }

    // MARK: The quiz

    @Test func asksAChangePlanForAQuiz() {
        var plan = completeChangePlan()
        plan.slides.removeAll { $0.kind == .quiz }
        #expect(PlanShape.report(for: plan)?.contains("No quiz") == true)
    }

    @Test func reportsTooManyQuestions() {
        var plan = completeChangePlan()
        plan.slides += quizzes(3)
        #expect(PlanShape.report(for: plan)?.contains("6 quiz slides") == true)
    }

    /// An explanation needs no quiz.
    @Test func asksAnExplanationForNoQuiz() {
        let plan = Plan(
            kind: .explanation,
            title: "How it works",
            slides: [title("How it works"), context("What it does"), diagram("The parts"), code(), paths(["a.swift"])]
        )
        #expect(!(PlanShape.report(for: plan)?.contains("quiz") ?? false))
    }

    @Test func reportsAQuizSlideInTheMiddle() {
        var plan = completeChangePlan()
        plan.slides.insert(quiz("Too early"), at: 2)
        let found = PlanShape.findings(in: plan)
        #expect(found.contains { $0.message.contains("in the middle") && $0.detail == ["Too early"] })
    }

    @Test func wantsTwoSpokenLinesOnAQuizSlide() {
        var plan = completeChangePlan()
        plan.slides[plan.slides.count - 1].stepNotes = ["Only the question."]
        #expect(PlanShape.report(for: plan)?.contains("two stepNotes lines") == true)
    }

    /// Four choices with two lines is right for a quiz, so the bullet checks
    /// leave it alone.
    @Test func aQuizSlideNeedsNoLinePerChoice() {
        let report = PlanShape.report(for: completeChangePlan()) ?? ""
        #expect(!report.contains("one stepNotes line for every bullet"))
        #expect(!report.contains("share no word"))
    }

    @Test func reportsASourceThatNamesNoSlide() {
        var plan = completeChangePlan()
        plan.slides[plan.slides.count - 1].source = "No such slide"
        #expect(PlanShape.report(for: plan)?.contains("source names no slide title") == true)
    }

    @Test func aQuizSlideRevealsTwice() {
        #expect(quiz().revealCount == 2)
        #expect(quiz().narration(atStep: 1)?.contains("beside the plan") == true)
    }

    @Test func dropsTheQuizWhenItIsOff() {
        let plan = completeChangePlan()
        #expect(plan.slides(includingQuiz: false).count == plan.slides.count - 3)
        #expect(plan.slides(includingQuiz: true) == plan.slides)
    }

    @Test func aQuizSlideSurvivesARoundTrip() throws {
        let data = try JSONEncoder().encode(quiz(answer: 2))
        let back = try JSONDecoder().decode(Slide.self, from: data)
        #expect(back.kind == .quiz)
        #expect(back.answer == 2)
        #expect(back.source == "Risks")
        #expect(back.reason?.isEmpty == false)
    }

    /// An explanation describes what exists, so it needs no risks slide.
    @Test func asksAnExplanationForNoRisks() {
        let plan = Plan(
            kind: .explanation,
            title: "How it works",
            slides: [title("How it works"), context("What it does"), diagram("The parts"), code(), paths(["a.swift"])]
        )
        #expect(PlanShape.report(for: plan) == nil)
    }

    // MARK: Story arc

    private func storyMessages(_ plan: Plan) -> [String] {
        PlanShape.findings(in: plan).map(\.message)
    }

    @Test func asksAChangePlanForStoryBeats() {
        var plan = completeChangePlan()
        for index in plan.slides.indices { plan.slides[index].beat = nil }
        #expect(storyMessages(plan).contains { $0.hasPrefix("No story beats") })
    }

    @Test func reportsAMissingBeat() {
        var plan = completeChangePlan()
        plan.slides[1].beat = .situation
        let found = PlanShape.findings(in: plan).first { $0.message.hasPrefix("Missing story beats") }
        #expect(found?.detail == ["complication"])
    }

    @Test func reportsABeatOutOfOrder() {
        var plan = completeChangePlan()
        plan.slides[2].beat = .situation
        let found = PlanShape.findings(in: plan).first { $0.message.hasPrefix("Story beats out of order") }
        #expect(found?.detail == ["Today: situation after complication"])
    }

    @Test func reportsASlideWithNoBeat() {
        var plan = completeChangePlan()
        plan.slides[4].beat = nil
        let found = PlanShape.findings(in: plan).first { $0.message.hasPrefix("Slides with no story beat") }
        #expect(found?.detail == ["Sample edit"])
    }

    /// A quiz slide tests the story. It plays no part in it.
    @Test func aQuizSlideNeedsNoBeat() {
        #expect(completeChangePlan().slides.last?.beat == nil)
        #expect(PlanShape.findings(in: completeChangePlan()).isEmpty)
    }

    @Test func aBeatSurvivesARoundTrip() throws {
        let data = try JSONEncoder().encode(risks())
        #expect(try JSONDecoder().decode(Slide.self, from: data).beat == .risk)
    }

    /// A plan written before beats existed still opens.
    @Test func readsAnUnknownBeatAsNone() throws {
        let json = #"{"title":"Old","kind":"prose","beat":"climax"}"#
        let slide = try JSONDecoder().decode(Slide.self, from: Data(json.utf8))
        #expect(slide.beat == nil)
    }

    // MARK: Questions

    @Test func reportsASlideWithNoQuestion() {
        var plan = completeChangePlan()
        plan.slides[4].question = nil
        let found = PlanShape.findings(in: plan).first { $0.message.hasPrefix("Slides with no question") }
        #expect(found?.detail == ["Sample edit"])
    }

    /// A quiz slide already asks a question, so it needs no other.
    @Test func aQuizSlideNeedsNoQuestion() {
        #expect(completeChangePlan().slides.last?.question == nil)
        #expect(!storyMessages(completeChangePlan()).contains { $0.hasPrefix("Slides with no question") })
    }

    @Test func speaksTheQuestionBeforeTheFirstLine() {
        let slide = risks()
        #expect(slide.narration(atStep: 0) == "What could go wrong? The cache keeps old audio until a voice change clears it.")
        #expect(slide.spokenLine(atStep: 0) == "The cache keeps old audio until a voice change clears it.")
    }

    @Test func speaksTheQuestionOnlyOnce() {
        let slide = Slide(
            title: "Steps",
            kind: .bullets,
            bullets: ["One", "Two"],
            stepNotes: ["One first.", "Two next."],
            question: "What are the steps?"
        )
        #expect(slide.narration(atStep: 1) == "Two next.")
        #expect(slide.narrations == ["What are the steps? One first.", "Two next."])
    }

    /// A question always adds words, so it must not hide a flat first line.
    @Test func theSignpostCheckIgnoresTheQuestion() {
        var plan = completeChangePlan()
        plan.slides[1] = Slide(
            title: "Why this change",
            kind: .prose,
            body: "Short.",
            notes: "Why this change.",
            beat: .complication,
            question: "Why does this matter?"
        )
        #expect(storyMessages(plan).contains { $0.hasPrefix("First spoken lines that only repeat the title") })
    }

    @Test func aQuestionSurvivesARoundTrip() throws {
        let data = try JSONEncoder().encode(risks())
        #expect(try JSONDecoder().decode(Slide.self, from: data).question == "What could go wrong?")
    }

    // MARK: Diagram kind

    @Test func reportsAFlowchart() {
        var plan = completeChangePlan()
        plan.slides[2] = Slide(
            title: "Today",
            kind: .diagram,
            mermaid: "flowchart LR\n  a[A] --> b[B]",
            diagramSteps: [
                DiagramStep(nodes: ["a"], notes: "A starts the work."),
                DiagramStep(nodes: ["b"], notes: "B finishes the work."),
            ]
        )
        let report = PlanShape.report(for: plan)
        #expect(report?.contains("Flowchart diagrams") == true)
        #expect(report?.contains("Today") == true)
    }

    // MARK: Signposts

    @Test func reportsAFirstLineThatRepeatsTheTitle() {
        var plan = completeChangePlan()
        plan.slides[1] = Slide(
            title: "Why this change",
            kind: .prose,
            body: "This change is the change."
        )
        let report = PlanShape.report(for: plan)
        #expect(report?.contains("only repeat the title") == true)
    }

    @Test func acceptsAFirstLineThatAddsSomething() {
        #expect(PlanShape.findings(in: completeChangePlan()).isEmpty)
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
