/// Something that Toggles changes on Logitech mice, such as what the thumb button does. MouseModel.swift says which mice have it.
///
/// A plain value without system access, which can be tested on its own: it says what to do, and `LogitechDriver` does it.
/// Only features may change a mouse, with `HIDPP.change`.
protocol MouseFeature {
    init(_ settings: Settings)
    func save(in settings: Settings)

    /// While it is off, it is told nothing and sends nothing, and Bluetooth isn't used for it.
    var isOn: Bool { get }
    /// What the panel shows. Its id must be different from those of other features.
    var control: DeviceControl { get }
    /// The user has changed `control`. Returns what to do if it is on now. Turning it off is `release`.
    mutating func set(_ kind: DeviceControl.Kind) -> [Action]

    /// The mice it is used on.
    var slots: Set<UInt8> { get }
    /// Says which mice those are from now on. Sets up the new ones, and forgets those that aren't there any more.
    mutating func use(slots: Set<UInt8>) -> [Action]
    /// Sets up all of them again, such as after the Mac has slept.
    func setUpAgain() -> [Action]
    /// Takes in everything that the mice say, also what is meant for others.
    mutating func handle(_ message: HIDPP.Message) -> [Action]
    /// Puts back everything it has changed. It is being turned off, or Toggles quits.
    func release() -> [Action]
}

/// What a feature wants done.
enum Action: Equatable {
    case send(HIDPP.Message)
    case showMissionControl
}

/// Finds out where each mouse has what a feature needs, and notices when a mouse has to be set up again. Only asks.
/// The same for every feature, so each has one of these.
struct MouseLookup {
    enum News {
        case nothing
        /// The mouse can be set up now.
        case found(slot: UInt8, feature: UInt8)
        case askAgain([Action])
        /// Something happened that the feature is about.
        case announcement(HIDPP.Report)
    }

    /// Mice in any other slot are never sent anything.
    private(set) var slots: Set<UInt8> = []
    /// Feature numbers differ between mice, so each one is asked.
    private(set) var found: [UInt8: UInt8] = [:]
    private var status: [UInt8: UInt8] = [:]

    private let feature: UInt16
    private let tag: HIDPP.Tag, statusTag: HIDPP.Tag

    /// The tags tell the two replies apart, and must be used nowhere else.
    init(_ feature: UInt16, tag: HIDPP.Tag, statusTag: HIDPP.Tag) {
        (self.feature, self.tag, self.statusTag) = (feature, tag, statusTag)
    }

    mutating func use(slots new: Set<UInt8>) -> [Action] {
        let added = new.subtracting(slots)
        slots = new
        found = found.filter { new.contains($0.key) }
        status = status.filter { new.contains($0.key) }
        return added.sorted().flatMap(ask)
    }

    func askAgain() -> [Action] { slots.sorted().flatMap(ask) }

    /// Asks a mouse where its feature is, and the one that says when it has connected.
    private func ask(slot: UInt8) -> [Action] {
        [.send(HIDPP.find(feature, on: slot, tag)), .send(HIDPP.find(0x1D4B, on: slot, statusTag))]
    }

    /// A mouse that reconnects to the receiver leaves `slots` until it has said its name again, and is then set up as a new one.
    mutating func handle(_ message: HIDPP.Message) -> News {
        guard let report = HIDPP.Report(message), slots.contains(report.slot), report.isFromMouse else { return .nothing }
        let slot = report.slot

        if report.feature == 0 {
            if let number = report.found(statusTag), number != 0 { status[slot] = number }
            guard let number = report.found(tag), number != 0 else { return .nothing }  // 0: this mouse doesn't have it
            found[slot] = number
            return .found(slot: slot, feature: number)
        }
        guard report.isAnnouncement else { return .nothing }  // a reply, perhaps to some other program
        if report.feature == found[slot] { return .announcement(report) }
        // The mouse restarted, or spoke for the first time since we started: set it up (again).
        if report.feature == status[slot] || found[slot] == nil { return .askAgain(ask(slot: slot)) }
        return .nothing
    }
}
