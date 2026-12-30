// What to say to the mouse and how to read its replies. No system access here, so it can be tested on its own.
//
// Logitech "HID++" message: [0x11, slot, feature, function << 4 | our tag, up to 16 values].
// A slot is a mouse's position (1-6) on the receiver. The mouse's own announcements have tag 0.

enum Action: Equatable {
    case send([UInt8])
    case showMissionControl
}

struct ThumbButton {
    /// Slots with an MX Master. Mice in any other slot are never sent anything.
    private(set) var slots: Set<UInt8> = []

    private static let control: UInt16 = 0x00C3  // the button under the thumb rest
    private static let findButtons: UInt8 = 0x0B, findStatus: UInt8 = 0x0C  // tags, to tell the two replies apart

    // Feature numbers differ between mice, so each one is asked.
    private var buttons: [UInt8: UInt8] = [:]
    private var status: [UInt8: UInt8] = [:]
    private var held: Set<UInt8> = []

    /// Says which slots have an MX Master, and sets up the new ones.
    mutating func use(slots new: Set<UInt8>) -> [Action] {
        let added = new.subtracting(slots)
        slots = new
        buttons = buttons.filter { new.contains($0.key) }
        status = status.filter { new.contains($0.key) }
        held.formIntersection(new)
        return added.sorted().flatMap(setUp)
    }

    /// Sets every MX Master up again, such as after the Mac has slept.
    func setUpAgain() -> [Action] { slots.sorted().flatMap(setUp) }

    /// Asks a mouse where its button and connection features are. Its replies carry on from there.
    private func setUp(slot: UInt8) -> [Action] {
        [message(slot, 0, Self.findButtons, [0x1B, 0x04]), message(slot, 0, Self.findStatus, [0x1D, 0x4B])]
    }

    mutating func handle(_ report: [UInt8]) -> [Action] {
        guard report.count >= 7, slots.contains(report[1]) else { return [] }
        let slot = report[1], feature = report[2], call = report[3]

        if report[0] == 0x10, feature == 0x41 {  // receiver: a mouse connected (or, with bit 0x40, disconnected)
            return report[4] & 0x40 == 0 ? setUp(slot: slot) : []
        }
        guard report[0] == 0x11, feature != 0x8F, feature != 0xFF else { return [] }  // the last two are errors

        if feature == 0 {
            guard report[4] != 0 else { return [] }  // 0: this mouse doesn't have it
            if call == Self.findStatus { status[slot] = report[4] }
            guard call == Self.findButtons else { return [] }
            buttons[slot] = report[4]
            // Send this button's presses to us instead of its usual action. Forgotten when the mouse is switched off.
            return [message(slot, report[4], 0x3B, [UInt8(Self.control >> 8), UInt8(Self.control & 0xFF), 0x03])]
        }
        guard call & 0x0F == 0 else { return [] }  // a reply to some other program

        if feature == buttons[slot] {
            guard call == 0 else { return [] }
            // Lists every redirected button being held, so a release is a list without ours.
            let isDown = stride(from: 4, to: min(report.count - 1, 12), by: 2)
                .contains { UInt16(report[$0]) << 8 | UInt16(report[$0 + 1]) == Self.control }
            if !isDown { held.remove(slot); return [] }
            return held.insert(slot).inserted ? [.showMissionControl] : []
        }
        // The mouse restarted, or spoke for the first time since we started: set it up (again).
        if feature == status[slot] || buttons[slot] == nil { return setUp(slot: slot) }
        return []
    }

    /// Gives the button its usual action back.
    func release() -> [Action] {
        buttons.sorted { $0.key < $1.key }.map { message($0.key, $0.value, 0x3B, [UInt8(Self.control >> 8), UInt8(Self.control & 0xFF), 0x02]) }
    }

    private func message(_ slot: UInt8, _ feature: UInt8, _ call: UInt8, _ values: [UInt8]) -> Action {
        let start = [0x11, slot, feature, call] + values
        return .send(start + [UInt8](repeating: 0, count: 20 - start.count))
    }
}
