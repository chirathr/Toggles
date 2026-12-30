import Foundation
import Observation

/// Keeps the Mac awake, for a while or until it is turned off, and shows you as active. Both are always off when the app opens.
@MainActor @Observable
final class AwakeFeature: Feature {
    private(set) var isOn = false
    private(set) var time: AwakeTime
    private(set) var until: Date?
    private(set) var stayActive = StayActiveTime.off
    private(set) var stayActiveFailed = false

    private let settings: Settings
    private let permission: Permission
    private let awake: Awake
    private let pointer: StayActive
    private let timers: Timers
    private let clock: () -> Date
    private var endTimer: Timer?

    init(settings: Settings, permission: Permission = .accessibility, awake: Awake = Awake(), pointer: StayActive = StayActive(),
         timers: Timers = Timers(), clock: @escaping () -> Date = { Date() }) {
        self.settings = settings
        self.permission = permission
        self.awake = awake
        self.pointer = pointer
        self.timers = timers
        self.clock = clock
        time = settings.awakeTime
    }

    func start() {
        pointer.onResult = { [weak self] in self?.pointerMoved($0) }
    }

    /// Works for as long as it is on, whatever can be seen. Opening the panel only makes sure that what it says is up to date.
    func visibilityChanged(from old: Visibility, to now: Visibility) {
        guard now.justOpened(since: old) else { return }
        if stayActiveFailed, permission.isGiven { updatePointer() }
        endIfOver()
    }

    func macWoke() { endIfOver() }  // the time may have run out while the Mac was asleep

    func set(on: Bool) {
        if on { _ = awake.start(time, now: clock()) } else { awake.stop() }
        awakeChanged()
    }

    func setTime(_ new: AwakeTime) {
        time = new
        settings.awakeTime = new
        if isOn { set(on: true) }  // count from now
    }

    var detail: String {
        guard isOn else { return "Off" }
        let active = stayActive == .off ? "" : ", staying active"
        guard let until else { return (active.isEmpty ? "On until you turn it off" : "On") + active }
        return "On until \(until.formatted(date: .omitted, time: .shortened))\(active)"
    }

    /// Works only while the Mac is kept awake, so choosing it turns that on.
    func setStayActive(_ time: StayActiveTime) {
        stayActive = time
        if time != .off, !isOn { set(on: true) } else { updatePointer() }
    }

    private func updatePointer() {
        let time = isOn ? stayActive : .off
        stayActiveFailed = time != .off && !permission.isGiven
        pointer.start(time)
        if stayActiveFailed { waitToMovePointer() } else if time != .off { permission.granted() }
    }

    private func pointerMoved(_ worked: Bool) {
        if stayActiveFailed == worked { stayActiveFailed = !worked }
        if worked { permission.granted() } else if !permission.isGiven { waitToMovePointer() }
    }

    private func waitToMovePointer() {
        permission.wait(self) { [weak self] in if self?.stayActiveFailed == true { self?.updatePointer() } }
    }

    private func endIfOver() {
        if awake.isOver(now: clock()) { set(on: false) }
    }

    private func awakeChanged() {
        isOn = awake.isOn
        until = awake.until
        updatePointer()
        endTimer?.invalidate()
        endTimer = awake.until.map { until in timers.every(5, from: until, tolerance: 0) { [weak self] in self?.endIfOver() } }
    }
}
