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
        case qwen3
        case supertonic
        case kokoro
        case system

        var label: String {
            switch self {
            case .qwen3: return "Qwen3-TTS (largest, most expressive)"
            case .supertonic: return "Supertonic (fastest, 44.1 kHz)"
            case .kokoro: return "Kokoro (warm, 54 voices)"
            case .system: return "System voice (always available)"
            }
        }

        var defaultVoice: String {
            switch self {
            case .qwen3: return Qwen3SpeechEngine.defaultVoice
            case .supertonic: return SupertonicSpeechEngine.defaultVoice
            case .kokoro: return KokoroSpeechEngine.defaultVoice
            case .system: return ""
            }
        }
    }

    private(set) var isSpeaking = false
    private(set) var status: String?
    /// True once the chosen neural engine is downloaded and warm.
    private(set) var isEngineReady = false
    private(set) var activeEngineName = "System voice"

    /// The user's choice. Falls back to the system voice when Kokoro cannot run.
    var enabled = true
    /// Kokoro is the default. The choice and the voice are saved, so a pick
    /// lasts after a relaunch.
    var choice: EngineChoice = .kokoro {
        didSet { UserDefaults.standard.set(choice.rawValue, forKey: Keys.engine) }
    }
    var voice: String = KokoroSpeechEngine.defaultVoice {
        didSet { UserDefaults.standard.set(voice, forKey: Keys.voice) }
    }
    /// Playback rate, not a synthesis setting.
    ///
    /// Asking a model to speak faster made it drop words: Supertonic divides
    /// its predicted duration by the speed and generates into that shorter
    /// window, so at 1.5x three of four measured clips lost between a third and
    /// two thirds of their speech. Changing the rate during playback keeps every
    /// word, because all the samples are still there.
    var speed: Float = 1.0 {
        didSet {
            let clamped = min(max(speed, Self.slowest), Self.fastest)
            if clamped != speed { speed = clamped; return }
            rateUnit.rate = clamped
            // The user picks a speed once, not once per launch.
            UserDefaults.standard.set(clamped, forKey: Keys.speed)
        }
    }

    static let slowest: Float = 0.75
    static let fastest: Float = 2.0

    private enum Keys {
        static let speed = "narrator.speed"
        static let engine = "narrator.engine"
        static let voice = "narrator.voice"
    }

    /// Called when a slide's narration finishes, so the presenter can
    /// auto-advance.
    var onFinishedSpeaking: (() -> Void)?

    private let engineNode = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    /// Changes the rate without changing the pitch, the way a podcast player
    /// does. Its work happens on the render thread, so a fast setting costs no
    /// extra synthesis.
    private let rateUnit = AVAudioUnitTimePitch()
    private var isGraphConnected = false
    private let qwen3: Qwen3SpeechEngine
    private let supertonic: SupertonicSpeechEngine
    private let kokoro: KokoroSpeechEngine
    private let system = SystemSpeechEngine()
    let paths: FlowPaths
    private var currentPlanID: UUID?

    /// `log show --predicate 'subsystem == "com.flow.Flow"'` says which engine
    /// is really speaking, which the status line alone cannot prove.
    private let log = Logger(subsystem: "com.flow.Flow", category: "speech")

    /// One slide reveal. A bullets slide speaks a line per bullet, so the audio
    /// is cached per step rather than per slide.
    struct StepKey: Hashable {
        let slideID: UUID
        let step: Int
    }

    /// Narration is synthesised sentence by sentence, so playback can start on
    /// the first sentence while the rest is still being made.
    private var cache: [StepKey: [SpeechAudio]] = [:]
    private var inFlight: [StepKey: Task<[SpeechAudio], Never>] = [:]
    private var currentStep: StepKey?

    /// The pieces scheduled for the current step: the frames of audio in each,
    /// and the share of the line each one says. The speed reader reads these
    /// through `playbackFraction`. Ignored by observation, because they change
    /// on every piece and no view draws them directly.
    @ObservationIgnored private var scheduledPieces: [(frames: Double, share: Double)] = []
    /// The size of the whole line: letters while the voice streams, seconds of
    /// audio from the cache. The rest of the line can still be in synthesis
    /// while the first piece plays.
    @ObservationIgnored private var stepShare: Double = 0

    /// Held while a presentation is running. Without it macOS App Nap throttles
    /// Flow whenever its window is not in front, and the first sentence after a
    /// quiet spell takes ten seconds instead of one.
    private var activity: NSObjectProtocol?

    init(paths: FlowPaths = .default) {
        self.paths = paths
        // A stored speed of zero means nothing is stored yet.
        let stored = UserDefaults.standard.float(forKey: Keys.speed)
        if stored > 0 { speed = min(max(stored, Self.slowest), Self.fastest) }
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: Keys.engine), let saved = EngineChoice(rawValue: raw) {
            choice = saved
            // A voice belongs to one engine, so it only counts with its engine.
            voice = defaults.string(forKey: Keys.voice) ?? saved.defaultVoice
        }
        qwen3 = Qwen3SpeechEngine(cacheDirectory: paths.models)
        supertonic = SupertonicSpeechEngine(cacheDirectory: paths.models)
        kokoro = KokoroSpeechEngine(cacheDirectory: paths.models)
        engineNode.attach(player)
        engineNode.attach(rateUnit)
    }

    // MARK: Model setup

    /// Downloads and warms the chosen engine. Safe to call at launch; the app
    /// stays usable on the system voice while it runs.
    func prepareEngine() async {
        guard choice != .system, !isEngineReady else { return }
        if let preparation { return await preparation.value }
        let task = Task { await self.runPreparation() }
        preparation = task
        await task.value
        preparation = nil
    }

    private func runPreparation() async {
        guard choice != .system else { return }
        let chosen = choice
        status = "Preparing the voice model"
        do {
            switch chosen {
            case .qwen3:
                await qwen3.setVoice(voice)
                try await qwen3.prepare { [weak self] fraction, message in
                    Task { @MainActor in self?.report(chosen, fraction, message) }
                }
                activeEngineName = qwen3.name
            case .supertonic:
                await supertonic.setVoice(voice)
                try await supertonic.prepare { [weak self] fraction, message in
                    Task { @MainActor in self?.report(chosen, fraction, message) }
                }
                activeEngineName = supertonic.name
            case .kokoro:
                await kokoro.setVoice(voice)
                try await kokoro.prepare { [weak self] fraction, message in
                    Task { @MainActor in self?.report(chosen, fraction, message) }
                }
                activeEngineName = kokoro.name
            case .system:
                return
            }
            // The user may have switched engines while this was downloading.
            guard choice == chosen else { return }
            isEngineReady = true
            status = nil
            log.notice("\(self.activeEngineName, privacy: .public) is ready. Voice \(self.voice, privacy: .public).")
        } catch {
            // Not fatal. The system voice covers it, and the user is told which
            // engine is actually speaking.
            isEngineReady = false
            activeEngineName = system.name
            status = "\(chosen.label) is unavailable, using the system voice. \(error.localizedDescription)"
            log.error("\(chosen.rawValue, privacy: .public) failed, falling back: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// How long one chunk may take before the system voice takes over.
    static let synthesisTimeout: Int = 60

    /// How long a slide waits for the model to finish loading before falling
    /// back. The models here become ready in well under this.
    static let preparationWait: Int = 30

    /// The in-flight `prepareEngine()`, so a slide can wait on it.
    private var preparation: Task<Void, Never>?

    /// Per-model state for the model library.
    private(set) var modelStates: [String: ModelState] = [:]

    private func report(_ engine: EngineChoice, _ fraction: Double, _ message: String) {
        status = message
        let model = SpeechModel.model(for: engine)
        modelStates[model.id] = .downloading(fraction: fraction, message: message)
    }

    /// Reads what is actually on disk. Called when the library opens, so the
    /// rows reflect reality rather than what the app remembers.
    func refreshModelStates() {
        for model in SpeechModel.all {
            if model.isBuiltIn {
                modelStates[model.id] = .builtIn
                continue
            }
            if case .downloading = modelStates[model.id] { continue }
            if let bytes = installedBytes(of: model) {
                modelStates[model.id] = .installed(bytes: bytes)
            } else {
                modelStates[model.id] = .notInstalled
            }
        }
    }

    func state(of model: SpeechModel) -> ModelState {
        modelStates[model.id] ?? (model.isBuiltIn ? .builtIn : .notInstalled)
    }

    /// Total size of a model's directory, or nil when it is not installed.
    private func installedBytes(of model: SpeechModel) -> Int64? {
        guard let directory = model.directory(in: paths),
              let files = FileManager.default.enumerator(
                  at: directory,
                  includingPropertiesForKeys: [.fileSizeKey]
              ) else { return nil }
        var total: Int64 = 0
        for case let url as URL in files {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total > 0 ? total : nil
    }

    /// Downloads a model without switching to it, so the library can fetch one
    /// in the background while another keeps speaking.
    func download(_ model: SpeechModel) async {
        guard !model.isBuiltIn else { return }
        modelStates[model.id] = .downloading(fraction: 0, message: "Starting")
        do {
            switch model.engine {
            case .qwen3:
                try await qwen3.prepare { [weak self] fraction, message in
                    Task { @MainActor in
                        self?.modelStates[model.id] = .downloading(fraction: fraction, message: message)
                    }
                }
            case .supertonic:
                try await supertonic.prepare { [weak self] fraction, message in
                    Task { @MainActor in
                        self?.modelStates[model.id] = .downloading(fraction: fraction, message: message)
                    }
                }
            case .kokoro:
                try await kokoro.prepare { [weak self] fraction, message in
                    Task { @MainActor in
                        self?.modelStates[model.id] = .downloading(fraction: fraction, message: message)
                    }
                }
            case .system:
                return
            }
            if model.engine == choice {
                isEngineReady = true
                activeEngineName = model.name
                status = nil
            }
            refreshModelStates()
        } catch {
            modelStates[model.id] = .failed(error.localizedDescription)
            log.error("Downloading \(model.id, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Deletes a downloaded model to reclaim the disk. Refuses to delete the
    /// one currently speaking, so the app cannot be left mute.
    @discardableResult
    func delete(_ model: SpeechModel) -> Bool {
        guard !model.isBuiltIn, model.engine != choice,
              let directory = model.directory(in: paths) else { return false }
        try? FileManager.default.removeItem(at: directory)
        refreshModelStates()
        return true
    }

    /// Files under `models/` that no model in the library owns — left behind by
    /// an engine that has since been replaced. Without this they would sit on
    /// the disk with nothing in the UI able to remove them.
    func orphanedModelFiles() -> (urls: [URL], bytes: Int64) {
        let known = Set(SpeechModel.all.compactMap(\.directoryName))
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: paths.models,
            includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey]
        )) ?? []

        var urls: [URL] = []
        var total: Int64 = 0
        for entry in entries where !known.contains(entry.lastPathComponent) {
            urls.append(entry)
            if let files = FileManager.default.enumerator(at: entry, includingPropertiesForKeys: [.fileSizeKey]) {
                for case let url as URL in files {
                    total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                }
            }
            total += Int64((try? entry.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return (urls, total)
    }

    func removeOrphanedModelFiles() {
        for url in orphanedModelFiles().urls {
            try? FileManager.default.removeItem(at: url)
        }
        refreshModelStates()
    }

    /// Voices the chosen engine offers.
    func availableVoices() async -> [String] {
        switch choice {
        case .qwen3: return await qwen3.voices
        case .supertonic: return await supertonic.voices
        case .kokoro: return await kokoro.voices
        case .system: return []
        }
    }

    /// Switches engine: drops the cached audio, resets to that engine's default
    /// voice, and downloads it if needed.
    func use(_ newChoice: EngineChoice) async {
        guard newChoice != choice else { return }
        choice = newChoice
        voice = newChoice.defaultVoice
        isEngineReady = false
        activeEngineName = system.name
        clearCache()
        await prepareEngine()
    }

    // MARK: Speaking

    /// Speaks one reveal of a slide, then synthesises the one after it.
    ///
    /// The next step is only started once this one is fully synthesised.
    /// Running both at once makes them share the GPU, and the step actually
    /// being spoken then falls behind its own playback.
    ///
    /// `next` is the step that follows: the next reveal of this slide, or the
    /// first reveal of the next slide.
    func speak(slide: Slide, step: Int, next: (slide: Slide, step: Int)?, planID: UUID) {
        guard enabled else { return }
        let key = StepKey(slideID: slide.id, step: step)
        // Moving to the next slide changes both indexes, so the presenter can
        // ask for the same step twice in one update. Say it once.
        guard currentStep != key else { return }
        beginActivity()
        currentStep = key
        currentPlanID = planID

        // A step with nothing to say must still stop the previous step's audio,
        // or the voice keeps talking over the new reveal.
        guard slide.narration(atStep: step) != nil else {
            player.stop()
            isSpeaking = false
            if let next { prefetch(next.slide, step: next.step, planID: planID) }
            return
        }

        Task {
            await play(slide: slide, step: step, planID: planID)
            if let next, currentStep == key {
                prefetch(next.slide, step: next.step, planID: planID)
            }
        }
    }

    /// Drops cached audio for narration a revision removed.
    func pruneCache(for plan: Plan) {
        guard let cache = SpeechCache(planID: plan.id, paths: paths) else { return }
        let texts = plan.slides.flatMap { $0.narrations }.flatMap { Self.chunks(in: $0) }
        cache.prune(keeping: texts, engine: choice.rawValue, voice: voice)
    }

    func stop() {
        player.stop()
        isSpeaking = false
        currentStep = nil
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
    private func play(slide: Slide, step: Int, planID: UUID) async {
        let key = StepKey(slideID: slide.id, step: step)
        if let chunks = cache[key] {
            schedule(chunks, for: key)
            return
        }

        guard let text = slide.narration(atStep: step) else { return }
        let pieces = Self.chunks(in: text)
        guard !pieces.isEmpty else { return }

        var produced: [SpeechAudio] = []
        var started = false
        let letters = pieces.map { Double($0.count) }

        for (index, piece) in pieces.enumerated() {
            guard let audio = await synthesize(piece, planID: planID) else { continue }
            // The user may have advanced while this sentence was synthesising.
            guard currentStep == key, enabled else { return }

            produced.append(audio)
            let isLast = index == pieces.count - 1
            if !started {
                started = true
                player.stop()
                beginPieces(total: letters.reduce(0, +))
                isSpeaking = true
            }
            enqueue(audio, key: key, isLast: isLast, share: letters[index])
            if index == 0 { player.play() }
        }

        cache[key] = produced
    }

    /// Plays chunks that were synthesised earlier, in order.
    private func schedule(_ chunks: [SpeechAudio], for key: StepKey) {
        guard !chunks.isEmpty else { return }
        player.stop()
        // Every piece is known, so the length of the audio is the measure.
        let lengths = chunks.map { Double($0.samples.count) / $0.sampleRate }
        beginPieces(total: lengths.reduce(0, +))
        isSpeaking = true
        for (index, audio) in chunks.enumerated() {
            enqueue(audio, key: key, isLast: index == chunks.count - 1, share: lengths[index])
        }
        player.play()
    }

    /// Appends one chunk to the player's queue. `AVAudioPlayerNode` plays
    /// scheduled buffers back to back, so the sentences join seamlessly.
    private func enqueue(_ audio: SpeechAudio, key: StepKey, isLast: Bool, share: Double) {
        do {
            try startIfNeeded()
        } catch {
            status = "Could not start audio: \(error.localizedDescription)"
            return
        }
        // Converted to the graph's format, never the other way round.
        guard let buffer = audio.makeBuffer(in: renderFormat) else { return }
        scheduledPieces.append((Double(buffer.frameLength), share))
        player.scheduleBuffer(buffer, at: nil) { [weak self] in
            guard isLast else { return }
            Task { @MainActor in
                guard let self, self.currentStep == key else { return }
                self.isSpeaking = false
                self.onFinishedSpeaking?()
            }
        }
    }

    /// Starts the measure for a new step. Called just after `player.stop()`,
    /// which sets the player's clock back to zero.
    private func beginPieces(total: Double) {
        scheduledPieces = []
        stepShare = total
    }

    /// How far the voice is through one step, from 0 to 1. Nil when the voice
    /// says another step, or nothing.
    ///
    /// The player counts the frames it has played. Inside one piece, the
    /// played frames give the share of that piece. Each piece then counts by
    /// its share of the line, so the fraction does not reach 1 while the rest
    /// of the line is still in synthesis.
    func playbackFraction(slideID: UUID, step: Int) -> Double? {
        guard enabled, currentStep == StepKey(slideID: slideID, step: step),
              !scheduledPieces.isEmpty, stepShare > 0 else { return nil }
        guard let nodeTime = player.lastRenderTime,
              let playerTime = player.playerTime(forNodeTime: nodeTime) else { return 0 }
        let played = Double(max(playerTime.sampleTime, 0))

        var start = 0.0
        var said = 0.0
        for piece in scheduledPieces {
            if played < start + piece.frames {
                said += piece.share * (played - start) / max(piece.frames, 1)
                return min(said / stepShare, 1)
            }
            start += piece.frames
            said += piece.share
        }
        return min(said / stepShare, 1)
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

    /// The one format the whole graph runs at: the output device's own.
    ///
    /// Every buffer is converted to this before it is scheduled, so the graph
    /// is wired once and never rebuilt. It used to be rebuilt whenever the
    /// sample rate changed — which tore down a running engine mid-sentence and
    /// made speech drop out.
    private var renderFormat: AVAudioFormat {
        let device = engineNode.outputNode.outputFormat(forBus: 0)
        // The device can report 0 Hz before it is configured, and a format
        // built from that is silently useless.
        if device.sampleRate > 0,
           let format = AVAudioFormat(
               standardFormatWithSampleRate: device.sampleRate,
               channels: min(device.channelCount, 2)
           ) {
            return format
        }
        return AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    }

    /// Wires the graph the first time, then does nothing.
    private func startIfNeeded() throws {
        if engineNode.isRunning { return }
        if !isGraphConnected {
            let format = renderFormat
            // Everything plays through the rate unit, so speed applies to every
            // engine alike, the system voice included.
            engineNode.connect(player, to: rateUnit, format: format)
            engineNode.connect(rateUnit, to: engineNode.mainMixerNode, format: format)
            isGraphConnected = true
        }
        rateUnit.rate = speed
        try engineNode.start()
    }

    // MARK: Synthesis and look-ahead

    /// Synthesises one sentence, falling back to the system voice rather than
    /// going silent.
    private func synthesize(_ text: String, planID: UUID) async -> SpeechAudio? {
        // The model usually finishes loading a few seconds after launch. A
        // slide narrated in that window should wait for it rather than settle
        // for the system voice — waiting a moment is better than the wrong
        // voice.
        // A model that is not on disk yet is downloading. That can take
        // minutes, so the system voice speaks at once instead.
        if !isEngineReady, choice != .system, let preparation,
           installedBytes(of: SpeechModel.model(for: choice)) != nil {
            status = "Waiting for \(SpeechModel.model(for: choice).name)"
            _ = try? await withTimeout(seconds: Self.preparationWait) {
                await preparation.value
            }
            status = nil
        }

        let chosen = isEngineReady ? choice : EngineChoice.system

        // A plan presented a second time, or a slide a revision did not touch,
        // costs nothing at all.
        let cache = SpeechCache(planID: planID, paths: paths)
        if let cached = cache?.load(text: text, engine: chosen.rawValue, voice: voice) {
            log.info("Cached: \(Double(cached.samples.count) / cached.sampleRate, format: .fixed(precision: 1))s of audio, no synthesis")
            return cached
        }

        let qwen3 = self.qwen3
        let supertonic = self.supertonic
        let kokoro = self.kokoro
        let system = self.system
        let log = self.log

        // userInitiated matters: at the default priority MLX gets noticeably
        // less of the GPU while the app is drawing, and synthesis slows to
        // about real time instead of running comfortably ahead of it.
        return await Task(priority: .userInitiated) { () -> SpeechAudio? in
            let started = ContinuousClock.now
            var audio: SpeechAudio?
            // Which engine really made the audio, which is not always the one
            // the user picked.
            var producedBy = chosen.rawValue
            do {
                // Bounded: a model that stalls falls back to the system voice
                // rather than leaving the slide silent for ever.
                audio = try await withTimeout(seconds: Self.synthesisTimeout) {
                    switch chosen {
                    case .qwen3: return try await qwen3.synthesize(text)
                    case .supertonic: return try await supertonic.synthesize(text)
                    case .kokoro: return try await kokoro.synthesize(text)
                    case .system: return try await system.synthesize(text)
                    }
                }
                producedBy = chosen.rawValue
            } catch is SpeechTimeout {
                log.error("\(chosen.rawValue, privacy: .public) took longer than \(Self.synthesisTimeout)s; using the system voice")
            } catch {
                log.error("\(chosen.rawValue, privacy: .public) synthesis failed: \(error.localizedDescription, privacy: .public)")
            }
            if audio == nil {
                // Fall back rather than go silent, and record that it was the
                // fallback so the chosen engine's cache stays clean.
                audio = try? await system.synthesize(text)
                producedBy = EngineChoice.system.rawValue
            }
            if let audio {
                cache?.save(audio, text: text, engine: producedBy, voice: voice)
                let took = started.duration(to: .now)
                let millis = took.components.seconds * 1000
                    + Int64(took.components.attoseconds / 1_000_000_000_000_000)
                let seconds = Double(audio.samples.count) / audio.sampleRate
                log.info("\(chosen.rawValue, privacy: .public): \(seconds, format: .fixed(precision: 1))s of audio in \(millis)ms")
            }
            return audio
        }.value
    }

    /// Synthesises the next step in the background, so advancing to it starts
    /// speaking at once.
    private func prefetch(_ slide: Slide, step: Int, planID: UUID) {
        let key = StepKey(slideID: slide.id, step: step)
        guard cache[key] == nil, inFlight[key] == nil else { return }
        guard let text = slide.narration(atStep: step) else { return }
        inFlight[key] = Task { [weak self] in
            guard let self else { return [] }
            var chunks: [SpeechAudio] = []
            for piece in Self.chunks(in: text) {
                guard let audio = await self.synthesize(piece, planID: planID) else { continue }
                chunks.append(audio)
            }
            self.inFlight[key] = nil
            if !chunks.isEmpty { self.cache[key] = chunks }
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

    /// Changing the voice makes the cached audio wrong. Changing the speed does
    /// not, since speed is applied on playback.
    func applyVoiceSettings() async {
        await qwen3.setVoice(voice)
        await supertonic.setVoice(voice)
        await kokoro.setVoice(voice)
        clearCache()
    }
}
