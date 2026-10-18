import Foundation
import FlowCore

/// Hosts a live Claude Code session as a child process and talks to it over
/// stdio.
///
/// Claude Code has no way to push a message into a session someone else is
/// running, so Flow runs its own. The session is scoped to read the user's
/// code and write only into Flow's plan store: it can plan well, and it cannot
/// edit the repository or block on a permission prompt.
@MainActor
@Observable
final class ClaudeSession {

    /// What the session may touch.
    ///
    /// Drafting and revising a plan never needs to change code, so those stay
    /// read-only. Only building may edit the project, and only because the user
    /// asked for a build.
    enum Access: Equatable {
        case planning
        case building

        var allowedTools: String {
            switch self {
            case .planning:
                return "mcp__flow__*,Read,Grep,Glob"
            case .building:
                return "mcp__flow__*,Read,Grep,Glob,Edit,Write,NotebookEdit,Bash,TodoWrite"
            }
        }
    }

    private(set) var access: Access = .planning
    /// The model the running process started with.
    private var runningModel: String?

    /// What the running session works on. The activity panel appears only in the
    /// view that matches, so one plan's work never shows on another plan.
    enum Job: Equatable {
        case plan(UUID)    // revise or build an existing plan
        case draft(UUID)   // a new plan or explanation, keyed by Draft.id
    }

    /// Set on every send. Cleared by `stop`, and kept after a run finishes so the
    /// cost and the result stay on the screen that asked for them.
    private(set) var job: Job?

    func isWorking(on planID: UUID) -> Bool {
        job == .plan(planID)
    }

    func isWorking(onDraft draftID: UUID) -> Bool {
        job == .draft(draftID)
    }

    enum State: Equatable {
        case idle
        case starting
        case working(String)      // what Claude is doing right now
        case failed(String)
    }

    /// A plan the user asked for, which does not exist yet.
    ///
    /// The New Plan sheet closes as soon as it sends the request, so this is
    /// what the main screen shows in its place. It lives until the plan lands
    /// and the presenter opens.
    struct Draft: Equatable, Identifiable {
        let id = UUID()
        let request: String
        let projectPath: String
        let kind: PlanKind
        /// The staged image files, already copied into Flow's own storage.
        let imagePaths: [String]
    }

    /// Set while Claude writes a plan the user asked for in the sheet.
    private(set) var draft: Draft?

    struct TranscriptEntry: Identifiable {
        let id = UUID()
        let text: String
        let isTool: Bool
    }

    private(set) var state: State = .idle
    private(set) var transcript: [TranscriptEntry] = []
    private(set) var lastCostUSD: Double?
    private(set) var lastDurationMS: Int?
    /// Set when the session is denied a tool, so the UI can explain rather
    /// than look stuck.
    private(set) var deniedTools: [String] = []

    var isRunning: Bool {
        if case .idle = state { return false }
        if case .failed = state { return false }
        return true
    }

    private let paths: FlowPaths
    private let settings: AgentSettings
    private var process: Process?
    private var stdin: FileHandle?
    private var buffer = LineBuffer()
    private var onFinished: ((StreamJSON.Event.Result) -> Void)?

    init(paths: FlowPaths = .default, settings: AgentSettings = .shared) {
        self.paths = paths
        self.settings = settings
    }

    // MARK: Running a revision

    /// Asks Claude to revise a plan from the comments on it. Resumes the same
    /// conversation on later rounds, so Claude remembers what it already
    /// decided.
    func revise(plan: Plan, openComments: Int) {
        let noun = plan.purpose == .explanation ? "question" : "comment"
        let subject = plan.purpose == .explanation ? "Explanation" : "Plan"
        let prompt = """
            \(subject) \(plan.id.uuidString) in Flow has \(openComments) open \(noun)\(openComments == 1 ? "" : "s") \
            from the user.

            1. Call get_comments to read them. Each one quotes the exact text or diagram node it points at.
            2. Treat every \(noun) as a change request. Read the project files you need to answer it well.
            3. Call revise_plan with the COMPLETE new slide list, not only the slides you changed.
            4. Call resolve_comments with one line per \(noun) saying what you changed.

            If you disagree with a \(noun), say so in its reply and pass keep_open: true instead of \
            changing the plan. Never leave a \(noun) unanswered.

            \(AuthorRules.narration)
            """
        // Revising rewrites the plan, never the code.
        send(prompt, job: .plan(plan.id), workingDirectory: plan.project, access: .planning)
    }

