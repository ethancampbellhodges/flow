import Foundation

/// Watches Flow's storage with FSEvents and reports changes as an async
/// stream. This is how the app learns that `flow-mcp` wrote a plan, without
/// any socket between the two processes.
public final class PlanWatcher: @unchecked Sendable {

    public enum Change: Sendable {
        case plans
        case comments
        case presentRequested
    }

    #if canImport(CoreServices)
    private var stream: FSEventStreamRef?
    #else
    private var pollTimer: DispatchSourceTimer?
    private var snapshot: [String: Date] = [:]
    #endif
    private let queue = DispatchQueue(label: "com.flow.planwatcher")
    private var handler: (@Sendable (Change) -> Void)?
    private var pending: Set<String> = []
    private var debounce: DispatchWorkItem?

    public let paths: FlowPaths

    public init(paths: FlowPaths = .default) {
        self.paths = paths
    }

    deinit { stop() }

    /// Emits a change after a short quiet period, so one revision that
    /// rewrites several files produces one update, not five.
    public func start(onChange: @escaping @Sendable (Change) -> Void) {
        stop()
        self.handler = onChange
        try? paths.createDirectories()

        startWatching()
    }

    #if canImport(CoreServices)
    private func startWatching() {
        let watched = [paths.root.path] as CFArray
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, info, count, eventPaths, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<PlanWatcher>.fromOpaque(info).takeUnretainedValue()
            // Safe because the stream is created with UseCFTypes.
            guard let changed = unsafeBitCast(eventPaths, to: CFArray.self) as? [String] else { return }
            watcher.received(paths: Array(changed.prefix(Int(count))))
        }

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            watched,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.1,
            // UseCFTypes is required. Without it `eventPaths` is a C `char **`,
            // and bridging that to NSArray reads garbage and segfaults.
            FSEventStreamCreateFlags(
                kFSEventStreamCreateFlagFileEvents
                    | kFSEventStreamCreateFlagNoDefer
                    | kFSEventStreamCreateFlagUseCFTypes
            )
        ) else { return }

        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    public func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }
    #else
    /// No FSEvents off Apple platforms (Linux builds, CI): poll modification
    /// times instead. Slower to notice a change, but the same debounce and
    /// classification run on top of it.
    private func startWatching() {
        snapshot = scan()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.1, repeating: 0.1)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let current = self.scan()
            let changed = current.filter { self.snapshot[$0.key] != $0.value }.keys
                + self.snapshot.keys.filter { current[$0] == nil }
            self.snapshot = current
            if !changed.isEmpty { self.received(paths: Array(changed)) }
        }
        pollTimer = timer
        timer.resume()
    }

    public func stop() {
        pollTimer?.cancel()
        pollTimer = nil
    }

    private func scan() -> [String: Date] {
        var result: [String: Date] = [:]
        guard let walker = FileManager.default.enumerator(
            at: paths.root, includingPropertiesForKeys: [.contentModificationDateKey]
        ) else { return result }
        for case let url as URL in walker {
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate
            result[url.path] = date ?? .distantPast
        }
        return result
    }
    #endif

    private func received(paths: [String]) {
        queue.async {
            for path in paths {
                // Ignore the temp files that atomic writes leave behind.
                if (path as NSString).lastPathComponent.hasPrefix(".") { continue }
                self.pending.insert(path)
            }
            guard !self.pending.isEmpty else { return }

            self.debounce?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self, let handler = self.handler else { return }
                let changed = self.pending
                self.pending.removeAll()
                for change in self.classify(changed) {
                    handler(change)
                }
            }
            self.debounce = work
            self.queue.asyncAfter(deadline: .now() + 0.15, execute: work)
        }
    }

    /// Everything about a plan now lives in one folder, so the file name says
    /// what changed.
    ///
    /// Paths are compared after resolving symlinks: FSEvents reports the real
    /// path (`/private/var/...`), which does not match a path built from
    /// `/var/...`.
    func classify(_ changed: Set<String>) -> [Change] {
        var changes: [Change] = []
        let resolved = Set(changed.map(Self.resolve))
        let signal = Self.resolve(paths.presentSignal.path)
        if resolved.contains(signal) { changes.append(.presentRequested) }

        let plansPath = Self.resolve(paths.plans.path)
        let inPlans = resolved.filter { $0.hasPrefix(plansPath) }
        if inPlans.contains(where: { ($0 as NSString).lastPathComponent == "comments.json" }) {
            changes.append(.comments)
        }
        if inPlans.contains(where: { ($0 as NSString).lastPathComponent != "comments.json" }) {
            changes.append(.plans)
        }
        return changes
    }

    /// Resolves the existing part of a path, so a file that has not been
    /// created yet still compares correctly.
    static func resolve(_ path: String) -> String {
        let url = URL(fileURLWithPath: path)
        if FileManager.default.fileExists(atPath: path) {
            return url.resolvingSymlinksInPath().path
        }
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath()
        return parent.appendingPathComponent(url.lastPathComponent).path
    }
}
