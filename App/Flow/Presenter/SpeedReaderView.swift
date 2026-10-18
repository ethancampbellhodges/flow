import SwiftUI
import FlowCore

/// A band under the slide that shows two words at one spot, in step with the
/// voice. The eyes stay still, and the words change in place.
struct SpeedReaderView: View {

    let slide: Slide
    let step: Int

    @Environment(Narrator.self) private var narrator
    @AppStorage("presenter.baseFontSize") private var baseFontSize: Double = 34

    /// How often the band asks the narrator how far the voice is. Two words
    /// last about half a second, so this is fast enough to land on each frame.
    private static let tick = 0.05

    var body: some View {
        let frames = SpeedReading.frames(in: slide.narration(atStep: step) ?? "")
        TimelineView(.periodic(from: .now, by: Self.tick)) { _ in
            let fraction = narrator.playbackFraction(slideID: slide.id, step: step)
            Text(text(frames: frames, fraction: fraction))
                .font(.system(size: baseFontSize * 0.9, weight: .semibold, design: .rounded))
                // Before the voice starts, the first frame waits in grey.
                .foregroundStyle(fraction == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, minHeight: baseFontSize * 1.6)
        }
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
        // The voice already says these words, so VoiceOver skips the band.
        .accessibilityHidden(true)
    }

    private func text(frames: [String], fraction: Double?) -> String {
        guard !frames.isEmpty else { return " " }
        guard let fraction else { return frames[0] }
        return frames[SpeedReading.frame(at: fraction, in: frames)]
    }
}
