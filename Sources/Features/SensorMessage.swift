import Foundation

/// A message to the Mac's sensor chip. Only questions can be built: there is deliberately no way to write.
enum SensorMessage {
    enum Question: UInt8 { case read = 5, describe = 9 }
    static let size = 80
    static let noSuchKey: UInt8 = 132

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
