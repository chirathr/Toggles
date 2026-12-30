import Foundation
import IOKit
import IOKit.ps

/// Reads temperature, power, fans, memory and battery. It changes nothing.
@MainActor
final class Sensors {
    /// The cores of an M3 Pro: efficiency (Te) and performance (Tp). Apple doesn't document these. They were picked
    /// because they follow the load. On another chip they may be missing, and then no temperature is shown.
    private static let cores = ["Te05", "Te0H", "Te0S", "Tp05", "Tp0D", "Tp0L", "Tp0S", "Tp0V", "Tp0b", "Tp0h", "Tp0n", "Tp0v", "Tp0z", "Tp17", "Tp1F", "Tp1J", "Tp1R"]

    private var batteryChanged: () -> Void = {}
    private var chip: io_connect_t = 0
    private var known: [String: (length: UInt32, type: String)?] = [:]
    private let host = mach_host_self()

    init() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        if service != 0 { IOServiceOpen(service, mach_task_self_, 0, &chip); IOObjectRelease(service) }
    }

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

    func cpu() -> Double? { Readings.hottest(Self.cores.compactMap(value)) }
    func watts() -> Double? { value("PSTR") }

    /// Everything, for the open panel.
    func readAll() -> Readings {
        var now = Readings()
        now.cpu = cpu()
        now.watts = watts()
        now.fans = (0..<min(Int(value("FNum") ?? 0), 4)).compactMap { value("F\($0)Ac") }
        now.memoryTotal = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        now.memoryUsed = memoryUsed()
        now.battery = battery()
        return now
    }

    private func value(_ key: String) -> Double? {
        if known[key] == nil { known[key] = .some(ask(.describe, key).flatMap(SensorMessage.description)) }
        guard let found = known[key], let info = found else { return nil }
        return ask(.read, key, length: info.length).flatMap { SensorMessage.value($0, type: info.type) }
    }

    private func ask(_ question: SensorMessage.Question, _ key: String, length: UInt32 = 0) -> [UInt8]? {
        guard chip != 0 else { return nil }
        let message = SensorMessage.ask(question, key: key, length: length)
        var reply = [UInt8](repeating: 0, count: SensorMessage.size), size = SensorMessage.size
        return IOConnectCallStructMethod(chip, 2, message, message.count, &reply, &size) == kIOReturnSuccess ? reply : nil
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
            if let original = value("B0DC"), original > 0, let current = value("B0NC") { battery.health = min(Int((current / original * 100).rounded()), 100) }
            battery.cycles = value("B0CT").map { Int($0) }
            battery.chargerWatts = (IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any])?[kIOPSPowerAdapterWattsKey] as? Int
            if battery.pluggedIn { battery.chargerWattsNow = value("PDTR") }
            return battery
        }
        return nil
    }
}
