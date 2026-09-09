import Foundation
import FlowCore

/// One entry in the model library.
///
/// Ratings are from measurements on this machine, not vendor claims — the
/// published figures for these models did not reproduce here, so quoting them
/// in the UI would be misleading.
struct SpeechModel: Identifiable, Hashable, Sendable {

    let id: String
    let name: String
    let engine: Narrator.EngineChoice
    /// "English" or "31 languages".
    let languages: String
    /// Out of five.
    let quality: Int
    let speed: Int
    /// Approximate download, shown before it is installed.
    let approximateBytes: Int64
    /// Short note shown next to the name.
    let badge: String?
    /// One line under the row when the model is selected.
    let detail: String
    /// Directory under `models/`, or `nil` for a model with nothing to download.
    let directoryName: String?

    static let qwen3 = SpeechModel(
        id: "qwen3-tts",
        name: "Qwen3-TTS 0.6B",
        engine: .qwen3,
        languages: "10 languages · named speakers",
        quality: 5,
        speed: 2,
        approximateBytes: 1_400 * 1_000_000,
        badge: "MOST EXPRESSIVE",
        detail: "0.6B CustomVoice, 24 kHz. Autoregressive, so the slowest here — but the most expressive.",
        directoryName: "qwen3"
    )

    static let supertonic = SpeechModel(
        id: "supertonic-3",
        name: "Supertonic 3",
        engine: .supertonic,
        languages: "31 languages",
        quality: 4,
        speed: 5,
        approximateBytes: 760 * 1_000_000,
        badge: "FASTEST",
        detail: "99M parameters, 44.1 kHz. Reaches the first word in about 0.9 s.",
        directoryName: "supertonic"
    )

    static let kokoro = SpeechModel(
        id: "kokoro-82m",
        name: "Kokoro 82M",
        engine: .kokoro,
        languages: "10 languages · 54 voices",
        quality: 5,
        speed: 4,
        approximateBytes: 330 * 1_000_000,
        badge: "WARMEST VOICE",
        detail: "The most natural of the three, and the widest choice of voices.",
        directoryName: "kokoro"
    )

    static let system = SpeechModel(
        id: "system",
        name: "macOS System Voice",
        engine: .system,
        languages: "Your installed voices",
        quality: 2,
        speed: 5,
        approximateBytes: 0,
        badge: nil,
        detail: "Built into macOS. Nothing to download, and it always works.",
        directoryName: nil
    )

    /// Recommended first, then the rest, matching how the library reads.
    ///
    /// `.qwen3` is deliberately not listed. The engine works and stays in the
    /// repo, but it is autoregressive and far slower than the other two, and
    /// its speed was never measured end to end. Add it back to this array to
    /// bring it into the library.
    static let all: [SpeechModel] = [.supertonic, .kokoro, .system]
    static let recommended = SpeechModel.supertonic

    static func model(for engine: Narrator.EngineChoice) -> SpeechModel {
        all.first { $0.engine == engine } ?? .supertonic
    }

    /// Nothing to download, so it is always ready.
    var isBuiltIn: Bool { directoryName == nil }

    func directory(in paths: FlowPaths) -> URL? {
        directoryName.map { paths.models.appendingPathComponent($0, isDirectory: true) }
    }
}

/// What the library shows for one row.
enum ModelState: Equatable {
    case builtIn
    case notInstalled
    case downloading(fraction: Double, message: String)
    case installed(bytes: Int64)
    case failed(String)
}
