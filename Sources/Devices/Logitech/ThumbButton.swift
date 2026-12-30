/// Opens Mission Control with the button under the thumb rest, instead of its usual action.
struct ThumbButton: MouseFeature {
    private(set) var isOn: Bool
    private static let button: [UInt8] = [0x00, 0xC3]
    private var lookup = MouseLookup(0x1B04, tag: .thumbButton, statusTag: .thumbStatus)  // buttons that can be redirected
    private var held: Set<UInt8> = []

    init(isOn: Bool = true) { self.isOn = isOn }

    // MARK: Setting

    init(_ settings: Settings) { self.init(isOn: settings.thumbOn) }
    func save(in settings: Settings) { settings.thumbOn = isOn }

    var control: DeviceControl { DeviceControl(id: "thumb", title: "Thumb button", detail: "Opens Mission Control", kind: .switch(isOn)) }

    mutating func set(_ kind: DeviceControl.Kind) -> [Action] {
        if case .switch(let on) = kind { isOn = on }
        return []
    }

    // MARK: Mice

    var slots: Set<UInt8> { lookup.slots }

    mutating func use(slots: Set<UInt8>) -> [Action] {
        held.formIntersection(slots)
        return lookup.use(slots: slots)
    }

    func setUpAgain() -> [Action] { lookup.askAgain() }

    mutating func handle(_ message: HIDPP.Message) -> [Action] {
        switch lookup.handle(message) {
        case .nothing: return []
        case .askAgain(let questions): return questions
        case .found(let slot, let feature): return [redirect(slot, feature, toUs: true)]
        case .announcement(let report):
            guard report.function == 0 else { return [] }
            // Lists up to four redirected buttons being held, so a release is a list without ours.
            let values = report.values
            let isDown = stride(from: 0, to: min(values.count - 1, 8), by: 2).contains { Array(values[$0...$0 + 1]) == Self.button }
            if !isDown { held.remove(report.slot); return [] }
            return held.insert(report.slot).inserted ? [.showMissionControl] : []
        }
    }

    /// Gives the button its usual action back.
    func release() -> [Action] {
        lookup.found.sorted { $0.key < $1.key }.map { redirect($0.key, $0.value, toUs: false) }
    }

    /// Sends this button's presses to us instead of its usual action, or not. Forgotten when the mouse is switched off.
    private func redirect(_ slot: UInt8, _ feature: UInt8, toUs: Bool) -> Action {
        .send(HIDPP.change(slot, feature, .init(3, .thumbButton), Self.button + [toUs ? 0x03 : 0x02]))
    }
}
