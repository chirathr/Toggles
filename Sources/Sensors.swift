import Foundation
import IOKit
import IOKit.ps
import notify

/// Part of macOS's IOKit, but not documented. Type 4 is accessories.
@_silgen_name("IOPSCopyPowerSourcesByType") private func copyPowerSources(ofType type: Int32) -> Unmanaged<CFTypeRef>?

/// Reads temperature, power, fans, memory and battery. It changes nothing.
@MainActor
final class Sensors {
    private static let gigabyte = 1_073_741_824.0
    private let chip = SensorChip()
    private let host = mach_host_self()
    private var batteryChanged: () -> Void = {}
    private var pressureSource: DispatchSourceMemoryPressure?
    private var accessoryTokens: [Int32] = []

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

    /// Calls back when macOS says the memory pressure has changed, so it never has to be polled either.
    func watchPressure(_ changed: @escaping @MainActor () -> Void) {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { changed() } }
        source.activate()
        pressureSource = source
    }

    func pressure() -> MemoryPressure {
        var level: Int32 = 0, size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
        return MemoryPressure(rawValue: level) ?? .normal
    }

    /// Calls back when an accessory connects, disconnects or its battery changes, until `stopWatchingAccessories`.
    func watchAccessories(_ changed: @escaping @MainActor () -> Void) {
        stopWatchingAccessories()
        for name in ["com.apple.system.accpowersources.attach", "com.apple.system.accpowersources.timeremaining"] {
            var token: Int32 = 0
            let result = notify_register_dispatch(name, &token, .main) { _ in MainActor.assumeIsolated { changed() } }
            if result == NOTIFY_STATUS_OK { accessoryTokens.append(token) }
        }
    }

    func stopWatchingAccessories() {
        accessoryTokens.forEach { notify_cancel($0) }
        accessoryTokens = []
    }

    func accessories() -> [Accessory] {
        guard let info = copyPowerSources(ofType: 4)?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return [] }
        return Accessory.list(from: sources.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] })
    }

    func cpu() -> Double? { Readings.hottest(SensorChip.cpuCores.compactMap(chip.value)) }
    func watts() -> Double? { chip.value("PSTR") }

    /// For the open panel. Of the battery, only what the charger is giving changes all the time.
    func readAll(battery: MacBattery?, details: Bool) -> Readings {
        var now = Readings()
        readMemory(into: &now)
        now.pressure = pressure()
        now.cpu = cpu()
        now.watts = watts()
        now.battery = battery
        guard details else { return now }
        now.swapUsed = swapUsed()
        now.fans = (0..<Int(min(max(chip.value("FNum") ?? 0, 0), 4))).compactMap { chip.value("F\($0)Ac") }
        if battery?.pluggedIn == true { now.battery?.chargerWattsNow = chargerWatts() }
        return now
    }

    private func chargerWatts() -> Double? { chip.value("PDTR") }

    /// The same sum as "Memory Used" in Activity Monitor: apps, wired and compressed.
    func readMemory(into now: inout Readings) {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        let known = result == KERN_SUCCESS, page = Double(getpagesize()) / Self.gigabyte
        let pages = Double(stats.internal_page_count) - Double(stats.purgeable_count) + Double(stats.wire_count) + Double(stats.compressor_page_count)
        now.memoryTotal = Double(ProcessInfo.processInfo.physicalMemory) / Self.gigabyte
        now.memoryUsed = known ? pages * page : nil
        now.memoryCompressed = known ? Double(stats.compressor_page_count) * page : nil
    }

    private func swapUsed() -> Double? {
        var swap = xsw_usage(), size = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 ? Double(swap.xsu_used) / Self.gigabyte : nil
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
            if let original = chip.value("B0DC"), original > 0, let current = chip.value("B0NC") { battery.health = Int((min(max(current / original, 0), 1) * 100).rounded()) }
            battery.cycles = chip.value("B0CT").flatMap { Int(exactly: $0) }
            battery.chargerWatts = (IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any])?[kIOPSPowerAdapterWattsKey] as? Int
            if battery.pluggedIn { battery.chargerWattsNow = chargerWatts() }
            return battery
        }
        return nil
    }
}
