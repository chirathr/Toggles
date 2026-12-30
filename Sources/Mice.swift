// Keeps track of the mice on a Logitech Bolt receiver: name, battery and whether each is reachable.
// No system access here, so it can be tested on its own. Every request only reads; nothing on the mouse is changed.
//
// Logitech "HID++" message: [0x11, slot, feature, function << 4 | our tag, up to 16 values].
// The mouse's own announcements have tag 0. Button.swift uses other tags, so replies don't get mixed up.

struct Mouse: Equatable, Identifiable {
    let slot: UInt8
    var name: String?
    var percent: Int?
    var charging = false
    var connected = false
    /// False from when something connects until it has said its name, since it may be a different mouse.
    fileprivate(set) var nameIsCurrent = false

    // Feature numbers differ between mice, so each one is asked.
    fileprivate var nameFeature: UInt8?
    fileprivate var batteryFeature: UInt8?
    fileprivate var nameLength = 0
    fileprivate var nameParts: [Int: [UInt8]] = [:]

    var id: UInt8 { slot }
    /// Only the MX Master has one. Its button is the only one that is ever changed.
    var hasThumbButton: Bool { nameIsCurrent && name?.hasPrefix("MX Master") == true }
    init(slot: UInt8) { self.slot = slot }
}

struct Mice: Equatable {
    typealias Message = [UInt8]
    static let slots: ClosedRange<UInt8> = 1...6
    private static let findName: UInt8 = 0x01, findBattery: UInt8 = 0x02, askLength: UInt8 = 0x03
    private static let askBattery: UInt8 = 0x14, askNamePart: UInt8 = 0x15  // 0x15, 0x16, 0x17: 16 letters each

    private var bySlot: [UInt8: Mouse] = [:]

    /// Mice that have told us their name.
    var known: [Mouse] { bySlot.values.filter { $0.name != nil }.sorted { $0.slot < $1.slot } }

    var thumbButtonSlots: Set<UInt8> { Set(bySlot.values.filter(\.hasThumbButton).map(\.slot)) }

    /// What to send to get up-to-date information about one slot.
    func refresh(slot: UInt8) -> [Message] {
        if let mouse = bySlot[slot], mouse.nameIsCurrent, let battery = mouse.batteryFeature {
            return [message(slot, battery, Self.askBattery)]
        }
        return askEverything(slot)
    }

    private func askEverything(_ slot: UInt8) -> [Message] {
        [message(slot, 0, Self.findName, [0x00, 0x05]), message(slot, 0, Self.findBattery, [0x10, 0x04])]
    }

    mutating func disconnectAll() {
        for slot in bySlot.keys { bySlot[slot]?.connected = false }
    }

    /// Takes in a message from the receiver and returns what to send next.
    mutating func handle(_ report: [UInt8]) -> [Message] {
        guard report.count >= 7, Self.slots.contains(report[1]) else { return [] }
        let slot = report[1], feature = report[2], call = report[3], value = report[4]

        if report[0] == 0x10 {  // from the receiver itself
            if feature == 0x41, value & 0x40 == 0 {  // connected, perhaps a different mouse: ask everything again
                bySlot[slot]?.nameIsCurrent = false
                bySlot[slot]?.nameFeature = nil
                bySlot[slot]?.batteryFeature = nil
                return refresh(slot: slot)
            }
            let unreachable = feature == 0x8F && [0x04, 0x08, 0x09].contains(report[5])
            if feature == 0x41 || unreachable { bySlot[slot]?.connected = false }
            return []
        }
        guard report[0] == 0x11, feature != 0x8F, feature != 0xFF else { return [] }  // the last two are errors

        var mouse = bySlot[slot] ?? Mouse(slot: slot)
        defer { bySlot[slot] = mouse }
        let isNew = !mouse.connected || !mouse.nameIsCurrent
        mouse.connected = true

        switch (feature, call) {
        case (0, Self.findName) where value != 0:
            mouse.nameFeature = value
            return [message(slot, value, Self.askLength)]
        case (0, Self.findBattery) where value != 0:
            mouse.batteryFeature = value
            return [message(slot, value, Self.askBattery)]
        case (0, _):
            return []
        case (mouse.nameFeature, Self.askLength):
            mouse.nameLength = min(Int(value), 48)
            mouse.nameParts = [:]
            return stride(from: 0, to: mouse.nameLength, by: 16).map {
                message(slot, feature, Self.askNamePart + UInt8($0 / 16), [UInt8($0)])
            }
        case (mouse.nameFeature, Self.askNamePart...(Self.askNamePart + 2)):
            mouse.nameParts[Int(call - Self.askNamePart)] = Array(report[4...])
            let letters = mouse.nameParts.sorted { $0.key < $1.key }.flatMap(\.value)
            if letters.count >= mouse.nameLength {
                mouse.name = Self.tidy(letters.prefix(mouse.nameLength))
                mouse.nameIsCurrent = mouse.name != nil
            }
            return []
        case (mouse.batteryFeature, Self.askBattery), (mouse.batteryFeature, 0x00):
            mouse.percent = (1...100).contains(value) ? Int(value) : nil
            mouse.charging = (1...3).contains(report[6])
            return []
        default:
            // The mouse woke up, spoke for the first time, or never got to say its name: ask everything.
            return call & 0x0F == 0 && isNew ? askEverything(slot) : []
        }
    }

    /// Plain characters only, and "LIFT VERTICAL MOUSE" becomes "Lift Vertical".
    private static func tidy(_ letters: ArraySlice<UInt8>) -> String? {
        let text = String(decoding: letters.filter { (0x20...0x7E).contains($0) }, as: UTF8.self)
        guard text.contains(where: { $0 != " " }) else { return nil }
        var words = text.split(separator: " ").map(String.init)
        if words.count > 1, words.last?.lowercased() == "mouse" { words.removeLast() }
        if text == text.uppercased() { words = words.map { $0.prefix(1) + $0.dropFirst().lowercased() } }
        return words.joined(separator: " ")
    }

    private func message(_ slot: UInt8, _ feature: UInt8, _ call: UInt8, _ values: [UInt8] = []) -> Message {
        let start = [0x11, slot, feature, call] + values
        return start + [UInt8](repeating: 0, count: 20 - start.count)
    }
}
