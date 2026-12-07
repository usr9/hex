import XCTest
@testable import HEX

/// Settings › Labs › Hold ⌥↓ to dictate. The timings are those a keyboard extension saw for
/// keys held on an iPad simulator's hardware keyboard (iPadOS 27.2).
final class HardwareHoldGestureTests: XCTestCase {
    private typealias Caret = HardwareHoldGesture.Caret

    private let end = Caret(before: "Hello there", after: nil, hasText: true, document: nil)
    private let middle = Caret(before: "Hello", after: " there", hasText: true, document: nil)
    private let empty = Caret(before: nil, after: nil, hasText: false, document: nil)

    /// A press at `start` and its repeats, at iPadOS's default 0.4 s and then 0.1 s.
    private func press(at start: TimeInterval, repeats: Int) -> [TimeInterval] {
        guard repeats > 0 else { return [start] }
        return [start] + (0..<repeats).map { start + 0.41 + Double($0) * 0.1 }
    }

    private func outputs(
        _ gesture: inout HardwareHoldGesture, _ caret: Caret, at times: [TimeInterval]
    ) -> [HardwareHoldGesture.Output] {
        times.map { gesture.report(caret, at: $0) }
    }

    func testAHoldAtTheEndOfTheTextFiresOnceAndReleasesWhenTheRepeatsStop() {
        for caret in [end, empty] {
            var gesture = HardwareHoldGesture()
            XCTAssertEqual(
                outputs(&gesture, caret, at: press(at: 10, repeats: 6)),
                [.ignored, .arm, .ignored, .hold, .ignored, .ignored, .ignored]
            )
            let last = 10.91
            XCTAssertTrue(gesture.isHeld)
            XCTAssertEqual(gesture.checkRelease(at: last + 0.2), .ignored, "a repeat may still be on its way")
            XCTAssertEqual(gesture.checkRelease(at: last + 0.36), .release)
            XCTAssertEqual(gesture.checkRelease(at: last + 0.8), .ignored, "once")
            XCTAssertFalse(gesture.isHeld)
        }
    }

    func testTheHoldAfterFiresToo() {
        var gesture = HardwareHoldGesture()
        _ = outputs(&gesture, end, at: press(at: 10, repeats: 4))
        XCTAssertEqual(gesture.checkRelease(at: 11.2), .release)
        XCTAssertTrue(outputs(&gesture, end, at: press(at: 12, repeats: 4)).contains(.hold))
    }

    func testThePressThatBringsTheCursorToTheEndCounts() {
        var gesture = HardwareHoldGesture()
        XCTAssertEqual(gesture.report(middle, at: 9), .ignored)
        XCTAssertTrue(outputs(&gesture, end, at: press(at: 10, repeats: 3)).contains(.hold))
    }

    func testTravellingDownToTheEndNeverDictates() {
        var gesture = HardwareHoldGesture()
        for (line, time) in press(at: 10, repeats: 8).enumerated() {
            let caret = Caret(before: "line \(line)", after: "more", hasText: true, document: nil)
            XCTAssertEqual(gesture.report(caret, at: time), .ignored)
        }
        let atTheEnd = (1...30).map { 11.11 + Double($0) * 0.1 }
        XCTAssertEqual(Set(outputs(&gesture, end, at: atTheEnd)), [.ignored])
    }

    func testTapsByHandNeverDictate() {
        for gap in [0.2, 0.25, 0.4, 0.55, 0.8] {
            var gesture = HardwareHoldGesture()
            let taps = (0..<12).map { 10 + Double($0) * gap }
            XCTAssertFalse(outputs(&gesture, end, at: taps).contains(.hold), "every \(gap) s")
        }
    }

    func testATapJustBeforeAHoldDoesNotSpoilIt() {
        for gap in [0.12, 0.3] {
            var gesture = HardwareHoldGesture()
            _ = gesture.report(end, at: 10)
            XCTAssertTrue(outputs(&gesture, end, at: press(at: 10 + gap, repeats: 3)).contains(.hold))
        }
    }

    func testTypingNeverDictates() {
        var gesture = HardwareHoldGesture()
        for (count, time) in press(at: 10, repeats: 30).enumerated() {
            let caret = Caret(
                before: String(repeating: "a", count: count + 1), after: nil, hasText: true, document: nil
            )
            XCTAssertEqual(gesture.report(caret, at: time), .ignored)
        }
    }

