import AVFoundation
import Foundation
import Kokoro

/// Kokoro-82M running locally on Apple Silicon.
///
/// The MLX backend is used, not CoreML. `VoiceDownloader` only publishes MLX
/// weights and voices; the CoreML path needs a segmented model directory that
/// the user would have to convert and supply themselves.
///
/// This is an actor because `KPipeline` is not `Sendable`, and because the
/// downloader blocks its calling thread.
actor KokoroSpeechEngine: SpeechEngine {

    nonisolated let name = "Kokoro 82M"

    /// 54 voices, named `{language}{gender}_{name}`.
    nonisolated static var availableVoices: [String] { VoiceDownloader.availableVoices }
    nonisolated static let defaultVoice = "af_heart"

    private let cacheDirectory: URL
    private var pipeline: KPipeline?
    private var voice: String
    private var speed: Float

    init(cacheDirectory: URL, voice: String = KokoroSpeechEngine.defaultVoice, speed: Float = 1.0) {
        self.cacheDirectory = cacheDirectory
        self.voice = voice
        self.speed = speed
    }

    func setVoice(_ voice: String) { self.voice = voice }
    func setSpeed(_ speed: Float) { self.speed = speed }

    var isReady: Bool { pipeline != nil }

    // MARK: Setup

    /// Downloads the model on first use, then builds the pipeline. Roughly
    /// 330 MB: the weights, the config, and one voice.
    func prepare(progress: @Sendable @escaping (String) -> Void = { _ in }) async throws {
        guard pipeline == nil else { return }

        let cacheDirectory = self.cacheDirectory
        let voice = self.voice

        // The downloader blocks its thread with a semaphore, so it must not run
        // on the cooperative pool's shared work.
        let (configURL, weightsDirectory, voicesDirectory) = try await Task.detached(priority: .userInitiated) {
            let downloader = VoiceDownloader(cacheDirectory: cacheDirectory)
            progress("Downloading the voice model")
            let configURL = try await downloader.downloadConfig()
            progress("Downloading the model weights (about 310 MB)")
            let weightsURL = try await downloader.downloadMLXWeights()
            progress("Downloading the \(voice) voice")
            let voicesDirectory = try await downloader.voicesDirectory(for: [voice])
            return (configURL, weightsURL.deletingLastPathComponent(), voicesDirectory)
        }.value

        progress("Warming up")
        let manifest = ConvertedWeightsManifest(directory: weightsDirectory.deletingLastPathComponent())
        let model = try KModel(configURL: configURL, weightsURL: manifest.modelURL)
        let voices = VoiceLoader(baseDirectory: voicesDirectory, enableDownload: true)
        pipeline = KPipeline(model: model, voices: voices, langCode: "en-us")
    }

    // MARK: Synthesis

    func synthesize(_ text: String) async throws -> SpeechAudio {
        guard let pipeline else { throw SpeechError.modelNotReady }
        let cleaned = Self.prepareForSpeech(text)
        guard !cleaned.isEmpty else { throw SpeechError.synthesisFailed("Nothing to say.") }

        let result: KPipeline.Result
        do {
            result = try pipeline.synthesize(text: cleaned, voice: voice, speed: speed)
        } catch {
            throw SpeechError.synthesisFailed(error.localizedDescription)
        }
        guard !result.audio.isEmpty else {
            throw SpeechError.synthesisFailed("Kokoro returned no audio.")
        }
        return SpeechAudio(samples: result.audio, sampleRate: Double(result.sampleRate))
    }

    /// Slide notes are Markdown written for the eye. Strip the punctuation a
    /// voice would read out as noise.
    nonisolated static func prepareForSpeech(_ text: String) -> String {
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