    /// Asks Claude to write a brand new plan and publish it to Flow. This is
    /// how Flow is used to plan changes to itself: describe the change, and the
    /// plan appears in the library.
    func createPlan(request: String, projectPath: String, imagePaths: [String] = []) {
        let draft = Draft(request: request, projectPath: projectPath, kind: .change, imagePaths: imagePaths)
        self.draft = draft
        let prompt = """
            Write a plan for this change, and present it in Flow.

            \(request)
            \(Self.imageRule(imagePaths))

            The project is at \(projectPath). Read whatever you need there first. \
            The plan must name real files and fit how the code actually works.

            Then call present_plan with project set to \(projectPath). Author it for \
            someone who watches and listens:

            - One idea per slide, starting with a title slide.
            - Three to five bullets on a bullets slide, never more.
            - Two diagram slides: the flow today, then the flow after the change.
            - A sequenceDiagram in both, unless the subject has no order.
            - The same Mermaid node ids in both diagrams.
            - diagramSteps on every diagram slide, to walk it node by node.
            - A code slide with one sample of the change, 20 lines at most.
            - The paths you change, named in the bullets of the slides that change them.

            \(AuthorRules.storyBeats)

            \(AuthorRules.questions)

            \(AuthorRules.narration)

            \(AuthorRules.quiz)

            Name the real files, types and functions the change touches. A plan that \
            only describes intent is hard to check.

            \(Self.simplifiedEnglishRule)

            Do not edit any files. This is a plan, not an implementation.
            """
        send(prompt, job: .draft(draft.id), workingDirectory: projectPath, access: .planning)
    }

    /// Asks Claude to explain how something works, and to present the answer in
    /// Flow. The answer is a document in the same library, with a different
    /// purpose: it describes the code that exists, and asks for no change.
    func explain(request: String, projectPath: String, imagePaths: [String] = []) {
        let draft = Draft(request: request, projectPath: projectPath, kind: .explanation, imagePaths: imagePaths)
        self.draft = draft
        let prompt = """
            Explain this, and present the explanation in Flow.

            \(request)
            \(Self.imageRule(imagePaths))

            The project is at \(projectPath). Read the code that answers the question \
            first. Explain what the code does today. Do not propose a change.

            Then call explain_in_flow with project set to \(projectPath). Author it for \
            someone who watches and listens:

            - One idea per slide, starting with a title slide that names the question.
            - Three to five bullets on a bullets slide, never more.
            - A diagram slide for the parts and the calls between them.
            - A sequenceDiagram there, unless the subject has no order.
            - A stable, meaningful id on every Mermaid node.
            - diagramSteps on every diagram slide, to walk it node by node.
            - A code slide with the real function or type, 20 lines at most.
            - The files that hold the concept, named in the bullets about them.

            \(AuthorRules.questions)

            \(AuthorRules.narration)

            \(Self.simplifiedEnglishRule)

            Do not edit any files. This is an explanation, not a change.
            """
        send(prompt, job: .draft(draft.id), workingDirectory: projectPath, access: .planning)
    }

    /// Names the pictures the user attached, so Claude reads them before it
    /// writes a word. Empty when there are none, so the prompt does not change.
    private static func imageRule(_ paths: [String]) -> String {
        guard !paths.isEmpty else { return "" }
        let list = paths.map { "- \($0)" }.joined(separator: "\n")
        return """

            The user attached \(paths.count) image\(paths.count == 1 ? "" : "s"). Read each one with the \
            Read tool before you write anything. Treat a picture as evidence.

            \(list)
            """
    }

    /// Drops the draft once the plan it asked for exists.
    func clearDraft() {
        draft = nil
    }

    /// The same wording in every prompt, so the words do not drift apart.
    private static let simplifiedEnglishRule = """
        Write everything in Simplified Technical English (ASD-STE100): short \
        sentences, 20 words for an instruction and 25 for a description, active \
        voice, simple present tense, one idea per sentence, and the same word for \
        the same thing throughout. No idioms and no metaphors.
        """

    /// Builds the plan, in the project it belongs to.
    ///
    /// This is the only path that may change the user's files, and it runs only
    /// when they press Build.
    func build(plan: Plan) {
        guard plan.purpose == .change else {
            fail("This is an explanation, not a plan for a change, so there is nothing to build.")
            return
        }
        guard let project = plan.project, FileManager.default.fileExists(atPath: project) else {
            fail("This plan has no project directory on this machine, so there is nothing to build.")
            return
        }
        let prompt = """
            Implement plan \(plan.id.uuidString), which is in Flow.

            1. Call get_plan to read it. The slides are the spec, in order.
            2. Build it in \(project). The paths in the plan say where to start, not where to stop.
            3. Build and test as you go. Do not say it is done unless it compiles and \
            the tests pass.
            4. If part of the plan turns out to be wrong, stop and say so rather than \
            quietly building something else.
            5. Where what you built differs from the plan, call revise_plan so the plan \
            describes the code that now exists.

            Do not commit anything, and do not run git commands that discard work. Leave \
            the changes in the working tree.
            """
        send(prompt, job: .plan(plan.id), workingDirectory: project, access: .building)
    }

