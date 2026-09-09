import AVFoundation
import Foundation
import FlowCore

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

    private var cache: [UUID: SpeechAudio] = [:]
    private var inFlight: [UUID: Task<SpeechAudio?, Never>] = [:]
    private var currentSlideID: UUID?

    init(paths: FlowPaths = .default) {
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
        } catch {
            // Not fatal. The system voice covers it, and the user is told which
            // engine is actually speaking.
            isKokoroReady = false
            activeEngineName = system.name
            status = "Kokoro is unavailable, using the system voice. \(error.localizedDescription)"
        }
    }

    // MARK: Speaking

    /// Speaks one slide and starts synthesising the next.
    func speak(slide: Slide, next: Slide?) {
        guard enabled else { return }
        currentSlideID = slide.id
        Task { await play(slide: slide) }
        if let next { prefetch(next) }
    }

    func stop() {
        player.stop()
        isSpeaking = false
        currentSlideID = nil
    }

    func toggle() {
        enabled.toggle()
        if !enabled { stop() }
    }

    private func play(slide: Slide) async {
        guard let audio = await audio(for: slide) else { return }
        // The user may have advanced while this was synthesising.
        guard currentSlideID == slide.id, enabled, let buffer = audio.makeBuffer() else { return }

        do {
            try start(format: buffer.format)
        } catch {
            status = "Could not start audio: \(error.localizedDescription)"
            return
        }

        player.stop()
        isSpeaking = true
        let finishedSlide = slide.id
        player.scheduleBuffer(buffer, at: nil, options: .interrupts) { [weak self] in
            Task { @MainActor in
                guard let self, self.currentSlideID == finishedSlide else { return }
                self.isSpeaking = false
                self.onFinishedSpeaking?()
            }
        }
        player.play()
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

    private func audio(for slide: Slide) async -> SpeechAudio? {
        if let cached = cache[slide.id] { return cached }
        if let running = inFlight[slide.id] { return await running.value }
        let task = synthesisTask(for: slide)
        inFlight[slide.id] = task
        return await task.value
    }

    private func prefetch(_ slide: Slide) {
        guard cache[slide.id] == nil, inFlight[slide.id] == nil else { return }
        inFlight[slide.id] = synthesisTask(for: slide)
    }

    private func synthesisTask(for slide: Slide) -> Task<SpeechAudio?, Never> {
        let text = slide.narration
        let useKokoro = choice == .kokoro && isKokoroReady
        let kokoro = self.kokoro
        let system = self.system

        return Task { [weak self] in
            // Written out rather than with `??`, whose right-hand side is a
            // non-async autoclosure and cannot contain `await`.
            var audio: SpeechAudio?
            if useKokoro {
                audio = try? await kokoro.synthesize(text)
            }
            if audio == nil {
                // Fall back rather than go silent if synthesis fails.
                audio = try? await system.synthesize(text)
            }
            await MainActor.run {
                self?.inFlight[slide.id] = nil
                if let audio { self?.cache[slide.id] = audio }
            }
            return audio
        }
    }

    /// Dropped when a plan closes, so a long presentation does not hold every
    /// slide's audio for the rest of the session.
    func clearCache() {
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
