import Foundation
import IOKit.ps
import notify

/// Part of macOS's IOKit, but not documented. Type 4 is accessories.
@_silgen_name("IOPSCopyPowerSourcesByType") private func copyPowerSources(ofType type: Int32) -> Unmanaged<CFTypeRef>?

@MainActor
protocol AccessorySource {
    func read() -> [Accessory]
    func watch(_ changed: @escaping @MainActor () -> Void)
    func stop()
}

/// Asks macOS for Bluetooth devices and their batteries.
@MainActor
final class AccessoryWatch: AccessorySource {
    private var tokens: [Int32] = []

    /// Calls back when an accessory connects, disconnects or its battery changes, until `stop`.
    func watch(_ changed: @escaping @MainActor () -> Void) {
        stop()
        for name in ["com.apple.system.accpowersources.attach", "com.apple.system.accpowersources.timeremaining"] {
            var token: Int32 = 0
            let result = notify_register_dispatch(name, &token, .main) { _ in MainActor.assumeIsolated { changed() } }
            if result == NOTIFY_STATUS_OK { tokens.append(token) }
        }
    }

    func stop() {
        tokens.forEach { notify_cancel($0) }
        tokens = []
    }

    func read() -> [Accessory] {
        guard let info = copyPowerSources(ofType: 4)?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return [] }
        return Accessory.list(from: sources.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] })
    }
}
