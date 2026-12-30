import AppKit
import Observation
import SystemConfiguration

/// Reads the Mac's own network counters and address, once a second while its section is open. It sends nothing.
@MainActor @Observable
final class NetworkWatch: Feature {
    private(set) var readings = NetworkReadings()

    private let timers: Timers
    private var timer: Timer?
    private var kind: (name: String, label: String)?
    private var last: (counter: NetworkReadings.Counter, time: TimeInterval)?

    init(timers: Timers = Timers()) { self.timers = timers }

    func visibilityChanged(from old: Visibility, to now: Visibility) {
        if now.shows(.network) { startReading() } else { stopReading() }
    }

    private func startReading() {
        guard timer == nil else { return }
        refresh()
        timer = timers.every(1, tolerance: 0.1) { [weak self] in self?.refresh() }
    }

    private func stopReading() {
        guard timer != nil else { return }
        timer?.invalidate()
        timer = nil
        last = nil
        kind = nil
        readings = NetworkReadings()
    }

    /// Toggles has no network access, so the browser asks instead.
    func showPublicAddress() { NSWorkspace.shared.open(URL(string: "https://icanhazip.com")!) }

    private func refresh() {
        var now = NetworkReadings()
        if let name = Self.primaryInterface(), let (counter, speed) = Self.counter(of: name) {
            if kind?.name != name { kind = (name, Self.kind(of: name)) }  // slow to find out, and it doesn't change
            now.kind = kind?.label
            now.linkSpeed = speed
            now.address = Self.address(of: name)
            let time = ProcessInfo.processInfo.systemUptime
            if let speeds = NetworkReadings.speeds(from: last?.counter, to: counter, seconds: time - (last?.time ?? time)) {
                (now.download, now.upload) = speeds
            }
            last = (counter, time)
        } else {
            last = nil
        }
        if now != readings { readings = now }
    }

    /// The connection that internet traffic uses.
    private static func primaryInterface() -> String? {
        for key in ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6"] {
            if let state = SCDynamicStoreCopyValue(nil, key as CFString) as? [String: Any], let name = state["PrimaryInterface"] as? String { return name }
        }
        return nil
    }

    private static func kind(of name: String) -> String {
        let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        if let known = all.first(where: { SCNetworkInterfaceGetBSDName($0) as String? == name }), let label = SCNetworkInterfaceGetLocalizedDisplayName(known) as String? { return label }
        return name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("ppp") ? "VPN" : name
    }

    private static func counter(of name: String) -> (NetworkReadings.Counter, UInt64)? {
        let index = if_nametoindex(name)
        var request = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, Int32(index)], size = 0
        guard index > 0, sysctl(&request, 6, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&request, 6, &buffer, &size, nil, 0) == 0 else { return nil }
        return buffer.withUnsafeBytes { bytes in
            var at = 0
            while at + MemoryLayout<if_msghdr>.size <= size {
                let header = bytes.loadUnaligned(fromByteOffset: at, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { return nil }
                if Int32(header.ifm_type) == RTM_IFINFO2, at + MemoryLayout<if_msghdr2>.size <= size {
                    let data = bytes.loadUnaligned(fromByteOffset: at, as: if_msghdr2.self).ifm_data
                    return (NetworkReadings.Counter(name: name, received: data.ifi_ibytes, sent: data.ifi_obytes), data.ifi_baudrate)
                }
                at += Int(header.ifm_msglen)
            }
            return nil
        }
    }

    private static func address(of name: String) -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var next = list, found: String?
        while let entry = next?.pointee {
            next = entry.ifa_next
            guard let address = entry.ifa_addr, String(cString: entry.ifa_name) == name, [AF_INET, AF_INET6].contains(Int32(address.pointee.sa_family)) else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            if Int32(address.pointee.sa_family) == AF_INET { return String(cString: text) }
            let six = String(cString: text)
            if found == nil, !six.hasPrefix("fe80") { found = six }
        }
        return found
    }
}
