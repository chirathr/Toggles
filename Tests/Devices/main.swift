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
}
finish()
