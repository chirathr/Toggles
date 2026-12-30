import Foundation
import IOKit
import IOKit.ps

/// Reads temperature, power, fans, memory and battery. It changes nothing.
@MainActor
final class Sensors {
    private let chip = SensorChip()
    private let host = mach_host_self()
    private var batteryChanged: () -> Void = {}

    /// Calls back when macOS says the battery or charger has changed, so it never has to be polled.
    func watchBattery(_ changed: @escaping () -> Void) {
        batteryChanged = changed
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ me in
            nonisolated(unsafe) let me = me
            MainActor.assumeIsolated { Unmanaged<Sensors>.fromOpaque(me!).takeUnretainedValue().batteryChanged() }
        }, me)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func cpu() -> Double? { Readings.hottest(SensorChip.cpuCores.compactMap(chip.value)) }
    func watts() -> Double? { chip.value("PSTR") }

    /// Everything, for the open panel.
    func readAll() -> Readings {
        var now = Readings()
        now.cpu = cpu()
        now.watts = watts()
        now.fans = (0..<min(Int(chip.value("FNum") ?? 0), 4)).compactMap { chip.value("F\($0)Ac") }
        now.memoryTotal = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        now.memoryUsed = memoryUsed()
        now.battery = battery()
        return now
    }

    /// The same sum as "Memory Used" in Activity Monitor: apps, wired and compressed.
    private func memoryUsed() -> Double? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let pages = Double(stats.internal_page_count) - Double(stats.purgeable_count) + Double(stats.wire_count) + Double(stats.compressor_page_count)
        return pages * Double(getpagesize()) / 1_073_741_824
    }

    func battery() -> MacBattery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let percent = details[kIOPSCurrentCapacityKey] as? Int else { continue }
            var battery = MacBattery(percent: percent)
            battery.pluggedIn = details[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            battery.charging = details[kIOPSIsChargingKey] as? Bool == true
            battery.minutesLeft = details[battery.charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
            if let original = chip.value("B0DC"), original > 0, let current = chip.value("B0NC") { battery.health = min(Int((current / original * 100).rounded()), 100) }
            battery.cycles = chip.value("B0CT").map { Int($0) }
            battery.chargerWatts = (IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any])?[kIOPSPowerAdapterWattsKey] as? Int
            if battery.pluggedIn { battery.chargerWattsNow = chip.value("PDTR") }
            return battery
        }
        return nil
    }
}
