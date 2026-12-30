// What a Sony INZONE headset says through its USB dongle, and how to ask. No system access here, so it can be tested.
//
// Message from the headset: [0x04, 0xFF, length, 0, 0x96, 0xC3, 0x14, subject, kind, id (2), values..., sum]
// Question to the headset:  [0x01, 0x00, 0xFC, 8, 0x96, 0xC3, 0x41, subject, 1 (only read), id (2), sum]
// It answers questions, and also announces every change by itself.

struct Headset: Equatable {
    private static let battery: UInt8 = 0x04, volume: UInt8 = 0x21
    private static let highestVolume = 30

    /// In steps: 100, 70, 50 or 20. Nil while unknown, which is common while charging.
    private(set) var percent: Int?
    private(set) var charging = false
    private(set) var connected = false
    private(set) var volumePercent: Int?

    /// What to ask next, or nil when all is known. One at a time, because a second question right after the first gets no
    /// answer. They only read: nothing here can change a setting.
    var nextQuestion: [UInt8]? {
        if !connected { return Self.question(Self.battery, id: 2) }
        return volumePercent == nil ? Self.question(Self.volume, id: 3) : nil
    }

    var detail: String {
        guard connected else { return "Off" }
        let parts = [charging ? "Charging" : nil, volumePercent.map { "Volume \($0)%" }].compactMap { $0 }
        return parts.isEmpty ? "Connected" : parts.joined(separator: "  ")
    }

    /// Takes in one whole message. Returns false if it was about something else.
    mutating func handle(_ message: [UInt8]) -> Bool {
        guard message.count >= 14, message[3...6].elementsEqual([0, 0x96, 0xC3, 0x14]), [0x10, 0x20, 0xA0].contains(message[8]) else { return false }
        let first = message[11], second = message[12]  // the sum comes after these
        switch message[7] {
        case Self.battery:
            connected = second != 0xFF
            charging = connected && first != 0
            percent = second <= 100 ? Int(second) : nil
        case Self.volume:
            volumePercent = second == 0xFF ? nil : min(Int(second) * 100 / Self.highestVolume, 100)
        default: return false
        }
        return true
    }

    private static func question(_ subject: UInt8, id: UInt8) -> [UInt8] {
        let body: [UInt8] = [0x96, 0xC3, 0x41, subject, 1, id, 0]
        return [0x01, 0x00, 0xFC, 8] + body + [body.reduce(0, &+)]
    }
}

/// Cuts what arrives on the serial port into whole messages, and skips anything damaged.
struct HeadsetStream {
    private var waiting: [UInt8] = []

    mutating func add(_ bytes: some Sequence<UInt8>) -> [[UInt8]] {
        waiting += bytes
        var messages: [[UInt8]] = [], at = 0
        while waiting.count - at >= 3 {
            guard waiting[at] == 0x04, waiting[at + 1] == 0xFF else { at += 1; continue }
            let end = at + 3 + Int(waiting[at + 2])
            guard end <= waiting.count else { break }
            let message = Array(waiting[at..<end])
            guard message.count > 4, message[3..<(message.count - 1)].reduce(0, &+) == message.last else { at += 1; continue }
            messages.append(message)
            at = end
        }
        waiting.removeFirst(at)
        return messages
    }
}
