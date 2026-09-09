import AVFoundation
import CryptoKit
import Foundation
import FlowCore

/// Keeps synthesised narration on disk, in the plan's own folder.
///
/// Synthesis costs about a second of fixed overhead per call plus roughly a
/// fifth of a second per second of speech. Re-presenting a plan should not pay
/// that again, and after a revision only the slides whose words actually
/// changed should be re-synthesised. The key is the text itself, so that falls
/// out for free.
///
/// The key names the engine that actually produced the audio, not the engine
/// the user selected. Those differ whenever a slide is narrated before the
/// chosen model has finished loading and the system voice stands in. Keying on
/// the selection filed that stand-in under the real engine's name, and the
/// slide then played the fallback for ever.
struct SpeechCache: Sendable {

    /// `plan-folder/audio/<voice>-<speed>-<hash>.wav`
    private let directory: URL

    init?(planID: UUID, paths: FlowPaths = .default) {
        guard let folder = paths.folder(for: planID) else { return nil }
        directory = folder.url.appendingPathComponent("audio", isDirectory: true)
    }

    /// Stored as 16-bit PCM: half the size of the float samples, and the
    /// difference is inaudible for speech.
    func load(text: String, engine: String, voice: String, speed: Float) -> SpeechAudio? {
        let url = fileURL(text: text, engine: engine, voice: voice, speed: speed)
        guard FileManager.default.fileExists(atPath: url.path),
              let file = try? AVAudioFile(forReading: url) else { return nil }

        let frames = AVAudioFrameCount(file.length)
        guard frames > 0,
              let format = AVAudioFormat(
                  standardFormatWithSampleRate: file.fileFormat.sampleRate,
                  channels: 1
              ),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              (try? file.read(into: buffer)) != nil,
              let channel = buffer.floatChannelData?[0] else { return nil }

        let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        guard !samples.isEmpty else { return nil }
        return SpeechAudio(samples: samples, sampleRate: file.fileFormat.sampleRate)
    }

    func save(_ audio: SpeechAudio, text: String, engine: String, voice: String, speed: Float) {
        guard let buffer = audio.makeBuffer() else { return }
        let url = fileURL(text: text, engine: engine, voice: voice, speed: speed)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        guard let output = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: audio.sampleRate,
            channels: 1,
            interleaved: true
        ) else { return }

        // AVAudioFile converts from the float buffer on write.
        guard let file = try? AVAudioFile(
            forWriting: url,
            settings: output.settings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        ) else { return }
        try? file.write(from: buffer)
    }

    /// Drops audio for narration the plan no longer contains, so a revised plan
    /// does not keep the old version's speech for ever.
    func prune(keeping texts: [String], engine: String, voice: String, speed: Float) {
        let keep = Set(texts.map {
            fileURL(text: $0, engine: engine, voice: voice, speed: speed).lastPathComponent
        })
        let existing = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )) ?? []
        for file in existing where !keep.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func fileURL(text: String, engine: String, voice: String, speed: Float) -> URL {
        let digest = SHA256.hash(data: Data(text.utf8))
        let hash = digest.compactMap { String(format: "%02x", $0) }.joined().prefix(16)
        let rate = String(format: "%.2f", speed)
        let name = voice.isEmpty ? engine : "\(engine)-\(voice)"
        return directory.appendingPathComponent("\(name)-\(rate)-\(hash).wav")
    }
}
