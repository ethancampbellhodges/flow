import Foundation
import FlowCore
import MCP

/// Every tool `flow-mcp` exposes, plus the decoding that turns loose JSON from
/// Claude into a validated `Plan`.
enum FlowTools {

    static let planStore = PlanStore()
    static let commentStore = CommentStore()
    static let attachmentStore = AttachmentStore()

    // MARK: Schemas

    static var all: [Tool] {
        [presentPlan, explainInFlow, revisePlan, listPlans, getPlan, getComments, resolveComments, deletePlan]
    }

    private static let slideSchema: Value = .object([
        "type": .string("object"),
        "required": .array([.string("title"), .string("kind")]),
        "properties": .object([
            "title": .object([
                "type": .string("string"),
                "description": .string("Short slide heading. Six words or fewer. Plain words, active voice."),
            ]),
            "kind": .object([
                "type": .string("string"),
                "enum": .array(SlideKind.allCases.map { .string($0.rawValue) }),
                "description": .string("title | bullets | prose | diagram | code | quiz"),
            ]),
            "body": .object([
                "type": .string("string"),
                "description": .string("Markdown prose; blank lines separate paragraphs. Sentences of 25 words at most, active voice."),
            ]),
            "bullets": .object([
                "type": .string("array"),
                "items": .object(["type": .string("string")]),
                "description": .string("Revealed one at a time. Three to five items. Each is a short phrase that names the point, 8 words at most. It is not a sentence and it does not explain itself. The matching stepNotes line does that."),
            ]),
            "mermaid": .object([
                "type": .string("string"),
                "description": .string("Mermaid source, without the ``` fence. Use with kind 'diagram'. Prefer a sequence diagram: it shows the order of the calls. Use a flowchart only for a structure that has no order. Give every node a stable, meaningful id — the user can pin comments to nodes, and stable ids keep those comments anchored across revisions."),
            ]),
            "code": .object([
                "type": .string("object"),
                "properties": .object([
                    "language": .object(["type": .string("string")]),
                    "text": .object(["type": .string("string")]),
                ]),
                "description": .string("Use with kind 'code'. Keep it under 20 lines."),
            ]),
            "notes": .object([
                "type": .string("string"),
                "description": .string("Spoken narration for a slide that reveals at once: title, prose and code. Two or three sentences, 25 words each at most, active voice, simple present tense. On a bullets or diagram slide, write stepNotes or diagramSteps instead."),
            ]),
            "stepNotes": .object([
                "type": .string("array"),
                "items": .object(["type": .string("string")]),
                "description": .string("One spoken line per bullet, in the same order. The app speaks line i as it reveals item i, so the voice and the screen stay together. Open each line with the words of its own bullet. Then add one sentence the bullet does not say. Never write a line that ignores or contradicts its bullet."),
            ]),
            "diagramSteps": .object([
                "type": .string("array"),
                "items": .object([
                    "type": .string("object"),
                    "required": .array([.string("nodes")]),
                    "properties": .object([
                        "nodes": .object([
                            "type": .string("array"),
                            "items": .object(["type": .string("string")]),
                            "description": .string("Mermaid node ids this step highlights. Use the ids from the mermaid source."),
                        ]),
                        "notes": .object([
                            "type": .string("string"),
                            "description": .string("The spoken line for this step. One or two sentences."),
                        ]),
                    ]),
                ]),
                "description": .string("Walks a diagram one group of nodes at a time. Use with kind 'diagram'. Each step highlights its nodes, dims the rest, and speaks its line. Three to five steps."),
            ]),
            "answer": .object([
                "type": .string("integer"),
                "description": .string("Use with kind 'quiz'. The zero-based index of the right choice in bullets."),
            ]),
            "reason": .object([
                "type": .string("string"),
                "description": .string("Use with kind 'quiz'. One or two sentences that say why the right choice is right. The slide shows it with the answer."),
            ]),
            "source": .object([
                "type": .string("string"),
                "description": .string("Use with kind 'quiz'. The exact title of the slide that teaches the point. A wrong answer offers a jump back to it."),
            ]),
            "question": .object([
                "type": .string("string"),
                "description": .string("The question this slide answers. Flow shows it above the title and speaks it first. The title slide asks the high-level question. Every slide but a quiz slide has one."),
            ]),
            "beat": .object([
                "type": .string("string"),
                "enum": .array(StoryBeat.allCases.map { .string($0.rawValue) }),
                "description": .string("The part this slide plays in the story: situation, complication, resolution or risk. Give every slide but a quiz slide a beat, in that order."),
            ]),
        ]),
    ])

