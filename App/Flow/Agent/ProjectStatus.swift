import Foundation

/// What git says about a project, asked just before Flow is allowed to edit it.
///
/// Building writes to real files. Knowing whether the work already there is
/// committed is the difference between "I can undo this" and "I cannot", so the
/// confirmation says it plainly rather than assuming.
struct ProjectStatus: Sendable {

    let isRepository: Bool
    /// Files added, changed or deleted but not committed.
    let uncommittedFiles: Int
    let branch: String?

    var isClean: Bool { isRepository && uncommittedFiles == 0 }

    static func read(at path: String) -> ProjectStatus {
        guard FileManager.default.fileExists(atPath: path) else {
            return ProjectStatus(isRepository: false, uncommittedFiles: 0, branch: nil)
        }
        guard let porcelain = git(["status", "--porcelain"], at: path) else {
            return ProjectStatus(isRepository: false, uncommittedFiles: 0, branch: nil)
        }
        let changed = porcelain
            .split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .count
        let branch = git(["rev-parse", "--abbrev-ref", "HEAD"], at: path)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return ProjectStatus(
            isRepository: true,
            uncommittedFiles: changed,
            branch: (branch?.isEmpty ?? true) ? nil : branch
        )
    }

    /// Returns nil when git is missing or the directory is not a repository.
    private static func git(_ arguments: [String], at path: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git", "-C", path] + arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// One line for the confirmation dialog.
    var summary: String {
        guard isRepository else {
            return "This folder is not a git repository, so there is no way to undo what Flow changes."
        }
        let place = branch.map { "on \($0)" } ?? ""
        if uncommittedFiles == 0 {
            return "Working tree is clean \(place). You can undo anything Flow changes with git."
        }
        return "\(uncommittedFiles) uncommitted file\(uncommittedFiles == 1 ? "" : "s") \(place). "
            + "Flow's changes will be mixed in with them. Commit or stash first if you want them separable."
    }
}
