import Foundation
import KokoroTTS
import SupertonicTTS

/// Supertonic-3: 99M parameters, non-autoregressive flow matching, running on
/// the Neural Engine at 44.1 kHz.
///
/// This is the default because it is dramatically faster than an
/// autoregressive model — fast enough that synthesis stops being something the
/// presenter has to work around.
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
