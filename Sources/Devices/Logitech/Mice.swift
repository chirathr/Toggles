// Keeps track of the mice on a Logitech Bolt receiver: name, battery and whether each is reachable.
// No system access here, so it can be tested on its own. Every request only reads, with `HIDPP.ask`. Nothing on the mouse is
// changed: only a `MouseFeature` may do that.

struct Mouse: Equatable {
    let slot: UInt8
    var name: String?
    var percent: Int?
    var charging = false
    var connected = false
    /// False from when something connects, or the receiver is unplugged, until it has said its name, since it may be a different mouse.
    fileprivate(set) var nameIsCurrent = false

    // Feature numbers differ between mice, so each one is asked.
    fileprivate var nameFeature: UInt8?
    fileprivate var batteryFeature: UInt8?
    fileprivate var nameLength = 0
    fileprivate var nameParts: [Int: [UInt8]] = [:]

    /// Says which mouse it is, so use only this to decide what may be changed.
    var currentName: String? { nameIsCurrent ? name : nil }
    init(slot: UInt8) { self.slot = slot }

    /// The next mouse in this slot may be a different one, so it has to be asked everything again. What the panel shows stays until then.
    fileprivate mutating func forgetWhichItIs() {
        nameIsCurrent = false
        (nameFeature, batteryFeature) = (nil, nil)
        (nameLength, nameParts) = (0, [:])
    }
}

struct Mice: Equatable {
    typealias Message = HIDPP.Message
    static let slots: ClosedRange<UInt8> = 1...6
    private static let askLength = HIDPP.Call(0, .nameLength), askBattery = HIDPP.Call(1, .battery)
    private static let askNamePart = [HIDPP.Tag.namePart1, .namePart2, .namePart3].map { HIDPP.Call(1, $0) }  // 16 letters each

    private var bySlot: [UInt8: Mouse] = [:]

    /// Mice that have told us their name.
    var known: [Mouse] { bySlot.values.filter { $0.name != nil }.sorted { $0.slot < $1.slot } }

    /// What to send to get up-to-date information about one slot.
    func refresh(slot: UInt8) -> [Message] {
        if let mouse = bySlot[slot], mouse.nameIsCurrent, let battery = mouse.batteryFeature {
            return [HIDPP.ask(slot, battery, Self.askBattery)]
        }
        return askEverything(slot)
    }

    private func askEverything(_ slot: UInt8) -> [Message] {
        [HIDPP.find(0x0005, on: slot, .findName), HIDPP.find(0x1004, on: slot, .findBattery)]
    }

    /// The receiver was unplugged. The next one may be another, with other mice.
    mutating func disconnectAll() {
        for slot in bySlot.keys {
            bySlot[slot]?.connected = false
            bySlot[slot]?.forgetWhichItIs()
        }
    }

    /// Takes in a message from the receiver and returns what to send next.
    mutating func handle(_ message: Message) -> [Message] {
        guard let report = HIDPP.Report(message), Self.slots.contains(report.slot) else { return [] }
        let slot = report.slot, feature = report.feature, values = report.values

        if report.isFromReceiver {
            let isConnection = feature == 0x41
            if isConnection, values[0] & 0x40 == 0 {  // connected, perhaps a different mouse: ask everything again
                bySlot[slot]?.forgetWhichItIs()
                return refresh(slot: slot)
            }
            let isUnreachable = report.refusal.map { [0x04, 0x08, 0x09].contains($0.reason) } ?? false
            if isConnection || isUnreachable { bySlot[slot]?.connected = false }
            return []
        }
        guard report.isFromMouse else { return [] }

        var mouse = bySlot[slot] ?? Mouse(slot: slot)
        defer { bySlot[slot] = mouse }
        let isNew = !mouse.connected || !mouse.nameIsCurrent
        mouse.connected = true

        if feature == 0 {
            if let name = report.found(.findName), name != 0 {
                mouse.nameFeature = name
                return [HIDPP.ask(slot, name, Self.askLength)]
            }
            if let battery = report.found(.findBattery), battery != 0 {
                mouse.batteryFeature = battery
                return [HIDPP.ask(slot, battery, Self.askBattery)]
            }
            return []
        }
        if feature == mouse.nameFeature, report.call == Self.askLength {
            mouse.nameLength = min(Int(values[0]), 48)
            mouse.nameParts = [:]
            return stride(from: 0, to: mouse.nameLength, by: 16).map { HIDPP.ask(slot, feature, Self.askNamePart[$0 / 16], [UInt8($0)]) }
        }
        if feature == mouse.nameFeature, let part = Self.askNamePart.firstIndex(of: report.call) {
            mouse.nameParts[part] = values
            let letters = mouse.nameParts.sorted { $0.key < $1.key }.flatMap(\.value)
            if letters.count >= mouse.nameLength {
                mouse.name = Self.tidy(letters.prefix(mouse.nameLength))
                mouse.nameIsCurrent = mouse.name != nil
            }
            return []
        }
        if feature == mouse.batteryFeature, report.call == Self.askBattery || report.isAnnouncement && report.function == 0 {
            mouse.percent = (1...100).contains(values[0]) ? Int(values[0]) : nil
            mouse.charging = (1...3).contains(values[2])
            return []
        }
        // The mouse woke up, spoke for the first time, or never got to say its name: ask everything.
        return report.isAnnouncement && isNew ? askEverything(slot) : []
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
}
