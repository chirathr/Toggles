import Foundation

/// How fast data is moving, and how to show it.
struct NetworkReadings: Equatable {
    /// What one network connection has moved so far, from macOS.
    struct Counter: Equatable {
        var name: String  // such as en0
        var received: UInt64
        var sent: UInt64
    }

    var kind: String?  // such as Wi-Fi. Nil when there is no connection
    var linkSpeed: UInt64?  // bits per second
    var address: String?
    var download: Double?  // bytes per second
    var upload: Double?

    /// Nil across a change of connection, or if the counters started again.
    static func speeds(from old: Counter?, to new: Counter, seconds: Double) -> (download: Double, upload: Double)? {
        guard let old, old.name == new.name, seconds > 0, new.received >= old.received, new.sent >= old.sent else { return nil }
        return (Double(new.received - old.received) / seconds, Double(new.sent - old.sent) / seconds)
    }

    static func text(_ bytesPerSecond: Double?) -> String {
        guard let speed = bytesPerSecond else { return "–" }
        if speed < 999_500 { return String(format: "%.0f KB/s", speed / 1000) }
        let megabytes = speed / 1_000_000
        return String(format: megabytes < 9.95 ? "%.1f MB/s" : "%.0f MB/s", megabytes)
    }

    var linkText: String? {
        guard let linkSpeed, linkSpeed > 0 else { return nil }
        let megabits = Double(linkSpeed) / 1_000_000
        return megabits < 1000 ? String(format: "%.0f Mbps", megabits) : String(format: megabits.truncatingRemainder(dividingBy: 1000) == 0 ? "%.0f Gbps" : "%.1f Gbps", megabits / 1000)
    }
}
