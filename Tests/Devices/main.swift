// Checks how the devices of all drivers become one list, and when each driver works. With made-up devices and pretend hardware.
import Observation

final class Flag: @unchecked Sendable { var isUp = false }  // everything here is on the main thread

/// Whether `change` announces something that `read` used, so that it would be drawn again.
@MainActor func announces(_ read: () -> Any, _ change: () -> Void) -> Bool {
    let flag = Flag()
    withObservationTracking({ _ = read() }, onChange: { flag.isUp = true })
    change()
    return flag.isUp
}

func device(_ id: String, _ name: String, _ percent: Int? = nil, charging: Bool = false, current: Bool = true, reachable: Bool = true, number: Int? = nil,
            controls: [DeviceControl] = [], problem: Device.Problem? = nil, isAddition: Bool = false) -> Device {
    Device(id: id, symbol: "star", name: name, battery: .init(percent: percent, charging: charging, isAlwaysCurrent: current), isReachable: reachable,
           controls: controls, problem: problem, product: number.map { .init(maker: 1, number: $0) }, isAddition: isAddition)
}
func control(_ id: String, _ isOn: Bool = false) -> DeviceControl { DeviceControl(id: id, title: id, kind: .switch(isOn)) }

/// A second feature for a mouse, which doesn't exist. Off means the mouse's own speed.
struct MadeUpSpeed: MouseFeature {
    nonisolated(unsafe) static var saved = 1
    /// Said whenever the mice are set up again.
    nonisolated(unsafe) static var mistake: [Action] = []
    private var speed: Int
    private var lookup = MouseLookup(0xFFF0, tag: .freeE, statusTag: .freeF)

    init(_ settings: Settings) { speed = Self.saved }
    func save(in settings: Settings) { Self.saved = speed }
    var isOn: Bool { speed > 0 }
    var control: DeviceControl { DeviceControl(id: "speed", title: "Made-up speed", kind: .choice(speed, of: ["Off", "Slow", "Fast"])) }
    mutating func set(_ kind: DeviceControl.Kind) -> [Action] {
        if case .choice(let new, _) = kind { speed = new }
        return change(to: speed)
    }
    var slots: Set<UInt8> { lookup.slots }
    mutating func use(slots: Set<UInt8>) -> [Action] { lookup.use(slots: slots) }
    func setUpAgain() -> [Action] { lookup.askAgain() + Self.mistake }
    mutating func handle(_ message: HIDPP.Message) -> [Action] {
        switch lookup.handle(message) {
        case .found(let slot, let feature): [.send(HIDPP.change(slot, feature, .init(2, .freeE), [UInt8(speed)]))]
        case .askAgain(let questions): questions
        case .announcement, .nothing: []
        }
    }
    func release() -> [Action] { change(to: 0) }
    private func change(to speed: Int) -> [Action] {
        lookup.found.sorted { $0.key < $1.key }.map { .send(HIDPP.change($0.key, $0.value, .init(2, .freeE), [UInt8(speed)])) }
    }
}

/// A mouse that has everything, whatever it is called. Answers what `sent` has, latest first, until there is nothing left to answer.
/// Returns what would have changed it, in the order it was sent: slot, feature, function and tag, and three values.
@MainActor func answer(_ sent: () -> [[UInt8]], as names: [UInt8: String], _ hear: ([UInt8]) -> Void) -> [[UInt8]] {
    var done = 0, changes: [[UInt8]] = []
    while done < sent().count {
        let new = sent()[done...]
        done = sent().count
        for message in new where message[2] == 9 || message[2] == 10 { changes.append(Array(message[1...6])) }
        for message in new.reversed() {
            guard let name = names[message[1]].map({ Array($0.utf8) }) else { continue }
            let reply: [UInt8] = switch (message[2], message[3] >> 4) {
            case (0, _): [[0x0005: 3, 0x1004: 8, 0x1B04: 9, 0xFFF0: 10, 0x1D4B: 4][Int(message[4]) << 8 | Int(message[5])] ?? 0]
            case (3, 0): [UInt8(name.count)]
            case (3, 1): Array(name.dropFirst(Int(message[4])).prefix(16))
            default: Array(message[4...])
            }
            hear(message[0...3] + reply + [UInt8](repeating: 0, count: 16 - reply.count))
        }
    }
    return changes
}