    func testAwayFromTheEndNothingDictates() {
        var gesture = HardwareHoldGesture()
        XCTAssertEqual(Set(outputs(&gesture, middle, at: press(at: 10, repeats: 20))), [.ignored])
        let hidden = Caret(before: nil, after: nil, hasText: true, document: nil)
        XCTAssertEqual(
            Set(outputs(&gesture, hidden, at: press(at: 20, repeats: 20))), [.ignored],
            "a field that shows none of its text"
        )
    }

    func testAnotherFieldStartsOver() {
        var gesture = HardwareHoldGesture()
        var other = end
        other.document = UUID()
        _ = outputs(&gesture, end, at: [10, 10.41, 10.51])
        XCTAssertEqual(gesture.report(other, at: 10.61), .ignored)
        XCTAssertFalse(gesture.isHeld)
    }

    func testHostsThatReportEachKeyTwice() {
        var gesture = HardwareHoldGesture()
        let twice = press(at: 10, repeats: 5).flatMap { [$0, $0 + 0.004] }
        XCTAssertEqual(outputs(&gesture, end, at: twice).filter { $0 == .hold }.count, 1)
        XCTAssertEqual(gesture.checkRelease(at: 11.3), .release)
    }

    func testLateRepeatsKeepTheHold() {
        var gesture = HardwareHoldGesture()
        _ = outputs(&gesture, end, at: press(at: 10, repeats: 3))
        XCTAssertTrue(gesture.isHeld)
        for time in [10.9, 11.2, 11.5] {
            XCTAssertEqual(gesture.checkRelease(at: time), .ignored)
            XCTAssertEqual(gesture.report(end, at: time), .ignored)
        }
        XCTAssertEqual(gesture.checkRelease(at: 11.86), .release)
    }

    func testHexsOwnEditsAreNotKeys() {
        var gesture = HardwareHoldGesture()
        for time in press(at: 10, repeats: 20) {
            gesture.noteOwnEdit(at: time - 0.01)
            XCTAssertEqual(gesture.report(end, at: time), .ignored)
        }
    }

    func testLiveWordsDuringAHoldDoNotEndIt() {
        var gesture = HardwareHoldGesture()
        let times = press(at: 10, repeats: 40)
        var due = Double.infinity
        for (index, time) in times.enumerated() {
            if index > 4, index.isMultiple(of: 3) { gesture.noteOwnEdit(at: time - 0.02) }
            var grown = end
            if index > 4 { grown.before = "Hello there word \(index / 3)" }
            if gesture.isHeld { XCTAssertEqual(gesture.checkRelease(at: time), .ignored) }
            _ = gesture.report(grown, at: time)
            due = gesture.releaseDue
        }
        XCTAssertTrue(gesture.isHeld)
        XCTAssertEqual(gesture.checkRelease(at: due), .release)
    }

    func testResetForgetsAHold() {
        var gesture = HardwareHoldGesture()
        _ = outputs(&gesture, end, at: press(at: 10, repeats: 3))
        gesture.reset()
        XCTAssertFalse(gesture.isHeld)
        XCTAssertEqual(gesture.checkRelease(at: 12), .ignored)
    }

    /// The experiment is off until it is picked, and it keeps its App Group key.
    @MainActor func testIsOffByDefaultAndKeepsItsAppGroupKey() throws {
        let suite = "HardwareHoldGestureTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = FullKeyboardSettings(defaults: defaults)

        XCTAssertEqual(settings.hardwareKeyDictation, .off)
        XCTAssertEqual(FullKeyboardSettings(defaults: nil).hardwareKeyDictation, .off, "without the App Group")
        for choice in HardwareKeyDictation.allCases {
            settings.hardwareKeyDictation = choice
            XCTAssertEqual(FullKeyboardSettings(defaults: defaults).hardwareKeyDictation, choice)
        }
        settings.hardwareKeyDictation = .holdToTalk
        XCTAssertEqual(defaults.string(forKey: "experiments.hardwareKeyDictation"), "holdToTalk")
        defaults.set("something later", forKey: "experiments.hardwareKeyDictation")
        XCTAssertEqual(settings.hardwareKeyDictation, .off)
    }
}
