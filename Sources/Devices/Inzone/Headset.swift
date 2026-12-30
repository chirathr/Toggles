// What a Sony INZONE headset says through its USB dongle, and how to ask. No system access here, so it can be tested.
//
// Message to us: [0x04, 0xFF, length, 0, 0x96, 0xC3, from, subject, kind, id (2), values..., sum]
// Question:      [0x01, 0x00, 0xFC, 8, 0x96, 0xC3, to, subject, 1 (only read), id (2), sum]
// The headset announces every change by itself. Once it is off it says nothing, but the dongle knows that it has gone.

struct Headset: Equatable {
    private static let link: UInt8 = 0x01, battery: UInt8 = 0x04, volume: UInt8 = 0x21
    private static let fromHeadset: UInt8 = 0x14, fromDongle: UInt8 = 0x12
    private static let highestVolume = 30

    private(set) var connected = false
    /// In steps: 100, 70, 50 or 20. Nil while unknown, which is common while charging.
    private(set) var percent: Int?
    private(set) var charging = false
    private(set) var volumePercent: Int?
    private var saidBattery = false

    var isComplete: Bool { connected && saidBattery && volumePercent != nil }

    /// What to ask next: first what is missing, and then whether the headset is still there. One at a time, because a second
    /// question right after the first gets no answer. They only read: nothing here can change a setting.
    var nextQuestion: [UInt8] {
        if connected, !saidBattery { return Self.question(Self.battery, to: 0x41) }
        if connected, volumePercent == nil { return Self.question(Self.volume, to: 0x41) }
        return Self.question(Self.link, to: 0x21)
    }

    var detail: String? {
        let parts = [charging ? "Charging" : nil, volumePercent.map { "Volume \($0)%" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "  ")
    }

    /// Takes in one whole message. Returns false if it was about something else.
    mutating func handle(_ message: [UInt8]) -> Bool {
        guard message.count >= 13, message[3...5].elementsEqual([0, 0x96, 0xC3]), [0x10, 0x20, 0xA0].contains(message[8]) else { return false }
        let values = message[11..<(message.count - 1)]
        switch (message[6], message[7]) {
        case (Self.fromDongle, Self.link):
            if values[11] == 0 { self = Headset() } else { connected = true }
        case (Self.fromHeadset, Self.battery) where values.count >= 2:
            guard values[12] != 0xFF else { self = Headset(); break }  // off
            connected = true
            saidBattery = true
            charging = values[11] != 0
            percent = values[12] <= 100 ? Int(values[12]) : nil
        case (Self.fromHeadset, Self.volume) where values.count >= 2:
            volumePercent = values[12] == 0xFF ? nil : min(Int(values[12]) * 100 / Self.highestVolume, 100)
        default: return false
        }
        return true
    }

    /// The 1 after the subject means that it only reads. It is the only kind of message there is, and it can't be chosen from outside.
    private static func question(_ subject: UInt8, to address: UInt8) -> [UInt8] {
        let body: [UInt8] = [0x96, 0xC3, address, subject, 1, 2, 0]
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