    /// The arguments `present_plan` and `explain_in_flow` share. Both write the
    /// same plan folder; only the purpose differs.
    private static func documentSchema(slidesDescription: String) -> Value {
        .object([
            "type": .string("object"),
            "required": .array([.string("title"), .string("slides")]),
            "properties": .object([
                "title": .object(["type": .string("string"), "description": .string("Name of the plan.")]),
                "summary": .object(["type": .string("string"), "description": .string("One sentence describing the plan.")]),
                "project": .object(["type": .string("string"), "description": .string("Absolute path of the project the plan is about. Pass the current working directory.")]),
                "tags": .object(["type": .string("array"), "items": .object(["type": .string("string")])]),
                "slides": .object([
                    "type": .string("array"),
                    "items": slideSchema,
                    "description": .string(slidesDescription),
                ]),
            ]),
        ])
    }

    private static let simplifiedEnglishRule = """
        Write all text in Simplified Technical English (ASD-STE100): short sentences \
        (20 words for an instruction, 25 for a description), active voice, simple \
        present tense, one idea per sentence, and the same word for the same thing \
        every time. This tool checks sentence length and tells you what ran long.
        """

    static let presentPlan = Tool(
        name: "present_plan",
        description: """
            Show a plan for a change in the Flow app as a slide presentation, and open it \
            on screen. Use this after the user approves a plan, or when they ask to see, \
            present, or hear a plan. Author one idea per slide.

            Name the real code. Read the project first, then:
            - Name the files, the types and the functions the change touches.
            - Name those paths in the bullets of the slides that change them.
            - Add a 'code' slide with one sample of the change, 20 lines at most.
            - Add two 'diagram' slides: the flow today, then the flow after the change.
            - Draw both as a sequence diagram, unless the subject has no order.
            - Keep the same Mermaid node ids in both diagrams.
            - Give every diagram slide diagramSteps that walk it node by node.

            \(AuthorRules.storyBeats)

            \(AuthorRules.questions)

            \(AuthorRules.narration)

            \(AuthorRules.quiz)

            \(simplifiedEnglishRule) It also checks the shape and reports what is missing.

            To explain how existing code works, call explain_in_flow instead.
            """,
        inputSchema: documentSchema(
            slidesDescription: "Ordered slides. Start with a 'title' slide."
        )
    )

    static let explainInFlow = Tool(
        name: "explain_in_flow",
        description: """
            Explain a concept in the Flow app as a slide presentation, and open it on \
            screen. Use this when the user asks how something works, and an answer with a \
            diagram and spoken narration beats terminal text.

            An explanation describes code that already exists. It never says what to \
            change. So:
            - Open with a 'title' slide that names the question.
            - Add a 'diagram' slide for the parts and the calls between them.
            - Draw it as a sequence diagram, unless the subject has no order.
            - Add a 'code' slide with the real function or type, 20 lines at most.
            - Name the files that hold the concept in the bullets that describe them.
            - Give every Mermaid node a stable id, so pinned comments stay anchored.
            - Give every diagram slide diagramSteps that walk it node by node.

            \(AuthorRules.questions)

            \(AuthorRules.narration)

            The user can pin a question to any bullet or diagram node, then press Answer \
            My Questions. You get those questions back through get_comments.

            \(simplifiedEnglishRule) It also checks the shape and reports what is missing.
            """,
        inputSchema: documentSchema(
            slidesDescription: "Ordered slides. Start with a 'title' slide that names the question."
        )
    )

    static let revisePlan = Tool(
        name: "revise_plan",
        description: """
            Replace a plan's slides with a revised set. Archives the previous version and \
            increments the version number, so the user can see what changed and can still \
            open the old one. Pass the COMPLETE new slide list, not only the changed slides.

            \(AuthorRules.storyBeats)

            \(AuthorRules.questions)

            \(AuthorRules.narration)

            \(AuthorRules.quiz)

            Write all text in Simplified Technical English (ASD-STE100), as for \
            present_plan. This tool checks sentence length and reports what ran long. It \
            also checks the shape and reports what is missing.
            """,
        inputSchema: .object([
            "type": .string("object"),
            "required": .array([.string("plan_id"), .string("slides")]),
            "properties": .object([
                "plan_id": .object(["type": .string("string")]),
                "title": .object(["type": .string("string"), "description": .string("Optional new title.")]),
                "summary": .object(["type": .string("string")]),
                "slides": .object(["type": .string("array"), "items": slideSchema]),
            ]),
        ])
    )

