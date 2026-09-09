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

    enum State: Equatable {
        case idle
        case starting
        case working(String)      // what Claude is doing right now
        case failed(String)
    }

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
        let prompt = """
            Plan \(plan.id.uuidString) in Flow has \(openComments) open comment\(openComments == 1 ? "" : "s") \
            from the user.

            1. Call get_comments to read them. Each one quotes the exact text or diagram node it points at.
            2. Treat every comment as a change request. Read the project files you need to answer it well.
            3. Call revise_plan with the COMPLETE new slide list, not only the slides you changed.
            4. Call resolve_comments with one line per comment saying what you changed.

            If you disagree with a comment, say so in its reply and pass keep_open: true instead of \
            changing the plan. Never leave a comment unanswered.
            """
        send(prompt, planID: plan.id, workingDirectory: plan.project)
    }

    /// Asks Claude to write a brand new plan and publish it to Flow. This is
    /// how Flow is used to plan changes to itself: describe the change, and the
    /// plan appears in the library.
    func createPlan(request: String, projectPath: String) {
        let prompt = """
            Write a plan for this, and present it in Flow.

            \(request)

            The project is at \(projectPath). Read whatever you need there first —             the plan should name real files and fit how the code actually works,             not describe it in the abstract.

            Then call present_plan with project set to \(projectPath). Author it for             someone watching and listening:

            - One idea per slide, starting with a title slide.
            - Three to six bullets on a bullets slide, never more.
            - A diagram slide with Mermaid for how the pieces fit together.
            - A files slide naming the paths you would change.
            - notes on every slide, written as spoken prose, since they are read aloud.

            Do not edit any files. This is a plan, not an implementation.
            """
        send(prompt, planID: nil, workingDirectory: projectPath)
    }

    /// Sends a message, starting the session first if it is not running.
    func send(_ prompt: String, planID: UUID?, workingDirectory: String?) {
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

    func stop() {
        process?.terminate()
        cleanUp()
        if isRunning { state = .idle }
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
                self?.processEnded(status: finished.terminationStatus, stderr: tail)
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
            // Read the real code, write only into Flow's store.
            "--allowedTools", "mcp__flow__*,Read,Grep,Glob",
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
    private func writeMCPConfigIfNeeded() throws {
        guard !FileManager.default.fileExists(atPath: paths.mcpConfig.path) else { return }
        guard let binary = settings.resolveFlowMCPBinary() else { throw AgentError.mcpBinaryNotFound }
        let config: [String: Any] = [
            "mcpServers": ["flow": ["command": binary.path, "args": []]]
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
