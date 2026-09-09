import Foundation
import KokoroTTS
import Qwen3TTS
import SupertonicTTS

/// Qwen3-TTS: a 1.7B autoregressive model on MLX, 24 kHz.
///
/// The largest of the three by a wide margin. It is here for voice quality and
/// its `instruct` control over delivery, not for speed — see the model library
/// for the measured difference.
/// Qwen3-TTS: a 0.6B autoregressive model on MLX, 24 kHz, with named speakers.
///
/// The CustomVoice build, not Base. Base ships no speakers and is meant for
/// cloning from reference audio; asked to speak without one it generates until
/// it hits the token cap, which took over twenty minutes for a single word.
///
/// A serial dispatch queue rather than an actor. MLX blocks the calling thread
/// inside `eval`, and a blocking call on Swift's cooperative pool starves every
/// other task on it — which is how a warm-up here once wedged the whole app.
/// A queue of its own gives the model a real thread to block.
final class Qwen3SpeechEngine: SpeechEngine, @unchecked Sendable {

    nonisolated let name = "Qwen3-TTS"
    /// CustomVoice: named speakers, and a quarter the size of the 1.7B Base.
    nonisolated static let modelId = "aufklarer/Qwen3-TTS-12Hz-0.6B-CustomVoice-MLX-bf16"
    /// Resolved from the model once it loads, since it ships the speaker list.
    nonisolated static let defaultVoice = ""

    private let queue = DispatchQueue(label: "com.flow.speech.qwen3", qos: .userInitiated)
    private let cacheDirectory: URL

    // Only touched on `queue`.
    private var model: Qwen3TTSModel?
    private var voice: String
    private var speed: Float

    init(cacheDirectory: URL, voice: String = Qwen3SpeechEngine.defaultVoice, speed: Float = 1.0) {
        self.cacheDirectory = cacheDirectory
        self.voice = voice
        self.speed = speed
    }

    func setVoice(_ newVoice: String) async {
        await onQueue { self.voice = newVoice }
    }

    func setSpeed(_ newSpeed: Float) async {
        await onQueue { self.speed = newSpeed }
    }

    var isReady: Bool {
        get async { await onQueue { self.model != nil } }
    }

    var voices: [String] {
        get async { await onQueue { self.model?.availableSpeakers ?? [] } }
    }

    func prepare(progress: @Sendable @escaping (Double, String) -> Void = { _, _ in }) async throws {
        if await isReady { return }
        let directory = cacheDirectory.appendingPathComponent("qwen3", isDirectory: true)
        let loaded = try await Qwen3TTSModel.fromPretrained(
            modelId: Self.modelId,
            cacheDir: directory,
            tokenizerCacheDir: directory.appendingPathComponent("tokenizer", isDirectory: true)
        ) { fraction, message in progress(fraction, message) }

        // A short phrase on purpose. This model is autoregressive, so warm-up
        // cost scales with what it says; a full sentence here blocked the app
        // for over twenty minutes.
        progress(0.95, "Warming up")
        await onQueue {
            self.model = loaded
            // Base ships no speakers; CustomVoice does. Take the first unless
            // the user already chose one, so nothing asks it to speak
            // speaker-less.
            if self.voice.isEmpty || !loaded.availableSpeakers.contains(self.voice) {
                self.voice = loaded.availableSpeakers.first ?? ""
            }
            _ = loaded.synthesize(
                text: "Ready.",
                language: "english",
                speaker: self.voice.isEmpty ? nil : self.voice,
                instruct: Qwen3TTSModel.defaultInstruct
            )
        }
    }

    func synthesize(_ text: String) async throws -> SpeechAudio {
        let cleaned = SpeechText.prepare(text)
        guard !cleaned.isEmpty else { throw SpeechError.synthesisFailed("Nothing to say.") }

        let samples: [Float] = try await onQueueThrowing {
            guard let model = self.model else { throw SpeechError.modelNotReady }
            // Unlike the other two this returns rather than throws, so an empty
            // result is the only signal that it failed.
            return model.synthesize(
                text: cleaned,
                language: "english",
                speaker: self.voice.isEmpty ? nil : self.voice,
                instruct: Qwen3TTSModel.defaultInstruct
            )
        }
        guard !samples.isEmpty else { throw SpeechError.synthesisFailed("Qwen3-TTS returned no audio.") }
        return SpeechAudio(samples: samples, sampleRate: 24_000)
    }

    // MARK: Queue hops

    private func onQueue<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }

    private func onQueueThrowing<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do { continuation.resume(returning: try work()) }
                catch { continuation.resume(throwing: error) }
            }
        }
    }
}

