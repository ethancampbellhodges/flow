import Foundation
import Testing
@testable import FlowCore

@Suite struct ReadingTimeTests {

    /// A prose slide that speaks exactly `words` words in one reveal.
    private func slide(words: Int) -> Slide {
        Slide(title: "T", kind: .prose, notes: Array(repeating: "word", count: words).joined(separator: " "))
    }

    @Test func countsTheWordsAndTheSlideGap() {
        // 165 words take one minute, then the slide gap follows.
        let seconds = ReadingTime.seconds(for: [slide(words: 165)], speed: 1)
        #expect(abs(seconds - (60 + ReadingTime.slidePause)) < 0.001)
    }

    @Test func addsABulletGapBetweenReveals() {
        let bullets = Slide(
            title: "T", kind: .bullets,
            bullets: ["a", "b", "c"],
            stepNotes: ["", "", ""]
        )
        let expected = 2 * ReadingTime.bulletPause + ReadingTime.slidePause
        #expect(abs(ReadingTime.seconds(for: bullets, speed: 1) - expected) < 0.001)
    }

    @Test func doubleSpeedHalvesTheTime() {
        let slides = [slide(words: 100), slide(words: 200)]
        let normal = ReadingTime.seconds(for: slides, speed: 1)
        let fast = ReadingTime.seconds(for: slides, speed: 2)
        #expect(abs(fast - normal / 2) < 0.001)
    }

    @Test func anEmptyPlanTakesNoTime() {
        #expect(ReadingTime.seconds(for: [], speed: 1) == 0)
        #expect(ReadingTime.label(seconds: 0) == "0 sec")
    }

    @Test func countsOnlyWhatIsLeft() {
        let slides = [slide(words: 165), slide(words: 165)]
        let all = ReadingTime.seconds(for: slides, speed: 1)
        let left = ReadingTime.secondsLeft(in: slides, slide: 1, step: 0, speed: 1)
        #expect(abs(left - all / 2) < 0.001)
        #expect(ReadingTime.secondsLeft(in: slides, slide: 5, step: 0, speed: 1) == 0)
    }

    @Test func picksTheUnit() {
        #expect(ReadingTime.label(seconds: 42) == "about 40 sec")
        #expect(ReadingTime.label(seconds: 1) == "about 5 sec")
        #expect(ReadingTime.label(seconds: 59) == "about 1 min")
        #expect(ReadingTime.label(seconds: 370) == "about 6 min")
    }

    @Test func leavesTheQuizOutWhenItIsOff() {
        let quiz = Slide(
            title: "Q", kind: .quiz,
            bullets: ["a", "b"],
            stepNotes: ["Ask the question.", "Explain the answer."],
            answer: 0
        )
        let plan = Plan(title: "P", slides: [slide(words: 165), quiz])
        #expect(ReadingTime.seconds(for: plan.slides(includingQuiz: false), speed: 1)
                < ReadingTime.seconds(for: plan.slides, speed: 1))
    }
}
