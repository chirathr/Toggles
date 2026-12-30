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
    var wattsText: String? {
        watts.flatMap { $0 >= 0 && $0 < 1000 ? ($0 < 99.95 ? String(format: "%.1fW", $0) : "\(Int($0.rounded()))W") : nil }
    }
    var fansText: String? {
        if fans.isEmpty { return nil }
        if fans.allSatisfy({ $0 < 1 }) { return "Off" }
        return fans.map { "\(Int($0.rounded()))" }.joined(separator: " · ") + " rpm"
    }
    var memoryText: String? { memoryUsed.map { String(format: "%.1f of %.0f GB", $0, memoryTotal) } }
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
    /// For the tooltip, because it hardly ever changes.
    var wear: String {
        [health.map { "Battery health \($0)%" }, cycles.map { "\($0) charge cycles" }].compactMap { $0 }.joined(separator: "\n")
    }
    var charger: String? {
        guard pluggedIn else { return nil }
        switch (chargerWattsNow, chargerWatts) {
        case let (now?, most?): return String(format: "%.1f of %d W", max(now, 0), most)
        case let (now?, nil): return String(format: "%.1f W", max(now, 0))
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

/// A message to the Mac's sensor chip. Only questions can be built: there is deliberately no way to write.
enum SensorMessage {
    enum Question: UInt8 { case read = 5, describe = 9 }
    static let size = 80

    static func ask(_ question: Question, key: String, length: UInt32 = 0) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: size)
        let code = key.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        withUnsafeBytes(of: code.littleEndian) { bytes.replaceSubrange(0..<4, with: $0) }
        withUnsafeBytes(of: length.littleEndian) { bytes.replaceSubrange(28..<32, with: $0) }
        bytes[42] = question.rawValue
        return bytes
    }

    static func succeeded(_ reply: [UInt8]) -> Bool { reply.count == size && reply[40] == 0 }

    /// The length and type of a value, from the reply to `describe`.
    static func description(_ reply: [UInt8]) -> (length: UInt32, type: String)? {
        guard succeeded(reply) else { return nil }
        let length = reply[28..<32].reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        guard (1...32).contains(length) else { return nil }
        return (length, String(decoding: reply[32..<36].reversed(), as: UTF8.self))
    }

    static func value(_ reply: [UInt8], type: String) -> Double? {
        guard succeeded(reply) else { return nil }
        let bits = reply[48..<52].reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        switch type {
        case "flt ": let number = Double(Float(bitPattern: bits)); return number.isFinite ? number : nil
        case "ui8 ": return Double(reply[48])
        case "ui16": return Double(bits & 0xFFFF)
        default: return nil
        }
    }
}
