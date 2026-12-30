/// Knows one family of devices, or one place where devices are found. Works only as much as `visibilityChanged` allows.
///
/// Drivers are @Observable, so the list is redrawn when their devices change. Setting the same ones again redraws nothing (tested).
@MainActor
protocol DeviceDriver: Feature {
    var devices: [Device] { get }
    /// The user has changed this control, which already has the new value. Show it in `devices` at once.
    func set(_ control: DeviceControl, of id: Device.ID)
    /// The user has clicked the button of the device's problem.
    func solveProblem(of id: Device.ID)
}

extension DeviceDriver {
    func set(_ control: DeviceControl, of id: Device.ID) {}
    func solveProblem(of id: Device.ID) {}
}

/// All devices from all drivers, as one list. Knows none of them itself.
@MainActor
final class DeviceCenter: Feature {
    /// What needs attention while Devices is closed.
    enum Alert: Equatable { case problem(String), lowBattery(String) }

    private typealias Part = (driver: any DeviceDriver, device: Device)

    /// Their devices are listed in this order.
    let drivers: [any DeviceDriver]

    /// To add a family of devices, add its driver here.
    convenience init(settings: Settings) {
        self.init(drivers: [
            LogitechDriver(settings: settings),
            BluetoothBatteryDriver(),
            InzoneDriver(),
        ])
    }

    init(drivers: [any DeviceDriver]) { self.drivers = drivers }

    func start() { drivers.forEach { $0.start() } }
    func visibilityChanged(from old: Visibility, to now: Visibility) { drivers.forEach { $0.visibilityChanged(from: old, to: now) } }
    func secondPassed() { drivers.forEach { $0.secondPassed() } }
    func macWoke() { drivers.forEach { $0.macWoke() } }
    func appQuits() { drivers.forEach { $0.appQuits() } }

    var devices: [Device] {
        let all = parts
        return all.filter { !$0.device.isAddition && !isElsewhere($0, all) }.map { part in
            additions(to: part, all).reduce(into: part.device) { whole, more in
                whole.controls += more.device.controls
                whole.problem = whole.problem ?? more.device.problem
            }
        }
    }

    /// Problems come first, also of a device that can't be listed yet. Then the lowest battery.
    var alert: Alert? {
        if let problem = parts.lazy.compactMap(\.device.problem?.summary).first { return .problem(problem) }
        let low = devices.filter { $0.isReachable && $0.battery.isAlwaysCurrent && $0.battery.isLow }
        return low.min { $0.battery.percent! < $1.battery.percent! }.map { .lowBattery("\($0.name) \($0.battery.percent!)%") }
    }

    /// `control` is one of the device's own, with a new value.
    func set(_ control: DeviceControl, of device: Device) {
        guard let part = parts(of: device).first(where: { $0.device.controls.contains { $0.id == control.id } }), !part.device.controls.contains(control) else { return }
        part.driver.set(control, of: part.device.id)
    }

    func solveProblem(of device: Device) {
        if let part = parts(of: device).first(where: { $0.device.problem != nil }) { part.driver.solveProblem(of: part.device.id) }
    }

    // MARK: Joining the lists
    // Only between drivers. Each one knows its own devices, which can really be two of the same model.

    private var parts: [Part] { drivers.flatMap { driver in driver.devices.map { (driver, $0) } } }

    private func parts(of device: Device) -> [Part] {
        let all = parts
        return all.first { $0.device.id == device.id }.map { [$0] + additions(to: $0, all) } ?? []
    }

    private func additions(to part: Part, _ all: [Part]) -> [Part] {
        all.filter { $0.device.isAddition && $0.driver !== part.driver && $0.device.isSameModel(as: part.device) }
    }

    /// It has moved, such as from a receiver to Bluetooth. If both can be reached, they are two of the same model.
    private func isElsewhere(_ part: Part, _ all: [Part]) -> Bool {
        !part.device.isReachable && all.contains {
            !$0.device.isAddition && $0.device.isReachable && $0.driver !== part.driver && part.device.isSameModel(as: $0.device)
        }
    }
}
