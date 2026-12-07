import Foundation

/// Settings › Labs › Hold ⌥↓ to dictate (iPad): what the keys do on an attached keyboard.
nonisolated enum HardwareKeyDictation: String, CaseIterable, Sendable {
    case off
    /// Dictates while the keys are held; letting go finishes it, as push to talk on the Hex key.
    case holdToTalk
    /// A hold starts dictating, and the next hold finishes it.
    case startAndStop
}

/// Reads a key held on a hardware keyboard from the only trace of one that reaches a keyboard
/// extension. iPadOS sends hardware key presses to the app alone: the extension gets no
/// `pressesBegan`, no `UIKeyCommand` and no `GCKeyboard` events. Keys that move the cursor do
/// call `textDidChange`, once per key repeat and even when the cursor has nowhere left to go.
/// So ⌥↓ held in the last paragraph takes the cursor to the end of the text and then reports
/// that same end about ten times a second until it is let go.
///
/// The modifier itself can't be seen: ↓ or → held at the end of the text reads the same.
nonisolated struct HardwareHoldGesture: Equatable, Sendable {
    /// What the field reports around the cursor.
    struct Caret: Equatable, Sendable {
        var before: String?
        var after: String?
        var hasText: Bool
        var document: UUID?

        /// At the end of the text, or in an empty field. A field that has text but shows none
        /// of it (a terminal) may have the cursor anywhere.
        var isAtEnd: Bool {
            guard (after ?? "").isEmpty else { return false }
            return !(before ?? "").isEmpty || !hasText
        }
    }

    enum Output: Equatable, Sendable {
        case ignored
        /// The first repeat at the end of the text: likely a hold, so get ready. Opens no microphone.
        case arm
        case hold
        case release
    }

    /// Repeats at the same end that make a hold. iPadOS waits 0.4 s before the first and 0.1 s
    /// before each one after, so a hold fires about 0.6 s after the keys go down.
    static let repeatsForHold = 3
    /// The longest wait from a press to its first repeat.
    static let longestFirstGap: TimeInterval = 0.6
    /// The longest wait between repeats, and shorter than the one before the first. Only a hold
    /// that starts at the end has that first wait there, so holding a key to travel down through
    /// the text never dictates on reaching the end; taps by hand are slower than repeats.
    static let longestRepeatGap: TimeInterval = 0.17
    /// Some hosts report one key more than once.
    static let shortestGap: TimeInterval = 0.03
    /// The longest a hold takes to fire, from the press.
    static let longestHold = longestFirstGap + Double(repeatsForHold) * longestRepeatGap
    /// No report for this long after a hold: the keys were let go. Longer than
    /// `longestRepeatGap`, so a late report doesn't cut a dictation short.
    static let releaseGap: TimeInterval = 0.35
    /// Some hosts report Hex's own edits back too: a report this soon after one doesn't start
    /// a hold.
    static let ownEditEcho: TimeInterval = 0.08

    private(set) var isHeld = false
    private var caret: Caret?
    private var repeats = 0
    private var lastReportAt: TimeInterval = 0
    private var ownEditAt: TimeInterval = -.infinity

    /// The field called `textDidChange`.
    mutating func report(_ next: Caret, at time: TimeInterval) -> Output {
        // While held, Live words change the text between the keys' reports, so each one counts:
        // a host that reports Hex's edits back too only ends the hold a little later.
        if isHeld {
            lastReportAt = time
            return .ignored
        }
        guard time - ownEditAt >= Self.ownEditEcho else { return .ignored }
        let gap = time - lastReportAt
        guard next == caret, next.isAtEnd else {
            caret = next
            repeats = 0
            lastReportAt = time
            return .ignored
        }
        guard gap >= Self.shortestGap else { return .ignored }
        lastReportAt = time
        if gap > Self.longestFirstGap {
            repeats = 0
        } else if gap > Self.longestRepeatGap {
            repeats = 1
            return .arm
        } else if repeats > 0 {
            repeats += 1
            if repeats >= Self.repeatsForHold {
                isHeld = true
                return .hold
            }
        }
        return .ignored
    }

    /// Hex is changing the text or moving the cursor itself.
    mutating func noteOwnEdit(at time: TimeInterval) {
        ownEditAt = time
        guard !isHeld else { return }
        caret = nil
        repeats = 0
    }

    /// When `checkRelease` is due while held.
    var releaseDue: TimeInterval { lastReportAt + Self.releaseGap }

    mutating func checkRelease(at time: TimeInterval) -> Output {
        guard isHeld, time >= releaseDue else { return .ignored }
        reset()
        return .release
    }

    /// The setting changed, or the keyboard hid with the keys held.
    mutating func reset() {
        isHeld = false
        caret = nil
        repeats = 0
    }
}
