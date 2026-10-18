import Foundation
import FlowCore

/// Settings for the embedded Claude session, and the binary discovery it
/// needs.
///
/// A GUI app launched from Finder does not inherit the terminal's `PATH`, so
/// nothing here may assume `claude` is simply "on the path".
@MainActor
@Observable
final class AgentSettings {

    static let shared = AgentSettings()

    /// Set by the user in Settings when discovery fails.
    var claudeBinaryOverride: String {
        didSet { UserDefaults.standard.set(claudeBinaryOverride, forKey: Keys.claudeBinary) }
    }
    var flowMCPBinaryOverride: String {
        didSet { UserDefaults.standard.set(flowMCPBinaryOverride, forKey: Keys.flowMCPBinary) }
    }
    var model: String {
        didSet { UserDefaults.standard.set(model, forKey: Keys.model) }
    }

    /// The models the user can pick, as Claude Code aliases and their names.
    /// Settings and the new plan sheet both offer this list.
    static let models: [(alias: String, name: String)] = [
        ("opus", "Opus"),
        ("sonnet", "Sonnet"),
        ("haiku", "Haiku"),
    ]
    /// A ceiling on what one revision may spend. `nil` means no ceiling.
    var maximumSpendUSD: Double? {
        didSet {
            UserDefaults.standard.set(maximumSpendUSD ?? 0, forKey: Keys.maximumSpend)
        }
    }

    private enum Keys {
        static let claudeBinary = "agent.claudeBinary"
        static let flowMCPBinary = "agent.flowMCPBinary"
        static let model = "agent.model"
        static let maximumSpend = "agent.maximumSpendUSD"
    }

    init() {
        let defaults = UserDefaults.standard
        claudeBinaryOverride = defaults.string(forKey: Keys.claudeBinary) ?? ""
        flowMCPBinaryOverride = defaults.string(forKey: Keys.flowMCPBinary) ?? ""
        model = defaults.string(forKey: Keys.model) ?? "opus"
        let spend = defaults.double(forKey: Keys.maximumSpend)
        maximumSpendUSD = spend > 0 ? spend : nil
    }

    // MARK: Finding binaries

    /// Where `claude` usually lives, in the order worth trying.
    private var claudeCandidates: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "\(home)/.local/bin/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
            "\(home)/.claude/local/claude",
        ]
    }

    func resolveClaudeBinary() -> URL? {
        if !claudeBinaryOverride.isEmpty {
            let url = URL(fileURLWithPath: claudeBinaryOverride)
            return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
        }
        return firstExecutable(claudeCandidates) ?? searchLoginShell(for: "claude")
    }

    /// `flow-mcp` ships beside the app, or is built into the repo's .build
    /// directory during development.
    func resolveFlowMCPBinary() -> URL? {
        if !flowMCPBinaryOverride.isEmpty {
            let url = URL(fileURLWithPath: flowMCPBinaryOverride)
            return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
        }
        var candidates: [String] = []
        if let bundled = Bundle.main.url(forAuxiliaryExecutable: "flow-mcp") {
            candidates.append(bundled.path)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        candidates += [
            "\(home)/.local/bin/flow-mcp",
            "/usr/local/bin/flow-mcp",
            "\(home)/Documents/coding/flow/.build/release/flow-mcp",
        ]
        return firstExecutable(candidates)
    }

    private func firstExecutable(_ paths: [String]) -> URL? {
        for path in paths where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    /// Last resort: ask a login shell where the command is, which picks up
    /// whatever the user's profile puts on the path.
    private func searchLoginShell(for command: String) -> URL? {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-lc", "command -v \(command)"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty, FileManager.default.isExecutableFile(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    /// A `PATH` for the child process. Claude Code shells out to git and other
    /// tools, and would otherwise get almost nothing from a Finder launch.
    func searchPath() -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var entries = [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
        ]
        if let inherited = ProcessInfo.processInfo.environment["PATH"] {
            entries += inherited.split(separator: ":").map(String.init)
        }
        var seen = Set<String>()
        return entries.filter { seen.insert($0).inserted }.joined(separator: ":")
    }
}
