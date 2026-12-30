import CoreGraphics
import Foundation
import Synchronization

/// Receives scroll events from macOS and passes them through Flip.swift.
/// This is the only part that needs the permission. It asks for scroll events and nothing else.
@MainActor
final class Wheel {
    /// 0 to 10. See Flip.swift.
    nonisolated static let linesPerTick = Atomic<Int>(3)
    /// Called on the main thread when macOS has paused the events.
    static var onPause: () -> Void = {}

    private var tap: CFMachPort?

    /// Returns false if there is no permission.
    func start() -> Bool {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: true)
            if CGEvent.tapIsEnabled(tap: tap) { return true }
            stop()  // the permission has been taken away
        }
        tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1) << CGEventType.scrollWheel.rawValue,  // scroll events only
            callback: { _, type, event, _ in
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    DispatchQueue.main.async { MainActor.assumeIsolated { Wheel.onPause() } }
                } else {
                    flipIfWheel(event, linesPerTick: Int64(Wheel.linesPerTick.load(ordering: .relaxed)))
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: nil)
        guard let tap, let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return false }
        // Its own thread, so that scrolling never waits for the menu. It ends when the tap is stopped.
        nonisolated(unsafe) let events = source
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), events, .commonModes)
            CFRunLoopRun()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    func stop() {
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
    }
}