    /// Sends a message, starting the session first if it is not running.
    ///
    /// The access level is fixed when the process starts, so switching between
    /// planning and building replaces the running session.
    func send(
        _ prompt: String,
        job: Job,
        workingDirectory: String?,
        access: Access
    ) {
        if process != nil, access != self.access { stop() }
        // The model is a launch flag, so a new model needs a new process. The
        // stored session resumes, so Claude keeps what it already decided.
        if process != nil, runningModel != settings.model { restart() }
        self.access = access
        self.job = job
        // Only an existing plan has a stored conversation to resume.
        let planID: UUID? = if case .plan(let id) = job { id } else { nil }
        send(prompt, planID: planID, workingDirectory: workingDirectory)
    }

    private func send(_ prompt: String, planID: UUID?, workingDirectory: String?) {
        do {
            if process == nil {
                try start(planID: planID, workingDirectory: workingDirectory)
            }
            let data = try StreamJSON.UserMessage(prompt).encoded()
            try stdin?.write(contentsOf: data)
            state = .working("Thinking")
        } catch {
            fail("Could not talk to Claude Code: \(error.localizedDescription)")
        }
    }

    /// Ends the process but keeps the job and the draft, unlike `stop()`.
    private func restart() {
        process?.terminate()
        cleanUp()
    }

    func stop() {
        process?.terminate()
        cleanUp()
        if isRunning { state = .idle }
        // The user cancelled, so the plan they asked for is not coming.
        draft = nil
        job = nil
    }

    // MARK: Process

    private func start(planID: UUID?, workingDirectory: String?) throws {
        state = .starting
        transcript.removeAll()
        deniedTools.removeAll()

        guard let binary = settings.resolveClaudeBinary() else {
            throw AgentError.binaryNotFound
        }
        try paths.createDirectories()
        try writeMCPConfigIfNeeded()

        let process = Process()
        process.executableURL = binary
        process.arguments = arguments(planID: planID, workingDirectory: workingDirectory)
        runningModel = settings.model

        // A GUI app launched from Finder has almost no PATH, and `claude`
        // shells out to other tools. Give it a usable one.
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = settings.searchPath()
        process.environment = environment

        if let workingDirectory, FileManager.default.fileExists(atPath: workingDirectory) {
            process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)
        }

