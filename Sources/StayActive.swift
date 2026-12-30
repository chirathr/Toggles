import CoreGraphics
import Foundation
import os

enum StayActiveTime: Int, CaseIterable, Identifiable {  // in minutes
    case off = 0, one = 1, two = 2, four = 4, random = -1

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .off: "Off"
        case .one: "Every minute"
        case .random: "Every 1–4 minutes"
        default: "Every \(rawValue) minutes"
        }
    }
    /// How long to leave the pointer alone, in seconds.
    func pause() -> Double { self == .random ? Double.random(in: 60...240) : Double(rawValue) * 60 }
}

/// Moves the pointer one step and back when nobody has touched the Mac for a while, so that chat apps don't show you as away.
/// macOS's gentler way of saying "someone is here" doesn't reset the idle time that those apps look at.
@MainActor
final class StayActive {
    /// Called with whether the last attempt worked.
    var onResult: (Bool) -> Void = { _ in }

    private let permission: Permission
    private let idle: () -> Double
    private let timers: Timers
    private let log = Logger(subsystem: "local.toggles", category: "stay active")
    private var time = StayActiveTime.off
    private var timer: Timer?

    init(permission: Permission = .accessibility, idle: @escaping () -> Double = StayActive.secondsUntouched, timers: Timers = Timers()) {
        self.permission = permission
        self.idle = idle
        self.timers = timers
    }

    func start(_ new: StayActiveTime) {
        stop()
        time = new
        guard new != .off else { return }
        let pause = new.pause()
        wait(Self.remaining(of: pause, idle: idle()) ?? 1, of: pause)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// How much longer to wait, or nil if the Mac has been idle for the whole pause.
    nonisolated static func remaining(of pause: Double, idle: Double) -> Double? { idle >= pause - 1 ? nil : max(pause - idle, 1) }

    nonisolated static func secondsUntouched() -> Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) }

    private func wait(_ seconds: Double, of pause: Double) {
        timer = timers.once(after: seconds, tolerance: 2) { [weak self] in
            guard let self else { return }
            if let more = Self.remaining(of: pause, idle: self.idle()) { return self.wait(more, of: pause) }
            if self.permission.isGiven { self.nudge() } else { self.onResult(false) }
            let pause = self.time.pause()
            self.wait(pause, of: pause)  // all of it, even if that didn't work
        }
    }

    private func nudge() {
        guard let here = CGEvent(source: nil)?.location else { return onResult(false) }
        let there = CGPoint(x: here.x > 0 ? here.x - 1 : here.x + 1, y: here.y)
        for point in [there, here] { CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            let worked = self.idle() < 5
            self.log.notice("moved the pointer, and macOS \(worked ? "noticed" : "ignored it", privacy: .public)")
            self.onResult(worked)
        }
    }
}
