import Foundation
import Testing
@testable import FlowCore

@Suite struct SpeedReadingTests {

    @Test func splitsALineIntoFramesOfTwoWords() {
        #expect(SpeedReading.frames(in: "The store writes the file.") == ["The store", "writes the", "file."])
    }

    @Test func ignoresExtraSpace() {
        #expect(SpeedReading.frames(in: "  one   two\nthree ") == ["one two", "three"])
    }

    @Test func readsNoFramesFromAnEmptyLine() {
        #expect(SpeedReading.frames(in: "").isEmpty)
        #expect(SpeedReading.frame(at: 0.5, in: []) == 0)
    }

    @Test func startsOnTheFirstFrameAndEndsOnTheLast() {
        let frames = SpeedReading.frames(in: "one two three four five six")
        #expect(SpeedReading.frame(at: 0, in: frames) == 0)
        #expect(SpeedReading.frame(at: 1, in: frames) == 2)
    }

    /// A long frame holds the screen longer than a short one.
    @Test func givesAFrameTimeByItsLetters() {
        let frames = ["a b", "extraordinary circumstances"]
        // The first frame holds 3 of 30 letters, so it ends at a tenth.
        #expect(SpeedReading.frame(at: 0.05, in: frames) == 0)
        #expect(SpeedReading.frame(at: 0.2, in: frames) == 1)
    }

    @Test func clampsAFractionOutsideTheLine() {
        let frames = ["one two", "three four"]
        #expect(SpeedReading.frame(at: -1, in: frames) == 0)
        #expect(SpeedReading.frame(at: 2, in: frames) == 1)
    }
}
