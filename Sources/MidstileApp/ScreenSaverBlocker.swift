import AppKit
import IOKit.pwr_mgt
import MidstileCore

/// Keeps the screen saver and display sleep away with a power assertion.
/// macOS releases the assertion when the process ends, also on a crash.
@MainActor
final class ScreenSaverBlocker {
    private(set) var session: ScreenSaverPrevention.Session?
    var onChange: (() -> Void)?

    private var assertion: IOPMAssertionID?
    private var endTimer: DispatchSourceTimer?

    func start(_ session: ScreenSaverPrevention.Session) {
        if assertion == nil {
            var id = IOPMAssertionID(0)
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Midstile: Prevent Screen Saver" as CFString,
                &id
            )
            guard result == kIOReturnSuccess else {
                logger.error("the screen saver could not be prevented: \(result)")
                NSSound.beep()
                return
            }
            assertion = id
        }
        self.session = session
        scheduleEnd()
        onChange?()
    }

    func stop() {
        guard let assertion else { return }
        let result = IOPMAssertionRelease(assertion)
        // While the assertion may still be there, the session stays, so the
        // menu keeps telling so and offers to release it again.
        guard result == kIOReturnSuccess || result == kIOReturnNotFound else {
            logger.error("the screen saver assertion could not be released: \(result)")
            NSSound.beep()
            return
        }
        self.assertion = nil
        session = nil
        scheduleEnd()
        onChange?()
    }

    private func scheduleEnd() {
        endTimer?.cancel()
        endTimer = nil
        guard case .until(let end) = session else { return }
        // A wall-clock deadline, unlike a Timer, keeps counting while the Mac
        // sleeps and follows changes of the system clock.
        let time = end.timeIntervalSince1970
        let deadline = DispatchWallTime(timespec: timespec(
            tv_sec: Int(time),
            tv_nsec: Int((time - time.rounded(.down)) * 1_000_000_000)
        ))
        // The ⌘+⌘ menu runs inside a main-queue block, which holds back the
        // main queue until it closes. A run loop block still gets through.
        let timer = DispatchSource.makeTimerSource(queue: .global())
        timer.schedule(wallDeadline: deadline)
        let handler: @Sendable () -> Void = { [weak self] in
            let main = CFRunLoopGetMain()
            CFRunLoopPerformBlock(main, CFRunLoopMode.commonModes.rawValue) {
                MainActor.assumeIsolated { self?.endSession(at: end) }
            }
            CFRunLoopWakeUp(main)
        }
        timer.setEventHandler(handler: handler)
        timer.resume()
        endTimer = timer
    }

    private func endSession(at end: Date) {
        // Another session can have started while this call was on its way.
        guard session == .until(end) else { return }
        stop()
    }
}
