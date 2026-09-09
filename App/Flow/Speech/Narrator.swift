import AVFoundation
import Foundation
import FlowCore
import os

/// Speaks slide narration, and synthesises the *next* slide while the current
/// one plays. That look-ahead is what makes advancing feel instant instead of
/// pausing for a second on every slide.
@MainActor
@Observable
final class Narrator {

    enum EngineChoice: String, CaseIterable {
        case kokoro
        case system

        var label: String {
            switch self {
            case .kokoro: return "Kokoro (local, natural)"
            case .system: return "System voice (always available)"
            }
        }
    }

    private(set) var isSpeaking = false
    private(set) var status: String?
    /// True once Kokoro is downloaded and warm.
    private(set) var isKokoroReady = false
    private(set) var activeEngineName = "System voice"

    /// The user's choice. Falls back to the system voice when Kokoro cannot run.
    var enabled = true
    var choice: EngineChoice = .kokoro
    var voice: String = KokoroSpeechEngine.defaultVoice
    var speed: Float = 1.0

    /// Called when a slide's narration finishes, so the presenter can
    /// auto-advance.
    var onFinishedSpeaking: (() -> Void)?

    private let engineNode = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let kokoro: KokoroSpeechEngine
    private let system = SystemSpeechEngine()
    private let paths: FlowPaths
    private var currentPlanID: UUID?

    /// `log show --predicate 'subsystem == "com.flow.Flow"'` says which engine
    /// is really speaking, which the status line alone cannot prove.
    private let log = Logger(subsystem: "com.flow.Flow", category: "speech")

    /// Narration is synthesised sentence by sentence, so playback can start on
    /// the first sentence while the rest is still being made.
    private var cache: [UUID: [SpeechAudio]] = [:]
    private var inFlight: [UUID: Task<[SpeechAudio], Never>] = [:]
    private var currentSlideID: UUID?

    /// Held while a presentation is running. Without it macOS App Nap throttles
    /// Flow whenever its window is not in front, and the first sentence after a
    /// quiet spell takes ten seconds instead of one.
    private var activity: NSObjectProtocol?

    init(paths: FlowPaths = .default) {
        self.paths = paths
        kokoro = KokoroSpeechEngine(cacheDirectory: paths.models)
        engineNode.attach(player)
    }

    // MARK: Model setup

