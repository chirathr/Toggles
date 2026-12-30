import Foundation
import IOKit

/// Reads values from the Mac's sensor chip.
final class SensorChip {
    /// The cores of an M3 Pro: efficiency (Te) and performance (Tp). Apple doesn't document these. They were picked
    /// because they follow the load. On another chip they may be missing, and then no temperature is shown.
    static let cpuCores = ["Te05", "Te0H", "Te0S", "Tp05", "Tp0D", "Tp0L", "Tp0S", "Tp0V", "Tp0b", "Tp0h", "Tp0n", "Tp0v", "Tp0z", "Tp17", "Tp1F", "Tp1J", "Tp1R"]
    static let gpuCores = ["Tf14", "Tf18", "Tf19", "Tf1A", "Tf24", "Tf28", "Tf29"]

    private(set) var connection: io_connect_t = 0
    private var exists = false
    /// Codes from the last message: from macOS, and from the chip. 0 is success.
    private(set) var lastResult: (system: kern_return_t, chip: UInt8) = (0, 0)
    private var known: [String: (length: UInt32, type: String)?] = [:]

    init() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        exists = service != 0
        if exists { IOServiceOpen(service, mach_task_self_, 0, &connection); IOObjectRelease(service) }
    }

    deinit { if connection != 0 { IOServiceClose(connection) } }

    /// True only if the chip says that it has no such value, or there is no chip. False if it just didn't answer.
    func isMissing(_ key: String) -> Bool {
        guard exists else { return true }
        _ = info(key)
        return known[key].map { $0 == nil } ?? false
    }

    /// Whether Cool can be trusted here: there are fans, and this is a chip on which all the sensors that it follows are known.
    var canCool: Bool {
        !isMissing("FNum") && value("FNum") != 0 && !(Self.cpuCores + Self.gpuCores).contains(where: isMissing)
    }

    func value(_ key: String) -> Double? {
        guard let info = info(key) else { return nil }
        return send(SensorMessage.ask(.read, key: key, length: info.length)).flatMap { SensorMessage.value($0, type: info.type) }
    }

    func info(_ key: String) -> (length: UInt32, type: String)? {
        if let found = known[key] { return found }
        let info = send(SensorMessage.ask(.describe, key: key)).flatMap(SensorMessage.description)
        // Remember that a sensor is missing only if the chip says so. Any other failure may pass.
        if info != nil || (lastResult.system == 0 && lastResult.chip == SensorMessage.noSuchKey) { known[key] = .some(info) }
        return info
    }

    func send(_ message: [UInt8]) -> [UInt8]? {
        guard connection != 0 else { return nil }
        var reply = [UInt8](repeating: 0, count: SensorMessage.size), size = SensorMessage.size
        let result = IOConnectCallStructMethod(connection, 2, message, message.count, &reply, &size)
        lastResult = (result, reply[40])
        return result == kIOReturnSuccess ? reply : nil
    }
}
