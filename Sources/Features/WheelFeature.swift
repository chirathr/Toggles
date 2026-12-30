import Foundation
import Observation

/// Reverses the mouse wheel, and starts by itself once the permission is given.
@MainActor @Observable
final class WheelFeature: Feature {
    private(set) var isOn: Bool
    private(set) var linesPerTick: Int
    private(set) var needsPermission = false

    private let settings: Settings
    private let permission: Permission
    private let wheel: any ScrollEvents
    private let timers: Timers
    private var retryTimer: Timer?

    init(settings: Settings, permission: Permission = .accessibility, wheel: any ScrollEvents = Wheel(), timers: Timers = Timers()) {
        self.settings = settings
        self.permission = permission
        self.wheel = wheel
        self.timers = timers
        isOn = settings.wheelOn
        linesPerTick = settings.linesPerTick
    }

    func start() {
        Wheel.linesPerTick.store(linesPerTick, ordering: .relaxed)
        Wheel.onPause = { [weak self] in if self?.isOn == true { self?.startWheel() } }
        if isOn { startWheel() }
    }

    /// The wheel works all the time. Opening the panel only finds out sooner that the permission has been given.
    func visibilityChanged(from old: Visibility, to now: Visibility) {
        if now.justOpened(since: old), needsPermission { startWheel() }
    }

    func set(on: Bool) {
        isOn = on
        settings.wheelOn = on
        if on { startWheel() } else { wheel.stop(); stopRetrying() }
    }

    func setLinesPerTick(_ lines: Int) {
        settings.linesPerTick = lines
        linesPerTick = settings.linesPerTick
        Wheel.linesPerTick.store(linesPerTick, ordering: .relaxed)
    }

    func openPrivacySettings() { permission.request() }

    private func startWheel() {
        if wheel.start() {
            stopRetrying()
            return permission.granted()  // working is the real proof
        }
        if !needsPermission { needsPermission = true }
        permission.wait(self) { [weak self] in if self?.needsPermission == true { self?.startWheel() } }
        guard retryTimer == nil else { return }
        // Keep trying, so that it starts by itself once the permission is given.
        retryTimer = timers.every(10, tolerance: 5) { [weak self] in self?.startWheel() }
    }

    private func stopRetrying() {
        if needsPermission { needsPermission = false }
        retryTimer?.invalidate()
        retryTimer = nil
    }
}
