import Foundation

/// How long a plan takes to hear. The library and the presenter both ask this.
///
/// The figure is an estimate. Each speech engine speaks at its own pace, so
/// show it as "about", never as exact.
public enum ReadingTime {

    /// Words the narrator speaks in one minute at 1x speed.
    public static let wordsPerMinute = 165.0

    /// The gap between two bullets of one slide. Short, so a list keeps moving.
    /// The presenter holds this long under auto-advance.
    public static let bulletPause = 0.8

    /// The gap at the end of a slide, where the listener needs longer.
    public static let slidePause = 1.5

    /// Seconds to hear every slide in the list.
    public static func seconds(for slides: [Slide], speed: Double) -> Double {
        slides.reduce(0) { $0 + seconds(for: $1, speed: speed) }
    }

    /// Seconds to hear one slide, from its first reveal to the next slide.
    public static func seconds(for slide: Slide, speed: Double) -> Double {
        seconds(for: slide, fromStep: 0, speed: speed)
    }

    /// Seconds still to come, from one reveal of one slide to the end.
    public static func secondsLeft(in slides: [Slide], slide index: Int, step: Int, speed: Double) -> Double {
        guard slides.indices.contains(index) else { return 0 }
        let current = seconds(for: slides[index], fromStep: step, speed: speed)
        return current + seconds(for: Array(slides[(index + 1)...]), speed: speed)
    }

    /// Each reveal costs its spoken words, then the gap that follows it.
    private static func seconds(for slide: Slide, fromStep first: Int, speed: Double) -> Double {
        let last = slide.revealCount - 1
        guard first <= last else { return 0 }
        let total = (max(first, 0)...last).reduce(0.0) { sum, step in
            let words = slide.narration(atStep: step)?
                .split(whereSeparator: \.isWhitespace).count ?? 0
            let spoken = Double(words) / wordsPerMinute * 60
            return sum + spoken + (step == last ? slidePause : bulletPause)
        }
        return total / max(speed, 0.25)
    }

    /// The label for a whole plan, with or without its quiz slides.
    public static func label(for plan: Plan, includingQuiz: Bool, speed: Double) -> String {
        label(seconds: seconds(for: plan.slides(includingQuiz: includingQuiz), speed: speed))
    }

    /// A short label: "about 40 sec" under a minute, "about 6 min" above.
    public static func label(seconds: Double) -> String {
        guard seconds > 0 else { return "0 sec" }
        // Steps of five seconds. An exact figure claims a precision the
        // estimate does not have.
        let rounded = max(5, Int((seconds / 5).rounded()) * 5)
        if rounded < 60 { return "about \(rounded) sec" }
        return "about \(max(1, Int((seconds / 60).rounded()))) min"
    }
}
