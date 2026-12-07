import UIKit

/// Settings › Labs › Hold ⌥↓ to dictate (iPad): the keys on an attached keyboard dictate, as
/// the Hex key would, whether the keyboard's own surface is on screen or iPadOS keeps it at no
/// height. `HardwareHoldGesture` says why it reads the cursor's reports and not the keys.
extension KeyboardViewController {
    /// The field reported a change that may be a hardware cursor key.
    func readHardwareHold() {
        guard hardwareKeyDictation != .off else { return }
        let now = Date().timeIntervalSince1970
        let caret = HardwareHoldGesture.Caret(
            before: textDocumentProxy.documentContextBeforeInput,
            after: textDocumentProxy.documentContextAfterInput,
            hasText: textDocumentProxy.hasText,
            document: currentDocument
        )
        switch hardwareHold.report(caret, at: now) {
        case .arm:
            // The capture page only, so the start waits for nothing but the microphone.
            if isShown { hexKeyPressed(at: now) }
        case .hold:
            scheduleHardwareRelease()
            if wakeForHardwareKeys() { hardwareKeysHeld() }
        case .ignored, .release:
            break
        }
    }

    /// Hex is about to edit the field or move the cursor: the report that follows isn't a key's.
    func noteOwnEdit() {
        guard hardwareKeyDictation != .off else { return }
        hardwareHold.noteOwnEdit(at: Date().timeIntervalSince1970)
    }

    /// The setting changed, or the keyboard is going away, which ends a dictation under way. A
    /// press that may still become a hold goes on counting: iPadOS can take the keys off screen
    /// because of that very press.
    func forgetHardwareHold() {
        dictatingFromHardwareHold = false
        guard hardwareHold.isHeld else { return }
        hardwareReleaseWork?.cancel()
        hardwareReleaseWork = nil
        hardwareHold.reset()
    }

    private func hardwareKeysHeld() {
        // The press took the keys off screen, and that finished the dictation it was to finish.
        let sinceHidden = Date().timeIntervalSince1970 - hidDictatingAt
        guard sinceHidden > HardwareHoldGesture.longestHold else { return }
        switch viewModel.stagePhase {
        case .idle, .failed:
            startFromHardwareKeys()
        case .starting, .recording:
            guard hardwareKeyDictation == .startAndStop else { return }
            typingLog?.ui("dictation_stop", [TypingLogField("from", .string("hardware_keys"))])
            viewModel.onStopTap?()
        case .transcribing:
            break
        }
    }

    private func startFromHardwareKeys() {
        guard !KeyboardFieldRouting.route(for: textDocumentProxy.keyboardType).field.isNumberPad else { return }
        fullKeyboard?.engine.clearPendingSelectionDictation()
        let route: String
        switch viewModel.route {
        case .warm:
            route = "warm"
            viewModel.onDictateTap?()
        case .inKeyboard:
            route = "keyboard"
            viewModel.onLocalDictateTap?()
        case .needsModel, .opensHex:
            // Says why on the keyboard; never leaves the app you type in.
            if !viewModel.dictationTapOpensHex { viewModel.dictateWhereUnavailable() }
            return
        case .setUp:
            return
        }
        dictatingFromHardwareHold = hardwareKeyDictation == .holdToTalk
        typingLog?.ui("hardware_keys", [TypingLogField("dictation", .string(route))])
        KeyboardProbeLog.shared.write("hardware keys held: \(hardwareKeyDictation.rawValue), \(route)")
    }

    /// Nothing says a hardware key was let go; its repeats just stop.
    private func scheduleHardwareRelease() {
        hardwareReleaseWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.checkHardwareRelease() }
        }
        hardwareReleaseWork = work
        let wait = max(0.01, hardwareHold.releaseDue - Date().timeIntervalSince1970)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }

    private func checkHardwareRelease() {
        hardwareReleaseWork = nil
        guard hardwareHold.isHeld else { return }
        guard hardwareHold.checkRelease(at: Date().timeIntervalSince1970) == .release else {
            scheduleHardwareRelease()
            return
        }
        guard dictatingFromHardwareHold else { return }
        dictatingFromHardwareHold = false
        // Done or Cancel may have ended it with the keys still down.
        guard viewModel.stagePhase == .starting || viewModel.stagePhase == .recording else { return }
        KeyboardProbeLog.shared.write("hardware keys let go")
        typingLog?.ui("dictation_stop", [TypingLogField("from", .string("hardware_keys_release"))])
        viewModel.onStopTap?()
    }
}
