import AVFoundation
import Foundation

/// Audio as a value type. `AVAudioPCMBuffer` is a reference type and not
/// `Sendable`, so engines hand back samples and the narrator builds the buffer
/// on the main actor when it is time to play.
struct SpeechAudio: Sendable {
    let samples: [Float]
    let sampleRate: Double

    var isEmpty: Bool { samples.isEmpty }

    /// Builds a playable buffer. Returns `nil` only if the format is rejected.
    func makeBuffer() -> AVAudioPCMBuffer? {
        guard !samples.isEmpty,
              let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return buffer
    }

    /// Converts to the format the audio engine runs at.
    ///
    /// The engines disagree with each other and with the hardware: Supertonic
    /// is 44.1 kHz mono, Kokoro 24 kHz, the system voice 22.05 kHz, and this
    /// Mac's output device is 48 kHz stereo. Feeding those straight into the
    /// graph made the rate unit run at a format the rest of the graph did not
    /// want, and forced the engine to be torn down and rebuilt whenever the
    /// rate changed — in the middle of a sentence. Converting here means the
    /// graph is built once, at one format, and never reconfigured.
    func makeBuffer(in target: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let source = makeBuffer() else { return nil }
        if source.format == target { return source }
        guard let converter = AVAudioConverter(from: source.format, to: target) else { return nil }

        let ratio = target.sampleRate / source.format.sampleRate
        let capacity = AVAudioFrameCount(Double(source.frameLength) * ratio) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }

        var supplied = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if supplied {
                status.pointee = .noDataNow
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return source
        }
        guard error == nil, output.frameLength > 0 else { return nil }
        return output
    }
}

/// Anything that can turn slide narration into audio.
protocol SpeechEngine: Sendable {
    var name: String { get }
    func synthesize(_ text: String) async throws -> SpeechAudio
}

enum SpeechError: LocalizedError {
    case modelNotReady
    case synthesisFailed(String)

    var errorDescription: String? {
        switch self {
        case .modelNotReady: return "The voice model is not downloaded yet."
        case .synthesisFailed(let detail): return detail
        }
    }
}

/// Apple's built-in synthesiser. It needs no download and always works, so it
/// covers Kokoro's first run, an Intel Mac, and any synthesis failure. The app
/// is never silent.
final class SystemSpeechEngine: SpeechEngine, @unchecked Sendable {

    let name = "System voice"
    private let synthesizer = AVSpeechSynthesizer()

    func synthesize(_ text: String) async throws -> SpeechAudio {
        try await withCheckedThrowingContinuation { continuation in
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = Self.bestVoice()
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate

            var samples: [Float] = []
            var sampleRate: Double = 22_050
            var resumed = false

            synthesizer.write(utterance) { buffer in
                guard !resumed, let pcm = buffer as? AVAudioPCMBuffer else { return }

                // An empty buffer marks the end of the utterance.
                if pcm.frameLength == 0 {
                    resumed = true
                    if samples.isEmpty {
                        continuation.resume(throwing: SpeechError.synthesisFailed("The system voice produced no audio."))
                    } else {
                        continuation.resume(returning: SpeechAudio(samples: samples, sampleRate: sampleRate))
                    }
                    return
                }

                sampleRate = pcm.format.sampleRate
                samples.append(contentsOf: Self.floatSamples(from: pcm))
            }
        }
    }

    /// The system voice hands back int16 on some voices and float32 on others.
    private static func floatSamples(from buffer: AVAudioPCMBuffer) -> [Float] {
        let count = Int(buffer.frameLength)
        if let float = buffer.floatChannelData {
            return Array(UnsafeBufferPointer(start: float[0], count: count))
        }
        if let int16 = buffer.int16ChannelData {
            return UnsafeBufferPointer(start: int16[0], count: count).map { Float($0) / 32_768.0 }
        }
        if let int32 = buffer.int32ChannelData {
            return UnsafeBufferPointer(start: int32[0], count: count).map { Float($0) / 2_147_483_648.0 }
        }
        return []
    }

    /// Prefer a premium or enhanced voice when the user has one installed.
    private static func bestVoice() -> AVSpeechSynthesisVoice? {
        let english = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
        return english.first { $0.quality == .premium }
            ?? english.first { $0.quality == .enhanced }
            ?? AVSpeechSynthesisVoice(language: "en-US")
    }
}

/// Thrown when a synthesis call outlives its budget.
struct SpeechTimeout: Error {}

/// Runs `work`, giving up after `seconds`. A model that stalls must not leave
/// the presenter silent — the caller falls back to the system voice.
func withTimeout<T: Sendable>(
    seconds: Int,
    _ work: @escaping @Sendable () async throws -> T
) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await work() }
        group.addTask {
            try await Task.sleep(for: .seconds(seconds))
            throw SpeechTimeout()
        }
        guard let first = try await group.next() else { throw SpeechTimeout() }
        group.cancelAll()
        return first
    }
}
