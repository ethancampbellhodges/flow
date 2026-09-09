import Foundation
import Testing
@testable import FlowCore

@Suite struct PlanWatcherTests {

    /// Exercises the real FSEvents callback. This is the test that catches the
    /// `char **` vs `CFArray` mistake: without
    /// `kFSEventStreamCreateFlagUseCFTypes` the callback segfaults instead of
    /// reporting a change.
    @Test(.timeLimit(.minutes(1)))
    func reportsAPlanWrittenByAnotherProcess() async throws {
        try await withTemporaryFlowHomeAsync { paths in
            let watcher = PlanWatcher(paths: paths)
            let seen = Received()

            watcher.start { change in
                Task { await seen.record(change) }
            }
            defer { watcher.stop() }

            // FSEvents needs a moment before it delivers anything.
            try await Task.sleep(for: .milliseconds(400))
            try PlanStore(paths: paths).create(makePlan())

            try await waitUntil { await seen.contains(.plans) }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func reportsACommentAndAPresentRequestSeparately() async throws {
        try await withTemporaryFlowHomeAsync { paths in
            let store = PlanStore(paths: paths)
            let plan = makePlan()
            try store.create(plan)

            let watcher = PlanWatcher(paths: paths)
            let seen = Received()
            watcher.start { change in
                Task { await seen.record(change) }
            }
            defer { watcher.stop() }

            try await Task.sleep(for: .milliseconds(400))

            try CommentStore(paths: paths).add(Comment(
                planID: plan.id, planVersion: 1, slideID: plan.slides[0].id,
                slideTitle: "Overview", anchor: .slide, text: "note"
            ))
            try await waitUntil { await seen.contains(.comments) }

            try store.signalPresent(id: plan.id)
            try await waitUntil { await seen.contains(.presentRequested) }
        }
    }

    /// A comment file and a plan file in the same folder are told apart.
    @Test func tellsCommentWritesFromPlanWrites() {
        let paths = FlowPaths(root: URL(fileURLWithPath: "/tmp/flow-test"))
        let watcher = PlanWatcher(paths: paths)
        let folder = paths.plans.path + "/2026-01-01-a-plan-abcdef12"

        #expect(watcher.classify([folder + "/comments.json"]) == [.comments])
        #expect(watcher.classify([folder + "/plan.json"]) == [.plans])
        #expect(watcher.classify([paths.presentSignal.path]) == [.presentRequested])

        let both = watcher.classify([folder + "/comments.json", folder + "/plan.json"])
        #expect(both.contains(.comments) && both.contains(.plans))
    }
}

// MARK: Helpers

extension PlanWatcher.Change: Equatable {}

private actor Received {
    private var changes: Set<String> = []

    func record(_ change: PlanWatcher.Change) {
        changes.insert("\(change)")
    }

    func contains(_ change: PlanWatcher.Change) -> Bool {
        changes.contains("\(change)")
    }
}

/// Polls until the condition holds, so the test does not depend on how quickly
/// FSEvents happens to deliver.
private func waitUntil(
    timeout: Duration = .seconds(15),
    _ condition: () async -> Bool
) async throws {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if await condition() { return }
        try await Task.sleep(for: .milliseconds(50))
    }
    Issue.record("Timed out waiting for the watcher to report a change.")
}

private func withTemporaryFlowHomeAsync<T>(_ body: (FlowPaths) async throws -> T) async rethrows -> T {
    let paths = FlowPaths(root: URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("flow-watch-\(UUID().uuidString)", isDirectory: true))
    defer { try? FileManager.default.removeItem(at: paths.root) }
    try? paths.createDirectories()
    return try await body(paths)
}
