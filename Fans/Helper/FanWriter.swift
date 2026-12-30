import Foundation
import os

/// The real sensor chip. Only administrators can write to it.
final class FanWriter: FanChip {
    private let chip = SensorChip()
    private let log = Logger(subsystem: "local.toggles.fans", category: "fans")
    /// Newer chips spell this key in lower case. The chip object remembers the answer.
    private var manualKey: String { chip.info("F0md") != nil ? "md" : "Md" }

    func value(_ key: String) -> Double? { chip.value(key) }
    func isMissing(_ key: String) -> Bool { chip.isMissing(key) }
    func manualMode(_ fan: Int) -> Double? { chip.value("F\(fan)\(manualKey)") }
    func note(_ text: String) { log.notice("\(text, privacy: .public)") }
    var lastAnswer: String { String(format: "macOS 0x%08x, chip 0x%02x", UInt32(bitPattern: chip.lastResult.system), chip.lastResult.chip) }
    func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    func write(_ setting: FanSetting, _ value: Double) -> Bool {
        let key = switch setting {
        case .unlock: "Ftst"
        case .manual(let fan): "F\(fan)\(manualKey)"
        case .speed(let fan): "F\(fan)Tg"
        }
        guard let info = chip.info(key), let message = Self.message(key, value, info.length, info.type) else { return false }
        return chip.send(message).map(SensorMessage.succeeded) ?? false
    }

    static func message(_ key: String, _ value: Double, _ length: UInt32, _ type: String) -> [UInt8]? {
        var message = SensorMessage.ask(.read, key: key, length: length)
        message[42] = 6  // write
        switch type {
        case "ui8 " where length == 1 && (0...1).contains(value): message[48] = UInt8(value)
        case "flt " where length == 4 && (0...12000).contains(value):
            withUnsafeBytes(of: Float(value).bitPattern.littleEndian) { message.replaceSubrange(48..<52, with: $0) }
        default: return nil
        }
        return message
    }
}
