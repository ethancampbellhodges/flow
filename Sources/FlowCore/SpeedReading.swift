import Foundation

/// Splits a spoken line into frames of two words, and finds the frame the
/// voice says now.
///
/// The speed reader shows one frame at a fixed spot, so the eyes stay still
/// while the words change in step with the voice.
public enum SpeedReading {

    public static let wordsPerFrame = 2

    public static func frames(in line: String) -> [String] {
        let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        return stride(from: 0, to: words.count, by: wordsPerFrame).map {
            words[$0..<min($0 + wordsPerFrame, words.count)].joined(separator: " ")
        }
    }

    /// The frame at a share of the line, from 0 to 1.
    ///
    /// Long words take longer to say, so a frame gets time by its letters.
    /// This is an estimate: a pause in the voice puts the words ahead of it.
    public static func frame(at fraction: Double, in frames: [String]) -> Int {
        guard !frames.isEmpty else { return 0 }
        let weights = frames.map { Double($0.count) }
        var reached = min(max(fraction, 0), 1) * weights.reduce(0, +)
        for (index, weight) in weights.enumerated() {
            if reached < weight { return index }
            reached -= weight
        }
        return frames.count - 1
    }
}
