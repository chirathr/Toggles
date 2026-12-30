import Foundation

/// What the sensors said, and how to show it.
struct Readings: Equatable {
    var cpu: Double?      // hottest core, °C
    var watts: Double?    // the whole Mac
    var fans: [Double] = []
    var memoryUsed: Double?  // GB
    var memoryTotal = 0.0
    var battery: MacBattery?

    /// Leaves out sensors that are asleep or answer nonsense.
    static func hottest(_ temperatures: [Double]) -> Double? { temperatures.filter { $0 > 10 && $0 < 130 }.max() }

    var cpuText: String? { cpu.map { "\(Int($0.rounded()))°" } }
    /// For the panel.
    var wattsText: String? { saneWatts.map { String(format: $0 < 99.95 ? "%.1f W" : "%.0f W", $0) } }
    /// For the menu bar. Whole watts, because drawing it again for every 0.1 W was most of the work the app did.
    var wholeWattsText: String? { saneWatts.map { String(format: "%.0fW", $0) } }
    private var saneWatts: Double? { watts.flatMap { $0 >= 0 && $0 < 1000 ? $0 : nil } }
    /// The fastest one.
    var fansText: String? {
        guard let fastest = fans.filter({ (0..<20000).contains($0) }).max() else { return nil }
        return fastest < 1 ? "Off" : "\(Int(fastest.rounded())) rpm"
    }
    var memoryText: String? { memoryUsed.map { String(format: "%.0f/%.0f GB", $0, memoryTotal) } }
}

struct MacBattery: Hashable {
    var percent: Int
    var pluggedIn = false
    var charging = false
    var minutesLeft: Int?  // until empty, or until full while charging. nil while macOS is still working it out
    var health: Int?       // percent of the original capacity
    var cycles: Int?
    var chargerWatts: Int?      // the most it can give
    var chargerWattsNow: Double?  // what it is giving

    /// Decides the symbol on the battery.
    enum Source { case battery, charging, holding }
    var source: Source { charging ? .charging : pluggedIn ? .holding : .battery }

    var isLow: Bool { percent <= 20 && !charging }

    /// Like 3:05, when there is something to count down to.
    var time: String? {
        guard let minutesLeft, minutesLeft > 0, charging || !pluggedIn else { return nil }
        return String(format: "%d:%02d", minutesLeft / 60, minutesLeft % 60)
    }
    var state: String {
        if charging { return time.map { "Charging, full in \($0)" } ?? "Charging" }
        if pluggedIn { return percent >= 100 ? "Full" : "Holding at \(percent)%" }
        return time.map { "\($0) left" } ?? "On battery"
    }
    /// The state without the percentage.
    var shortState: String {
        switch source {
        case .charging: time.map { "\($0) to full" } ?? "Charging"
        case .holding: percent >= 100 ? "Full" : "Holding"
        case .battery: time.map { "\($0) left" } ?? "On battery"
        }
    }
    var charger: String? {
        guard pluggedIn else { return nil }
        switch (chargerWattsNow, chargerWatts) {
        case let (now?, most?): return String(format: "%.0f/%d W", max(now, 0), most)
        case let (now?, nil): return String(format: "%.0f W", max(now, 0))
        case let (nil, most?): return "\(most) W"
        default: return nil
        }
    }
}

func batterySymbol(percent: Int, charging: Bool) -> String {
    if charging { return "battery.100percent.bolt" }
    switch percent {
    case ...12: return "battery.0percent"
    case ...37: return "battery.25percent"
    case ...62: return "battery.50percent"
    case ...87: return "battery.75percent"
    default: return "battery.100percent"
    }
}
