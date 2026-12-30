import Observation

/// Bluetooth devices from any maker, with the batteries that macOS knows. Watches only while the panel is open, also with
/// Devices closed, because its row warns about low batteries.
@MainActor @Observable
final class BluetoothBatteryDriver: DeviceDriver {
    private(set) var devices: [Device] = []

    private let source: any AccessorySource

    init(source: any AccessorySource = AccessoryWatch()) { self.source = source }

    func visibilityChanged(from old: Visibility, to now: Visibility) {
        if now.justOpened(since: old) {
            read()
            source.watch { [weak self] in self?.read() }
        } else if !now.panelOpen, old.panelOpen {
            source.stop()
        }
    }

    private func read() { devices = source.read().map(\.device) }
}

extension Accessory {
    var device: Device {
        Device(id: "bluetooth-\(id)", symbol: symbol, name: name, detail: detail, battery: .init(percent: percent, charging: charging), product: product)
    }
}