    static let listPlans = Tool(
        name: "list_plans",
        description: "List recent plans in Flow, newest first, with their open comment counts.",
        inputSchema: .object([
            "type": .string("object"),
            "properties": .object([
                "query": .object(["type": .string("string"), "description": .string("Filter on title, summary and slide text.")]),
                "limit": .object(["type": .string("integer"), "description": .string("Default 20.")]),
                "project": .object(["type": .string("string"), "description": .string("Only plans for this project path.")]),
                "include_archived": .object([
                    "type": .string("boolean"),
                    "description": .string("Include plans the user archived. Default false."),
                ]),
            ]),
        ])
    )

    static let getPlan = Tool(
        name: "get_plan",
        description: "Return one plan in full, including every slide. Use it to pick up work from an earlier plan.",
        inputSchema: .object([
            "type": .string("object"),
            "required": .array([.string("plan_id")]),
            "properties": .object([
                "plan_id": .object(["type": .string("string")]),
                "version": .object(["type": .string("integer"), "description": .string("Optional archived version to read instead of the current one.")]),
            ]),
        ])
    )

    static let getComments = Tool(
        name: "get_comments",
        description: """
            Read the comments the user pinned to a plan's slides and diagram nodes. Each \
            comment names the slide and quotes the exact text or diagram node it points at. \
            Treat every comment as a change request.
            """,
        inputSchema: .object([
            "type": .string("object"),
            "required": .array([.string("plan_id")]),
            "properties": .object([
                "plan_id": .object(["type": .string("string")]),
                "status": .object([
                    "type": .string("string"),
                    "enum": .array([.string("open"), .string("addressed"), .string("resolved"), .string("orphaned"), .string("all")]),
                    "description": .string("Default 'open'."),
                ]),
            ]),
        ])
    )

    static let resolveComments = Tool(
        name: "resolve_comments",
        description: """
            Mark comments as addressed and record one line saying what changed. Call this \
            after revise_plan. Never leave a comment unanswered: if you disagree with a \
            comment, leave it open and say why in the reply.
            """,
        inputSchema: .object([
            "type": .string("object"),
            "required": .array([.string("plan_id"), .string("replies")]),
            "properties": .object([
                "plan_id": .object(["type": .string("string")]),
                "keep_open": .object([
                    "type": .string("boolean"),
                    "description": .string("Pass true when you did NOT make the change and want the user to see your reasoning. Default false."),
                ]),
                "replies": .object([
                    "type": .string("array"),
                    "items": .object([
                        "type": .string("object"),
                        "required": .array([.string("comment_id"), .string("reply")]),
                        "properties": .object([
                            "comment_id": .object(["type": .string("string")]),
                            "reply": .object(["type": .string("string"), "description": .string("One line: what you changed, or why you did not.")]),
                        ]),
                    ]),
                ]),
            ]),
        ])
    )

    static let deletePlan = Tool(
        name: "delete_plan",
        description: "Delete a plan, its archived versions and its comments. Ask the user before calling this.",
        inputSchema: .object([
            "type": .string("object"),
            "required": .array([.string("plan_id")]),
            "properties": .object(["plan_id": .object(["type": .string("string")])]),
        ])
    )

    // MARK: Dispatch

    /// The non-deprecated content constructor, wrapped once so the call sites
    /// stay readable.
    private static func say(_ text: String) -> Tool.Content {
        .text(text: text, annotations: nil, _meta: nil)
    }

    static func call(name: String, arguments: [String: Value]?) -> CallTool.Result {
        do {
            let args = arguments ?? [:]
            switch name {
            case "present_plan": return try handlePresentPlan(args, kind: .change)
            case "explain_in_flow": return try handlePresentPlan(args, kind: .explanation)
            case "revise_plan": return try handleRevisePlan(args)
            case "list_plans": return handleListPlans(args)
            case "get_plan": return try handleGetPlan(args)
            case "get_comments": return try handleGetComments(args)
            case "resolve_comments": return try handleResolveComments(args)
            case "delete_plan": return try handleDeletePlan(args)
            default: return .init(content: [say("Unknown tool: \(name)")], isError: true)
            }
        } catch {
            return .init(content: [say("\(error)")], isError: true)
        }
    }