actor SupertonicSpeechEngine: SpeechEngine {

    nonisolated let name = "Supertonic"
    nonisolated static let defaultVoice = "F1"

    private let cacheDirectory: URL
    private var model: SupertonicTTSModel?
    private var voice: String
    private var speed: Float

    init(cacheDirectory: URL, voice: String = SupertonicSpeechEngine.defaultVoice, speed: Float = 1.0) {
        self.cacheDirectory = cacheDirectory
        self.voice = voice
        self.speed = speed
    }

    func setVoice(_ voice: String) { self.voice = voice }
    func setSpeed(_ speed: Float) { self.speed = speed }

    var isReady: Bool { model != nil }
    var voices: [String] { model?.availableVoices ?? ["F1", "F2", "F3", "F4", "F5", "M1", "M2", "M3", "M4", "M5"] }

    func prepare(progress: @Sendable @escaping (Double, String) -> Void = { _, _ in }) async throws {
        guard model == nil else { return }
        let model = try await SupertonicTTSModel.fromPretrained(
            cacheDir: cacheDirectory.appendingPathComponent("supertonic", isDirectory: true),
            computeUnits: .all
        ) { fraction, message in progress(fraction, message) }

        // Compile the Neural Engine graphs before anyone asks for speech, so
        // the first slide is not the one that pays for it.
        progress(0.95, "Warming up")
        _ = try? model.synthesize(
            text: "This is a warm up sentence, long enough to be a realistic first slide.",
            voice: voice,
            language: "en",
            options: options
        )
        self.model = model
    }

    func synthesize(_ text: String) async throws -> SpeechAudio {
        guard let model else { throw SpeechError.modelNotReady }
        let cleaned = SpeechText.prepare(text)
        guard !cleaned.isEmpty else { throw SpeechError.synthesisFailed("Nothing to say.") }

        let samples: [Float]
        do {
            samples = try model.synthesize(text: cleaned, voice: voice, language: "en", options: options)
        } catch {
            throw SpeechError.synthesisFailed(error.localizedDescription)
        }
        guard !samples.isEmpty else { throw SpeechError.synthesisFailed("Supertonic returned no audio.") }
        return SpeechAudio(samples: samples, sampleRate: 44_100)
    }

    private var options: SupertonicOptions {
        SupertonicOptions(speed: speed)
    }
}

/// Kokoro-82M on the Neural Engine. Kept as the alternative: the warmest voice
/// of the two, with 54 voices to choose from.
actor KokoroSpeechEngine: SpeechEngine {

    nonisolated let name = "Kokoro 82M"
    nonisolated static let defaultVoice = "af_heart"

    private let cacheDirectory: URL
    private var model: KokoroTTSModel?
    private var voice: String
    private var speed: Float

    init(cacheDirectory: URL, voice: String = KokoroSpeechEngine.defaultVoice, speed: Float = 1.0) {
        self.cacheDirectory = cacheDirectory
        self.voice = voice
        self.speed = speed
    }

    func setVoice(_ voice: String) { self.voice = voice }
    func setSpeed(_ speed: Float) { self.speed = speed }

    var isReady: Bool { model != nil }
    var voices: [String] { model?.availableVoices ?? [KokoroSpeechEngine.defaultVoice] }

    func prepare(progress: @Sendable @escaping (Double, String) -> Void = { _, _ in }) async throws {
        guard model == nil else { return }
        let model = try await KokoroTTSModel.fromPretrained(
            cacheDir: cacheDirectory.appendingPathComponent("kokoro", isDirectory: true)
        ) { fraction, message in progress(fraction, message) }
        progress(0.95, "Warming up")
        try? model.warmUp()
        self.model = model
    }

    func synthesize(_ text: String) async throws -> SpeechAudio {
        guard let model else { throw SpeechError.modelNotReady }
        let cleaned = SpeechText.prepare(text)
        guard !cleaned.isEmpty else { throw SpeechError.synthesisFailed("Nothing to say.") }

        let samples: [Float]
        do {
            samples = try model.synthesize(text: cleaned, voice: voice, speed: speed)
        } catch {
            throw SpeechError.synthesisFailed(error.localizedDescription)
        }
        guard !samples.isEmpty else { throw SpeechError.synthesisFailed("Kokoro returned no audio.") }
        return SpeechAudio(samples: samples, sampleRate: Double(KokoroTTSModel.outputSampleRate))
    }
}

/// Slide notes are Markdown written for the eye. Strip the punctuation a voice
/// would otherwise read out as noise.
enum SpeechText {
    static func prepare(_ text: String) -> String {
        var out = text
        // Fenced code and inline code read badly aloud.
        out = out.replacingOccurrences(of: "```[\\s\\S]*?```", with: " ", options: .regularExpression)
        out = out.replacingOccurrences(of: "`([^`]*)`", with: "$1", options: .regularExpression)
        // Links: keep the label, drop the target.
        out = out.replacingOccurrences(of: "\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
        // Emphasis and heading markers.
        out = out.replacingOccurrences(of: "[*_#>]", with: "", options: .regularExpression)
        out = out.replacingOccurrences(of: "^\\s*[-•]\\s*", with: "", options: [.regularExpression, .anchored])
        out = out.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