MainActor.assumeIsolated {
    // MARK: One list
    do {
        let first = MadeUpDriver(device("a", "A"), device("b", "B")), second = MadeUpDriver(MadeUpDriver.lamp), center = DeviceCenter(drivers: [first, second])
        check(center.devices == first.devices + second.devices, "the drivers' devices, in the order of the drivers")
        check(DeviceCenter(drivers: []).devices.isEmpty, "or none")

        center.start()
        center.visibilityChanged(from: Visibility(), to: Visibility(panelOpen: true, open: [.devices]))
        center.secondPassed()
        center.macWoke()
        center.appQuits()
        check([first, second].allSatisfy { $0.news() == ["start", "seen", "second", "woke", "quit"] }, "every driver is told what happens")

        let changed = [DeviceControl.Kind.switch(false), .choice(2, of: ["Cold", "Warm", "Like the sky outside"]), .slider(41, in: 0...100)]
        for (index, kind) in changed.enumerated() {
            var control = center.devices[2].controls[index]
            control.kind = kind
            center.set(control, of: center.devices[2])
            check(second.news() == ["\(control.id) of lamp"] && first.news().isEmpty, "\(control.id): the change reaches the right driver, and only that")
            center.set(control, of: center.devices[2])
            check(second.news().isEmpty, "\(control.id): the same value again doesn't")
        }
        check(center.devices[2].controls.map(\.kind) == changed, "all three have their new value")
        center.solveProblem(of: center.devices[2])
        check(second.news() == ["solve lamp"] && first.news().isEmpty, "so does the problem's button")
        let gone = center.devices[2]
        second.devices = []
        center.set(control("motion"), of: gone)
        center.solveProblem(of: gone)
        check(second.news().isEmpty && center.devices == first.devices, "a device that has gone takes no changes")
    }

    // MARK: The same device from two drivers
    do {
        let problem = Device.Problem(text: "Oh no", button: "Help", summary: "Broken")
        let macOS = MadeUpDriver(device("m1", "Mouse One Pro", 50, number: 7, controls: [control("own")]), device("m2", "Mouse Two", 60, number: 8))
        let maker = MadeUpDriver(device("extra", "Mouse", number: 7, controls: [control("button")], problem: problem, isAddition: true))
        let center = DeviceCenter(drivers: [maker, macOS])
        check(center.devices.map(\.name) == ["Mouse One Pro", "Mouse Two"] && center.devices[0].battery.percent == 50, "it is listed once, where its battery is known")
        check(center.devices[0].controls.map(\.id) == ["own", "button"] && center.devices[0].problem == problem, "with the controls and the problem of both")
        check(center.devices[1] == macOS.devices[1], "and another model with a similar name gets nothing, because its number is different")
        center.set(control("button", true), of: center.devices[0])
        center.solveProblem(of: center.devices[0])
        check(maker.news() == ["button of extra", "solve extra"] && macOS.news().isEmpty, "changes go to the driver that added the control")
        center.set(control("own", true), of: center.devices[0])
        check(maker.news().isEmpty && macOS.news() == ["own of m1"], "or to the other one")

        macOS.devices = [device("m1", "MOUSE ONE"), device("k", "Keyboard")]
        check(center.devices.map(\.controls.count) == [1, 0], "without numbers, the names have to start the same")
        macOS.devices = []
        check(center.devices.isEmpty && center.alert == .problem("Broken"), "an addition isn't listed by itself, but its problem counts")
        maker.devices.append(device("own", "Mouse"))
        check(center.devices.map(\.controls.count) == [0], "and isn't added to another device of the same driver")
    }
    do {
        let receiver = MadeUpDriver(device("r1", "Mouse", 40, reachable: false), device("r2", "Other", reachable: false)), bluetooth = MadeUpDriver()
        let center = DeviceCenter(drivers: [receiver, bluetooth])
        check(center.devices.map(\.id) == ["r1", "r2"], "devices that can't be reached are listed too")
        bluetooth.devices = [device("b", "mouse 3", 50)]
        check(center.devices.map(\.id) == ["r2", "b"], "unless the same one has moved to another driver")
        bluetooth.devices[0].isAddition = true
        check(center.devices.map(\.id) == ["r1", "r2"], "where it has to be listed")
        bluetooth.devices[0].isAddition = false
        receiver.devices[0].isReachable = true
        check(center.devices.map(\.id) == ["r1", "r2", "b"], "two that can be reached are two of the same model")
        receiver.devices = [device("r1", "Mouse", reachable: false), device("r2", "Mouse 3")]
        bluetooth.devices = []
        check(center.devices.map(\.id) == ["r1", "r2"], "as are two from one driver")
    }

    // MARK: The closed row
    do {
        let driver = MadeUpDriver(device("a", "A", 21), device("b", "B", 1, charging: true), device("c", "C", 2, reachable: false), device("d", "D", 3, current: false), device("e", "E"))
        let center = DeviceCenter(drivers: [driver])
        check(center.alert == nil, "nothing to warn about: enough, charging, unreachable, perhaps old, unknown")
        driver.devices += [device("f", "F", 20), device("g", "G", 9), device("h", "H", 9)]
        check(center.alert == .lowBattery("G 9%"), "the lowest battery is shown")
        driver.devices.append(MadeUpDriver.lamp)
        check(center.alert == .problem("Too warm"), "but a problem matters more")
        driver.devices[driver.devices.count - 1].problem = .init(text: "Not that bad")
        check(center.alert == .lowBattery("G 9%"), "if it has a summary")
    }

    // MARK: The real drivers, with pretend hardware
    let store = FakeStore()
    defer { store.remove() }
    let hidden = Visibility(), panel = Visibility(panelOpen: true), seen = Visibility(panelOpen: true, open: [.devices]), dark = Visibility(panelOpen: true, screenOn: false, open: [.devices])

    do {
        let port = FakeHeadset(), driver = InzoneDriver(link: port)
        driver.start()
        for (old, now) in [(hidden, panel), (panel, seen), (seen, dark), (dark, seen), (seen, hidden)] {
            driver.visibilityChanged(from: old, to: now)
            let before = port.questions
            driver.secondPassed()
            check(port.isOpen == (now == seen) && port.questions == before + (now == seen ? 1 : 0), "INZONE: \(now == seen ? "asked while Devices can be seen" : "its port is closed otherwise")")
        }
        var headset = Headset()
        _ = headset.handle([0x04, 0xFF, 11, 0, 0x96, 0xC3, 0x14, 0x04, 0x10, 2, 0, 0, 70, 0])
        check(announces({ driver.devices }) { port.onChange(headset) } && !announces({ driver.devices }) { port.onChange(headset) }, "INZONE: the same answer again isn't news")
        check(driver.devices.map(\.battery) == [.init(percent: 70, isAlwaysCurrent: false)] && driver.devices[0].controls.isEmpty, "INZONE: only shown")
    }
    do {
        let source = FakeAccessories(), driver = BluetoothBatteryDriver(source: source)
        driver.start()
        check(source.reads == 0 && source.changed == nil, "Bluetooth: not looked at while hidden")
        source.list = [Accessory(id: 1, name: "Keyboard", percent: 50, charging: false, detail: nil, symbol: "keyboard", product: .init(maker: 1, number: 2))]
        driver.visibilityChanged(from: hidden, to: panel)
        check(source.reads == 1 && driver.devices.map(\.product) == [.init(maker: 1, number: 2)], "Bluetooth: read when the panel opens")
        driver.visibilityChanged(from: panel, to: seen)
        driver.secondPassed()
        check(source.reads == 1, "Bluetooth: not again without a change")
        check(!announces({ driver.devices }) { source.changed!() } && source.reads == 2, "Bluetooth: the same battery again isn't news")
        source.list = []
        check(announces({ driver.devices }) { source.changed!() } && driver.devices.isEmpty, "Bluetooth: but a device that has gone is")
        driver.visibilityChanged(from: seen, to: hidden)
        check(source.changed == nil, "Bluetooth: not watched once the panel is closed")
    }
    do {
        let receiver = FakeReceiver(), bluetooth = FakeBluetoothMouse(), accessories = FakeAccessories()
        let driver = LogitechDriver(settings: store.settings, permission: FakePermission(given: false).permission, receiver: receiver, bluetooth: bluetooth)
        let center = DeviceCenter(drivers: [driver, BluetoothBatteryDriver(source: accessories)])
        center.start()
        receiver.connectMaster()
        receiver.sent = []
        for (old, now, asks) in [(hidden, panel, 6), (panel, seen, 0), (seen, dark, 0), (dark, seen, 0), (seen, hidden, 0)] {
            center.visibilityChanged(from: old, to: now)
            center.secondPassed()
            check(Set(receiver.sent.map { $0[1] }).count == asks, "Logitech: \(asks > 0 ? "the mice are asked when the panel opens" : "and not otherwise")")
            receiver.sent = []
        }
        let battery: [UInt8] = [0x11, 1, 8, 0x14, 60, 8, 0]
        receiver.hear([0x11, 1, 0, 0x02, 8])
        check(announces({ driver.devices }) { receiver.hear(battery) } && driver.devices[0].battery.percent == 60, "Logitech: a new battery is news, even while hidden")
        check(!announces({ driver.devices }) { receiver.hear(battery); receiver.hear([0x11, 1, 9, 0, 0]) }, "Logitech: the same again isn't, nor is the thumb button")

        accessories.list = [Accessory(id: 1, name: "MX Master 3S", percent: 55, charging: false, detail: nil, symbol: "computermouse.fill", product: .init(maker: 0x046D, number: 3)),
                            Accessory(id: 2, name: "MX Master 2S", percent: 45, charging: false, detail: nil, symbol: "computermouse.fill", product: .init(maker: 0x046D, number: 2))]
        center.visibilityChanged(from: hidden, to: seen)
        bluetooth.product = .init(maker: 0x046D, number: 3)
        bluetooth.state = .off
        check(center.devices.map(\.battery.percent) == [60, 55, 45] && center.devices.map(\.controls.count) == [1, 1, 0], "Logitech: over Bluetooth, only the right mouse gets the thumb button")
        receiver.onDisconnect()
        check(center.devices.map(\.battery.percent) == [55, 45], "Logitech: a mouse that has moved to Bluetooth is listed once")
        center.set(control("thumb"), of: center.devices[0])
        check(!store.settings.thumbOn && bluetooth.uses.last == false, "Logitech: its switch works there too")
        bluetooth.state = .none
        check(center.devices.map(\.controls.count) == [0, 0], "Logitech: and disappears with the mouse")
    }

    // MARK: Several features on one mouse
    do {
        store.settings.thumbOn = true
        let models = [MouseModel(name: "MX Master", features: [ThumbButton.self, MadeUpSpeed.self]), MouseModel(name: "Half", features: [MadeUpSpeed.self])]
        let receiver = FakeReceiver(), bluetooth = FakeBluetoothMouse(), permission = FakePermission(given: false)
        bluetooth.model = models[0]
        let driver = LogitechDriver(settings: store.settings, models: models, permission: permission.permission, receiver: receiver, bluetooth: bluetooth)
        let names: [UInt8: String] = [1: "MX Master 3S", 2: "MX Anywhere 3S", 3: "Half a Mouse"]
        @MainActor func changes() -> [[UInt8]] { defer { receiver.sent = [] }; return answer({ receiver.sent }, as: names, receiver.onReport) }
        @MainActor func overBluetooth() -> [[UInt8]] { defer { bluetooth.sent = [] }; return answer({ bluetooth.sent }, as: [0xFF: names[1]!], bluetooth.onReport) }
        let ours: [UInt8] = [9, 0x3B, 0, 0xC3, 3], usual: [UInt8] = [9, 0x3B, 0, 0xC3, 2]
        func speed(_ speed: UInt8) -> [UInt8] { [10, 0x2E, speed, 0, 0] }
        func sorted(_ changes: [[UInt8]]) -> [[UInt8]] { changes.sorted { $0.lexicographicallyPrecedes($1) } }

        driver.start()
        receiver.onConnect()
        check(sorted(changes()) == [[1] + ours, [1] + speed(1), [3] + speed(1)], "features: each is set up once, only on the mice that have it, even if the replies come mixed up")
        check(driver.features.count == 2 && driver.devices.map { $0.controls.map(\.id) } == [["thumb", "speed"], [], ["speed"]], "features: the panel shows them together, and none for another mouse")
        receiver.hear([0x11, 1, 4, 0, 1])
        check(sorted(changes()) == [[1] + ours, [1] + speed(1)], "features: both are set up again when their mouse restarts")

        driver.macWoke()
        receiver.hear([0x11, 2, 4, 0, 1])
        for tag in UInt8(0)...15 { receiver.hear([0x11, 2, 0, tag, tag < 8 ? 0 : 9]) }
        check(receiver.sent.allSatisfy { $0[1] != 2 || $0[3] & 0x0F < 8 } && changes().allSatisfy { $0[0] != 2 }, "features: another mouse is never changed, whatever it says")
        MadeUpSpeed.mistake = [.send(HIDPP.change(2, 10, .init(2, .freeE), [1])), .send(HIDPP.change(0xFF, 10, .init(2, .freeE), [1]))]
        driver.macWoke()
        check(!receiver.sent.contains { $0[1] == 2 && $0[2] == 10 } && bluetooth.sent.isEmpty, "features: not even if a feature gets it wrong")
        MadeUpSpeed.mistake = []
        _ = changes()

        driver.appQuits()
        check(changes() == [[1] + usual, [1] + speed(0), [3] + speed(0)], "features: quitting puts everything back")

        bluetooth.state = .needsPermission
        check(driver.devices.last?.problem?.text == "Over Bluetooth, the thumb button and the made-up speed need Input Monitoring.", "features: a problem over Bluetooth names all that have it")
        bluetooth.state = .ready
        check(sorted(overBluetooth()) == [[0xFF] + ours, [0xFF] + speed(1)] && driver.devices.last?.controls.count == 2, "features: both work over Bluetooth")
        receiver.hear([0x10, 1, 0x41, 0x10, 0x02, 0, 0])
        check(driver.features.allSatisfy { !$0.slots.contains(1) }, "features: a new connection isn't used until it has said its name")
        _ = changes()

        driver.set(control("thumb", false), of: "receiver-1")
        check(changes() == [[1] + usual] && overBluetooth() == [[0xFF] + usual], "features: turning one off puts back only that")
        check(bluetooth.uses.last == true && !store.settings.thumbOn && MadeUpSpeed.saved == 1, "features: Bluetooth stays open for the other one")
        driver.set(DeviceControl(id: "speed", title: "", kind: .choice(2, of: [])), of: "receiver-1")
        check(changes() == [[1] + speed(2), [3] + speed(2)] && overBluetooth() == [[0xFF] + speed(2)] && MadeUpSpeed.saved == 2, "features: which can still be changed")
        driver.macWoke()
        check(changes().allSatisfy { $0[1] == 10 } && overBluetooth() == [[0xFF] + speed(2)], "features: and is the only one that is set up again")
        driver.set(DeviceControl(id: "speed", title: "", kind: .choice(0, of: [])), of: "receiver-1")
        check(bluetooth.uses.last == false && changes() == [[1] + speed(0), [3] + speed(0)], "features: with both off, Bluetooth is closed")
        receiver.sent = []
        driver.appQuits()
        check(receiver.sent.isEmpty, "features: and nothing is left to put back")
    }

    // MARK: Another receiver is plugged in
    do {
        store.settings.thumbOn = true
        let receiver = FakeReceiver(), bluetooth = FakeBluetoothMouse()
        let driver = LogitechDriver(settings: store.settings, permission: FakePermission(given: true).permission, receiver: receiver, bluetooth: bluetooth)
        /// Returns what changes the mouse in slot 1, if it says that it has a thumb button.
        @MainActor func plugIn(_ name: String) -> [[UInt8]] {
            receiver.sent = []
            receiver.onConnect()
            return answer({ receiver.sent }, as: [1: name], receiver.hear)
        }
        let ours: [UInt8] = [1, 9, 0x3B, 0, 0xC3, 3]
        driver.start()
        bluetooth.state = .ready
        _ = answer({ bluetooth.sent }, as: [0xFF: "MX Master 3S"], bluetooth.onReport)
        check(plugIn("MX Master 3S") == [ours], "unplugged: at first, the thumb button is ours")
        receiver.hear([0x11, 1, 8, 0x14, 60, 8, 0])
        bluetooth.sent = []

        receiver.onDisconnect()
        receiver.sent = []
        let old = driver.devices[0]
        check(old.name == "MX Master 3S" && old.battery.percent == 60 && !old.isReachable && old.detail == "Asleep or off", "unplugged: the last name and battery are still shown")
        check(driver.features.allSatisfy { $0.slots == [BluetoothMouse.slot] } && bluetooth.sent.isEmpty, "unplugged: only the mouse on Bluetooth stays in use, and isn't set up again")
        let late: [[UInt8]] = [[0x11, 1, 0, 0x01, 3], [0x11, 1, 3, 0x03, 12], [0x11, 1, 3, 0x15] + Array("MX Master 3S".utf8), [0x11, 1, 0, 0x0B, 9], [0x11, 1, 4, 0, 1]]
        late.forEach(receiver.hear)
        check(driver.devices[0] == old && receiver.sent.isEmpty, "unplugged: late replies count for nothing")

        check(plugIn("MX Anywhere 3S").isEmpty && !receiver.sent.contains { $0[3] & 0x0F > 7 }, "unplugged: another mouse in the same slot is only asked for its name and battery")
        check(driver.devices[0].name == "MX Anywhere 3S" && driver.devices[0].controls.isEmpty, "unplugged: and is listed instead")
        receiver.onDisconnect()
        check(plugIn("MX Master 3S") == [ours] && driver.devices[0].controls.count == 1, "unplugged: the first one is set up again when it is back")

        receiver.onDisconnect()
        receiver.sent = []
        receiver.onConnect()
        receiver.hear([0x11, 1, 0, 0x0B, 9])
        driver.macWoke()
        receiver.hear([0x11, 1, 0, 0x0B, 9])
        check(!receiver.sent.contains { $0[3] & 0x0F > 7 }, "unplugged: nothing about buttons is sent before a mouse has said its name")
        check(bluetooth.sent.allSatisfy { $0[1] == BluetoothMouse.slot && $0[2] == 0 }, "unplugged: and over Bluetooth, nothing was changed meanwhile")
    }
    do {
        let names = ["MX Master", "MX Master 3S", "MX Master 2S", "MX Anywhere 3S", "MX Vertical", "LIFT VERTICAL ERGONOMIC MOUSE", "M650", "Not an MX Master", ""]
        check(names.filter { MouseModel.all.model(of: $0) != nil } == Array(names[..<3]), "models: only an MX Master is ever changed")
    }
    do {  // This also holds for features that are added later.
        let features = MouseModel.all.flatMap(\.features).reduce(into: [any MouseFeature]()) { all, type in
            if !all.contains(where: { Swift.type(of: $0) == type }) { all.append(type.init(store.settings)) }
        }
        var tags = [Set(Mice().refresh(slot: 1).map { $0[3] & 0x0F }).union([3, 4, 5, 6, 7])]
        for var feature in features {
            var said = feature.use(slots: [1])
            for case .send(let question) in said { said += feature.handle(question[0...3] + [9] + [UInt8](repeating: 0, count: 15)) }
            tags.append(Set(said.compactMap { if case .send(let message) = $0 { message[3] & 0x0F } else { nil } }))
        }
        check(tags.allSatisfy { !$0.isEmpty && !$0.contains(0) } && tags.reduce(0) { $0 + $1.count } == tags.reduce(into: Set()) { $0.formUnion($1) }.count,
              "features: no two use the same tag")
        check(Set(features.map(\.control.id)).count == features.count, "features: or the same name for their control")
    }
}
finish()