    // MARK: Handlers

    private static func handlePresentPlan(_ args: [String: Value], kind: PlanKind) throws -> CallTool.Result {
        guard let title = args["title"]?.stringValue, !title.isEmpty else {
            throw ToolError.missing("title")
        }
        let slides = try decodeSlides(args["slides"])
        let plan = Plan(
            kind: kind,
            title: title,
            summary: args["summary"]?.stringValue,
            project: args["project"]?.stringValue,
            tags: args["tags"]?.arrayValue?.compactMap(\.stringValue) ?? [],
            slides: slides
        )
        let folder = try planStore.create(plan)
        try planStore.signalPresent(id: plan.id)

        let button = plan.purpose == .explanation ? "Answer My Questions" : "Revise"
        var report = """
            Presenting "\(plan.title)" in Flow — \(plan.slides.count) slides.
            plan_id: \(plan.id.uuidString)
            folder: \(folder.url.path)

            Tell the user they can pin comments to any bullet or diagram node, then press \
            \(button) in Flow to send them back to you.
            """
        report += checks(for: plan)
        return .init(content: [say(report)])
    }

    private static func handleRevisePlan(_ args: [String: Value]) throws -> CallTool.Result {
        let id = try planID(args)
        let slides = try decodeSlides(args["slides"])
        let plan = try planStore.revise(
            id: id,
            slides: slides,
            title: args["title"]?.stringValue,
            summary: args["summary"]?.stringValue
        )
        let comments = try commentStore.reanchor(planID: id, to: plan)
        let orphaned = comments.filter { $0.status == .orphaned }

        var report = "Revised \"\(plan.title)\" to version \(plan.version) — \(plan.slides.count) slides."
        if !orphaned.isEmpty {
            report += "\n\nWarning: \(orphaned.count) comment(s) no longer match any text on their slide "
            report += "and are marked orphaned. Read them and address them explicitly:\n"
            report += orphaned.map { "  - \($0.id.uuidString): \"\($0.text)\"" }.joined(separator: "\n")
        }
        report += checks(for: plan)
        report += "\n\nNow call resolve_comments so the user sees what you changed."
        return .init(content: [say(report)])
    }

    /// Both automatic checks, in one block of text to hand back to Claude.
    /// Neither one blocks the write; they only report.
    private static func checks(for plan: Plan) -> String {
        var out = ""
        if let lengths = SimplifiedEnglish.report(for: plan) {
            out += "\n\n\(lengths)"
        }
        if let shape = PlanShape.report(for: plan) {
            out += "\n\n\(shape)"
        }
        return out
    }