    /// Downloads and warms Kokoro. Safe to call at launch; the app stays usable
    /// on the system voice while it runs.
    func prepareKokoro() async {
        guard choice == .kokoro, !isKokoroReady else { return }
        status = "Preparing the voice model"
        do {
            await kokoro.setVoice(voice)
            await kokoro.setSpeed(speed)
            try await kokoro.prepare { [weak self] message in
                Task { @MainActor in self?.status = message }
            }
            isKokoroReady = true
            activeEngineName = kokoro.name
            status = nil
            log.notice("Kokoro is ready. Voice \(self.voice, privacy: .public).")
        } catch {
            // Not fatal. The system voice covers it, and the user is told which
            // engine is actually speaking.
            isKokoroReady = false
            activeEngineName = system.name
            status = "Kokoro is unavailable, using the system voice. \(error.localizedDescription)"
            log.error("Kokoro failed, falling back to the system voice: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Speaking

    /// Speaks one slide, then synthesises the next.
    ///
    /// The next slide is only started once this one is fully synthesised.
    /// Running both at once makes them share the GPU, and the slide actually
    /// being spoken then falls behind its own playback.
    func speak(slide: Slide, next: Slide?, planID: UUID) {
        guard enabled else { return }
        beginActivity()
        currentSlideID = slide.id
        currentPlanID = planID
        Task {
            await play(slide: slide, planID: planID)
            if let next, currentSlideID == slide.id { prefetch(next, planID: planID) }
        }
    }

    /// Drops cached audio for narration a revision removed.
    func pruneCache(for plan: Plan) {
        guard let cache = SpeechCache(planID: plan.id, paths: paths) else { return }
        let texts = plan.slides.flatMap { Self.chunks(in: $0.narration) }
        cache.prune(keeping: texts, voice: voice, speed: speed)
    }

    func stop() {
        player.stop()
        isSpeaking = false
        currentSlideID = nil
    }

    private func beginActivity() {
        guard activity == nil else { return }
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .latencyCritical],
            reason: "Synthesising slide narration"
        )
    }

    private func endActivity() {
        guard let activity else { return }
        ProcessInfo.processInfo.endActivity(activity)
        self.activity = nil
    }

    func toggle() {
        enabled.toggle()
        if !enabled { stop() }
    }

    /// Speaks a slide, starting as soon as its first sentence is ready rather
    /// than waiting for the whole thing. On a five second slide this is the
    /// difference between speaking after about one second and after four.
    private func play(slide: Slide, planID: UUID) async {
        if let chunks = cache[slide.id] {
            schedule(chunks, for: slide.id)
            return
        }

        let pieces = Self.chunks(in: slide.narration)
        guard !pieces.isEmpty else { return }

        var produced: [SpeechAudio] = []
        var started = false

        for (index, piece) in pieces.enumerated() {
            guard let audio = await synthesize(piece, planID: planID) else { continue }
            // The user may have advanced while this sentence was synthesising.
            guard currentSlideID == slide.id, enabled else { return }

            produced.append(audio)
            let isLast = index == pieces.count - 1
            if !started {
                started = true
                player.stop()
                isSpeaking = true
            }
            enqueue(audio, slideID: slide.id, isLast: isLast)
            if index == 0 { player.play() }
        }

        cache[slide.id] = produced
    }

    /// Plays chunks that were synthesised earlier, in order.
    private func schedule(_ chunks: [SpeechAudio], for slideID: UUID) {
        guard !chunks.isEmpty else { return }
        player.stop()
        isSpeaking = true
        for (index, audio) in chunks.enumerated() {
            enqueue(audio, slideID: slideID, isLast: index == chunks.count - 1)
        }
        player.play()
    }

    /// Appends one chunk to the player's queue. `AVAudioPlayerNode` plays
    /// scheduled buffers back to back, so the sentences join seamlessly.
    private func enqueue(_ audio: SpeechAudio, slideID: UUID, isLast: Bool) {
        guard let buffer = audio.makeBuffer() else { return }
        do {
            try start(format: buffer.format)
        } catch {
            status = "Could not start audio: \(error.localizedDescription)"
            return
        }
        player.scheduleBuffer(buffer, at: nil) { [weak self] in
            guard isLast else { return }
            Task { @MainActor in
                guard let self, self.currentSlideID == slideID else { return }
                self.isSpeaking = false
                self.onFinishedSpeaking?()
            }
        }
    }

    /// Splits narration into at most two pieces: the first sentence, then
    /// everything else.
    ///
    /// Synthesis costs about a second of fixed overhead per call and then runs
    /// at roughly five times real time, so every extra piece is expensive.
    /// Splitting off the first sentence gets the first word out in about a
    /// second; splitting the rest as well would only pay the overhead again.
    static func chunks(in text: String) -> [String] {
        let parts = sentences(in: text)
        guard parts.count > 1 else { return parts }
        // Only worth splitting when the opener is short enough to be quick.
        guard parts[0].count <= 120 else { return [text] }
        return [parts[0], parts.dropFirst().joined(separator: " ")]
    }

    /// Splits narration into sentences.
    static func sentences(in text: String) -> [String] {
        var out: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if character == "." || character == "!" || character == "?" {
                let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.count > 1 { out.append(trimmed) }
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { out.append(tail) }
        return out.isEmpty ? [text] : out
    }

    /// The engine must be reconnected when the sample rate changes, which it
    /// does when Kokoro (24 kHz) takes over from the system voice.
    private func start(format: AVAudioFormat) throws {
        if engineNode.isRunning, player.outputFormat(forBus: 0).sampleRate == format.sampleRate {
            return
        }
        engineNode.stop()
        engineNode.disconnectNodeOutput(player)
        engineNode.connect(player, to: engineNode.mainMixerNode, format: format)
        try engineNode.start()
    }

    // MARK: Synthesis and look-ahead

    /// Synthesises one sentence, falling back to the system voice rather than
    /// going silent.
    private func synthesize(_ text: String, planID: UUID) async -> SpeechAudio? {
        // A plan presented a second time, or a slide a revision did not touch,
        // costs nothing at all.
        let cache = SpeechCache(planID: planID, paths: paths)
        if let cached = cache?.load(text: text, voice: voice, speed: speed) {
            log.info("Cached: \(Double(cached.samples.count) / cached.sampleRate, format: .fixed(precision: 1))s of audio, no synthesis")
            return cached
        }

        let useKokoro = choice == .kokoro && isKokoroReady
        let kokoro = self.kokoro
        let system = self.system
        let log = self.log

        // userInitiated matters: at the default priority MLX gets noticeably
        // less of the GPU while the app is drawing, and synthesis slows to
        // about real time instead of running comfortably ahead of it.
        return await Task(priority: .userInitiated) { () -> SpeechAudio? in
            let started = ContinuousClock.now
            var audio: SpeechAudio?
            if useKokoro {
                do {
                    audio = try await kokoro.synthesize(text)
                } catch {
                    log.error("Kokoro synthesis failed: \(error.localizedDescription, privacy: .public)")
                }
            }
            if audio == nil {
                audio = try? await system.synthesize(text)
            }
            if let audio {
                cache?.save(audio, text: text, voice: voice, speed: speed)
                let took = started.duration(to: .now)
                let millis = took.components.seconds * 1000
                    + Int64(took.components.attoseconds / 1_000_000_000_000_000)
                let seconds = Double(audio.samples.count) / audio.sampleRate
                log.info("\(useKokoro ? "Kokoro" : "System", privacy: .public): \(seconds, format: .fixed(precision: 1))s of audio in \(millis)ms")
            }
            return audio
        }.value
    }

    /// Synthesises the next slide in the background, so advancing to it starts
    /// speaking at once.
    private func prefetch(_ slide: Slide, planID: UUID) {
        guard cache[slide.id] == nil, inFlight[slide.id] == nil else { return }
        inFlight[slide.id] = Task { [weak self] in
            guard let self else { return [] }
            var chunks: [SpeechAudio] = []
            for piece in Self.chunks(in: slide.narration) {
                guard let audio = await self.synthesize(piece, planID: planID) else { continue }
                chunks.append(audio)
            }
            self.inFlight[slide.id] = nil
            if !chunks.isEmpty { self.cache[slide.id] = chunks }
            return chunks
        }
    }

    /// Dropped when a plan closes, so a long presentation does not hold every
    /// slide's audio for the rest of the session.
    func clearCache() {
        endActivity()
        cache.removeAll()
        inFlight.values.forEach { $0.cancel() }
        inFlight.removeAll()
    }

    func applyVoiceSettings() async {
        await kokoro.setVoice(voice)
        await kokoro.setSpeed(speed)
        clearCache()
    }
}