        let input = Pipe(), output = Pipe(), errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors

        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            Task { @MainActor in self?.received(data) }
        }

        // Claude Code writes real errors here (auth, bad flags). Keep the tail
        // so a failure can say what actually went wrong. The reader and the
        // termination handler run on different threads, hence the lock.
        let stderrTail = LockedText()
        errors.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            stderrTail.append(String(decoding: data, as: UTF8.self))
        }

        process.terminationHandler = { [weak self] finished in
            let tail = stderrTail.value
            Task { @MainActor in
                // A restart already replaced this process. Its end is no news.
                guard let self, self.process == nil || self.process === finished else { return }
                self.processEnded(status: finished.terminationStatus, stderr: tail)
            }
        }

        try process.run()
        self.process = process
        self.stdin = input.fileHandleForWriting
    }

    private func arguments(planID: UUID?, workingDirectory: String?) -> [String] {
        var arguments = [
            "--print",
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            // Claude Code refuses stream-json output without this.
            "--verbose",
            "--mcp-config", paths.mcpConfig.path,
            "--strict-mcp-config",
            // Planning reads; building also edits. See `Access`.
            "--allowedTools", access.allowedTools,
            "--permission-mode", "acceptEdits",
            // Nothing may block waiting for a human. Anything outside
            // --allowedTools is denied instead of prompting.
            "--permission-prompts", "none",
            "--model", settings.model,
        ]
        if let existing = storedSessionID(for: planID) {
            arguments += ["--resume", existing]
        } else {
            arguments += ["--session-id", UUID().uuidString]
        }
        if let workingDirectory {
            arguments += ["--add-dir", workingDirectory]
        }
        // The pictures live under the Flow root, not in the project, so the
        // session needs that directory too.
        arguments += ["--add-dir", paths.root.path]
        if let budget = settings.maximumSpendUSD {
            arguments += ["--max-budget-usd", String(budget)]
        }
        return arguments
    }

    // MARK: Reading the stream

    private func received(_ data: Data) {
        for line in buffer.lines(from: data) {
            guard let event = StreamJSON.decode(line: line) else { continue }
            handle(event)
        }
    }

    private func handle(_ event: StreamJSON.Event) {
        switch event {
        case .ready(let sessionID, let servers):
            currentSessionID = sessionID
            state = .working("Reading your comments")
            if let flow = servers.first(where: { $0.name == "flow" }), !flow.isConnected {
                fail("Flow's MCP server did not connect (status: \(flow.status)). Run scripts/install.sh.")
            }

        case .text(let text):
            transcript.append(TranscriptEntry(text: text, isTool: false))

        case .toolUse(let name):
            let description = Self.describe(tool: name)
            state = .working(description)
            transcript.append(TranscriptEntry(text: description, isTool: true))

        case .finished(let result):
            lastCostUSD = result.costUSD
            lastDurationMS = result.durationMS
            deniedTools = result.permissionDenials
            if result.isError {
                fail(result.text.isEmpty ? "Claude Code reported an error." : result.text)
            } else {
                state = .idle
                if !result.text.isEmpty {
                    transcript.append(TranscriptEntry(text: result.text, isTool: false))
                }
                onFinished?(result)
            }

        case .other:
            break
        }
    }

    /// Turns a tool name into something worth showing a person.
    static func describe(tool name: String) -> String {
        switch name {
        case "mcp__flow__get_comments": return "Reading your comments"
        case "mcp__flow__revise_plan": return "Rewriting the slides"
        case "mcp__flow__resolve_comments": return "Replying to your comments"
        case "mcp__flow__get_plan": return "Reading the plan"
        case "mcp__flow__present_plan": return "Writing the slides"
        case "mcp__flow__explain_in_flow": return "Writing the explanation"
        case "mcp__flow__list_plans": return "Looking through your plans"
        case "Read": return "Reading your code"
        case "Grep", "Glob": return "Searching your code"
        default: return "Using \(name)"
        }
    }

    // MARK: Session ids

    private var currentSessionID: String? {
        didSet {
            guard let currentSessionID, let planID = currentPlanID,
                  let folder = paths.folder(for: planID) else { return }
            try? FlowJSON.writeAtomically(
                StoredSession(sessionID: currentSessionID, updatedAt: Date()),
                to: folder.sessionFile
            )
        }
    }
    private var currentPlanID: UUID?

    private func storedSessionID(for planID: UUID?) -> String? {
        currentPlanID = planID
        guard let planID else { return nil }
        guard let folder = paths.folder(for: planID),
              let data = try? Data(contentsOf: folder.sessionFile),
              let stored = try? FlowJSON.decoder.decode(StoredSession.self, from: data) else { return nil }
        return stored.sessionID
    }

    // MARK: MCP config

    /// Points Flow's session at the `flow-mcp` binary. Written once, then left
    /// alone so the user can edit it.
    /// Rewritten every launch rather than written once. It carries this build's
    /// library path, and a development build must never be handed the stable
    /// build's config — that would have the server writing plans into the
    /// library the other app is using.
    private func writeMCPConfigIfNeeded() throws {
        guard let binary = settings.resolveFlowMCPBinary() else { throw AgentError.mcpBinaryNotFound }
        let config: [String: Any] = [
            "mcpServers": [
                "flow": [
                    "command": binary.path,
                    "args": [],
                    "env": ["FLOW_HOME": paths.root.path],
                ]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted])
        try data.write(to: paths.mcpConfig, options: .atomic)
    }

    // MARK: Failure

    private func processEnded(status: Int32, stderr: String) {
        cleanUp()
        guard isRunning else { return }
        // A clean exit after a result is normal; only an unexpected one is a failure.
        if status != 0 {
            let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            fail(detail.isEmpty ? "Claude Code exited with status \(status)." : detail)
        } else {
            state = .idle
        }
    }

    private func fail(_ message: String) {
        state = .failed(message)
    }

    private func cleanUp() {
        (process?.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        (process?.standardError as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        try? stdin?.close()
        stdin = nil
        process = nil
        buffer = LineBuffer()
    }
}

/// Remembers which Claude session belongs to a plan, so a second revision
/// resumes the same conversation.
///
/// Declared at file scope on purpose: as a local type inside the `didSet` of an
/// `@Observable` property it crashes the Swift 6.3 compiler in IRGen
/// ("Global is external, but doesn't have external or weak linkage!").
private struct StoredSession: Codable {
    let sessionID: String
    let updatedAt: Date
}

/// A small thread-safe string, for text collected on a file-handle callback
/// and read from the process's termination handler.
final class LockedText: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""

    func append(_ more: String) {
        lock.lock()
        defer { lock.unlock() }
        text = String((text + more).suffix(2000))
    }

    var value: String {
        lock.lock()
        defer { lock.unlock() }
        return text
    }
}

enum AgentError: LocalizedError {
    case binaryNotFound
    case mcpBinaryNotFound

    var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            return "Flow could not find the `claude` command. Set its path in Settings."
        case .mcpBinaryNotFound:
            return "Flow could not find `flow-mcp`. Run scripts/install.sh, or set its path in Settings."
        }
    }
}