    private static func handleListPlans(_ args: [String: Value]) -> CallTool.Result {
        var plans = planStore.list()
        // An archived plan is out of the way on purpose. Ask for it by name.
        let includeArchived = args["include_archived"]?.boolValue ?? false
        let archived = planStore.archivedIDs()
        if !includeArchived {
            plans = plans.filter { !archived.contains($0.id) }
        }
        if let project = args["project"]?.stringValue, !project.isEmpty {
            plans = plans.filter { $0.project == project }
        }
        if let query = args["query"]?.stringValue, !query.isEmpty {
            let needle = query.lowercased()
            plans = plans.filter { plan in
                if plan.title.lowercased().contains(needle) { return true }
                if plan.summary?.lowercased().contains(needle) == true { return true }
                return plan.slides.contains { slide in
                    slide.searchableText.contains { $0.lowercased().contains(needle) }
                }
            }
        }
        let limit = args["limit"]?.intValue ?? 20
        plans = Array(plans.prefix(max(1, limit)))

        guard !plans.isEmpty else {
            return .init(content: [say("No plans in Flow yet.")])
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        let lines = plans.map { plan -> String in
            let open = commentStore.openCount(planID: plan.id)
            var line = "\(plan.id.uuidString)  v\(plan.version)  \(formatter.string(from: plan.updatedAt))"
            line += "  \(plan.slides.count) slides  \(plan.title)"
            if archived.contains(plan.id) { line += "  [ARCHIVED]" }
            if open > 0 { line += "  [\(open) OPEN COMMENT\(open == 1 ? "" : "S")]" }
            if let project = plan.project { line += "\n    project: \(project)" }
            return line
        }
        return .init(content: [say(lines.joined(separator: "\n"))])
    }

    private static func handleGetPlan(_ args: [String: Value]) throws -> CallTool.Result {
        let id = try planID(args)
        var plan = try planStore.load(id: id)
        if let version = args["version"]?.intValue, version != plan.version {
            guard let archived = planStore.archivedVersions(of: id).first(where: { $0.version == version }) else {
                throw ToolError.message("Plan \(id.uuidString) has no archived version \(version).")
            }
            plan = archived
        }
        let data = try FlowJSON.encoder.encode(plan)
        return .init(content: [say(String(decoding: data, as: UTF8.self))])
    }

    private static func handleGetComments(_ args: [String: Value]) throws -> CallTool.Result {
        let id = try planID(args)
        let plan = try planStore.load(id: id)
        let wanted = args["status"]?.stringValue ?? "open"
        var comments = commentStore.load(planID: id)
        if wanted != "all" {
            comments = comments.filter { $0.status.rawValue == wanted }
        }
        guard !comments.isEmpty else {
            return .init(content: [say("No \(wanted) comments on \"\(plan.title)\".")])
        }

        var out = "\(comments.count) \(wanted) comment(s) on \"\(plan.title)\" (v\(plan.version)):\n"
        for comment in comments {
            out += "\n---\n"
            out += "comment_id: \(comment.id.uuidString)\n"
            out += "slide: \"\(comment.slideTitle)\" (slide_id \(comment.slideID.uuidString))\n"
            out += "anchored to: \(comment.anchor.describedLocation)\n"
            if let quote = comment.anchor.quote {
                out += "quoted text: \"\(quote)\"\n"
            }
            if comment.status == .orphaned {
                out += "status: ORPHANED — the text this points at is gone. Read the comment and decide what it should mean now.\n"
            }
            out += "the user wrote: \(comment.text)\n"
            // A picture is evidence. Name the file so Claude reads it.
            for image in comment.images ?? [] {
                guard let url = attachmentStore.url(of: image, planID: id) else { continue }
                out += "attached image: \(url.path)\n"
            }
            if let reply = comment.reply {
                out += "your previous reply: \(reply)\n"
            }
        }
        if comments.contains(where: { !($0.images ?? []).isEmpty }) {
            out += "\n---\nRead every attached image with the Read tool before you rewrite a slide."
        }
        out += "\n---\nRevise the affected slides, call revise_plan with the complete slide list, then resolve_comments."
        return .init(content: [say(out)])
    }

    private static func handleResolveComments(_ args: [String: Value]) throws -> CallTool.Result {
        let id = try planID(args)
        guard let entries = args["replies"]?.arrayValue else { throw ToolError.missing("replies") }

        var replies: [UUID: String] = [:]
        for entry in entries {
            guard let object = entry.objectValue,
                  let rawID = object["comment_id"]?.stringValue,
                  let commentID = UUID(uuidString: rawID) else {
                throw ToolError.message("Each reply needs a valid comment_id.")
            }
            replies[commentID] = object["reply"]?.stringValue ?? ""
        }
        let keepOpen = args["keep_open"]?.boolValue ?? false
        let unknown = try commentStore.apply(
            replies: replies,
            status: keepOpen ? .open : .addressed,
            planID: id
        )

        var report = "Recorded \(replies.count - unknown.count) repl\(replies.count - unknown.count == 1 ? "y" : "ies")."
        report += keepOpen ? " Left open for the user to read." : " Marked addressed."
        if !unknown.isEmpty {
            report += "\nUnknown comment_id(s), nothing written for these: "
            report += unknown.map(\.uuidString).joined(separator: ", ")
        }
        let stillOpen = commentStore.openCount(planID: id)
        if stillOpen > 0 && !keepOpen {
            report += "\n\(stillOpen) comment(s) are still open — answer those too."
        }
        return .init(content: [say(report)])
    }

    private static func handleDeletePlan(_ args: [String: Value]) throws -> CallTool.Result {
        let id = try planID(args)
        let plan = try planStore.load(id: id)
        try planStore.delete(id: id)
        return .init(content: [say("Deleted \"\(plan.title)\" and its comments.")])
    }

    // MARK: Decoding

    private static func planID(_ args: [String: Value]) throws -> UUID {
        guard let raw = args["plan_id"]?.stringValue else { throw ToolError.missing("plan_id") }
        guard let id = UUID(uuidString: raw) else { throw ToolError.message("plan_id is not a UUID: \(raw)") }
        return id
    }

    private static func decodeSlides(_ value: Value?) throws -> [Slide] {
        guard let raw = value?.arrayValue else { throw ToolError.missing("slides") }
        guard !raw.isEmpty else { throw ToolError.message("A plan needs at least one slide.") }

        return try raw.enumerated().map { index, entry in
            guard let object = entry.objectValue else {
                throw ToolError.message("Slide \(index + 1) is not an object.")
            }
            guard let title = object["title"]?.stringValue, !title.isEmpty else {
                throw ToolError.message("Slide \(index + 1) needs a title.")
            }
            guard let rawKind = object["kind"]?.stringValue, let kind = SlideKind(rawValue: rawKind) else {
                let valid = SlideKind.allCases.map(\.rawValue).joined(separator: ", ")
                throw ToolError.message("Slide \(index + 1) (\"\(title)\") needs a kind, one of: \(valid).")
            }

            var code: CodeBlock?
            if let codeObject = object["code"]?.objectValue, let text = codeObject["text"]?.stringValue {
                code = CodeBlock(language: codeObject["language"]?.stringValue ?? "text", text: text)
            }

            let slide = Slide(
                title: title,
                kind: kind,
                body: object["body"]?.stringValue,
                bullets: object["bullets"]?.arrayValue?.compactMap(\.stringValue),
                mermaid: object["mermaid"]?.stringValue,
                code: code,
                notes: object["notes"]?.stringValue,
                stepNotes: object["stepNotes"]?.arrayValue?.compactMap(\.stringValue),
                diagramSteps: object["diagramSteps"]?.arrayValue?.compactMap { entry in
                    guard let step = entry.objectValue,
                          let nodes = step["nodes"]?.arrayValue?.compactMap(\.stringValue),
                          !nodes.isEmpty else { return nil }
                    return DiagramStep(nodes: nodes, notes: step["notes"]?.stringValue)
                },
                // A JSON number can arrive as a double, such as 2.0.
                answer: object["answer"]?.intValue ?? object["answer"]?.doubleValue.map { Int($0) },
                reason: object["reason"]?.stringValue,
                source: object["source"]?.stringValue,
                beat: object["beat"]?.stringValue.flatMap(StoryBeat.init(rawValue:)),
                question: object["question"]?.stringValue
            )

            // Catch the common authoring mistake early, with a message that says
            // how to fix it, rather than rendering an empty slide.
            switch kind {
            case .bullets where slide.bullets?.isEmpty ?? true:
                throw ToolError.message("Slide \(index + 1) (\"\(title)\") has kind 'bullets' but no bullets.")
            case .diagram where slide.mermaid?.isEmpty ?? true:
                throw ToolError.message("Slide \(index + 1) (\"\(title)\") has kind 'diagram' but no mermaid source.")
            case .code where slide.code == nil:
                throw ToolError.message("Slide \(index + 1) (\"\(title)\") has kind 'code' but no code block.")
            case .quiz where (slide.bullets?.count ?? 0) < 2:
                throw ToolError.message("Slide \(index + 1) (\"\(title)\") has kind 'quiz' but fewer than two choices in bullets.")
            case .quiz:
                // An answer that names no choice marks every choice wrong.
                let choices = slide.bullets?.count ?? 0
                guard let answer = slide.answer, (0..<choices).contains(answer) else {
                    throw ToolError.message("Slide \(index + 1) (\"\(title)\") needs answer, the zero-based index of the right choice, from 0 to \(choices - 1).")
                }
            default:
                break
            }
            return slide
        }
    }
}

enum ToolError: Error, CustomStringConvertible {
    case missing(String)
    case message(String)

    var description: String {
        switch self {
        case .missing(let field): return "Missing required argument: \(field)."
        case .message(let text): return text
        }
    }
}
