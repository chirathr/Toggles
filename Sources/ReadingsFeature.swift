import Foundation
import Observation

/// Temperature, power, memory and battery, and which of them are in the menu bar.
@MainActor @Observable
final class ReadingsFeature: Feature {
    private(set) var now = Readings() { didSet { updateBar() } }
    private(set) var shown: Set<BarPart> { didSet { updateBar() } }
    /// Changes much less often than `now`, so that the menu bar can leave the rest alone.
    private(set) var bar: BarReadings

    private let settings: Settings
    private let sensors: any SensorReader
    private let timers: Timers
    private var visibility = Visibility()
    private var timer: Timer?

    init(settings: Settings, sensors: any SensorReader = Sensors(), timers: Timers = Timers()) {
        self.settings = settings
        self.sensors = sensors
        self.timers = timers
        let shown = settings.shown
        self.shown = shown
        bar = BarReadings(Readings(), shown: shown)
    }

    func start() {
        sensors.watchBattery { [weak self] in self?.readBattery() }
        sensors.watchPressure { [weak self] in self?.readPressure() }
        readPressure()
        readBattery()
        updateSensors()
    }

    func visibilityChanged(from old: Visibility, to now: Visibility) {
        visibility = now
        if now.justOpened(since: old) { readBattery() }
        let detailsAppeared = now.shows(.details) && !old.shows(.details)
        if detailsAppeared || now.showsPanel != old.showsPanel || now.showsMenuBar != old.showsMenuBar { updateSensors() }
    }

    func secondPassed() { readSensors() }

    func set(_ part: BarPart, shown isShown: Bool) {
        if isShown { shown.insert(part) } else { shown.remove(part) }
        settings.set(part, shown: isShown)
        updateSensors()
        readBattery()
    }

    /// Reads now, and then as often as what can be seen needs: every second for the panel, which `secondPassed` does, and otherwise
    /// every 10, only for numbers in the menu bar. With no such numbers or with the screen off, there is no timer at all.
    private func updateSensors() {
        timer?.invalidate()
        timer = nil
        if visibility.showsPanel { return readSensors() }
        guard visibility.showsMenuBar, !shown.isDisjoint(with: [.cpu, .power, .memory]) else { return }
        readSensors()
        timer = timers.every(10, tolerance: 5) { [weak self] in self?.readSensors() }
    }

    private func readSensors() {
        var new = now
        if visibility.showsPanel {
            new = sensors.readAll(battery: now.battery, details: visibility.shows(.details))
        } else {
            if shown.contains(.cpu) { new.cpu = Readings.steady(new.cpu, sensors.cpu(), within: 2) }
            if shown.contains(.power) { new.watts = Readings.steady(new.watts, sensors.watts(), within: 1) }
            if shown.contains(.memory) { sensors.readMemory(into: &new) }
        }
        if new != now { now = new }
    }

    /// macOS says when this changes, also with the screen off, and it isn't read again when the screen comes on.
    private func readBattery() {
        guard visibility.panelOpen || shown.contains(.battery) else { return }
        let new = sensors.battery()
        if new != now.battery { now.battery = new }
    }

    private func readPressure() {
        let new = sensors.pressure()
        if new != now.pressure { now.pressure = new }
    }

    private func updateBar() {
        let new = BarReadings(now, shown: shown)
        if new != bar { bar = new }
    }
}
