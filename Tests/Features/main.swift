// Checks how each feature starts and stops, what is remembered, and what happens when something fails. With pretend hardware.
import AppKit
import Synchronization

MainActor.assumeIsolated {
    let store = FakeStore()
    defer { store.remove() }

    // MARK: Wheel
    do {
        let mac = FakeMac(store.settings), wheel = mac.model.wheel
        check(mac.wheel.works && wheel.isOn && !wheel.needsPermission && mac.time.wheel.running.isEmpty, "the wheel starts on, and then needs no timer")
        mac.wheel.works = false
        Wheel.onPause()
        check(mac.wheel.works, "it goes on after macOS has paused it")
        wheel.setLinesPerTick(5)
        check(Wheel.linesPerTick.load(ordering: .relaxed) == 5, "a new tick size counts at once")
        wheel.set(on: false)
        let tries = mac.wheel.tries
        Wheel.onPause()
        mac.model.panelOpened()
        check(!mac.wheel.works && mac.wheel.tries == tries, "turned off, it stays off")

        Wheel.linesPerTick.store(3, ordering: .relaxed)
        let next = FakeMac(store.settings)
        check(next.wheel.tries == 0 && !next.model.wheel.isOn && Wheel.linesPerTick.load(ordering: .relaxed) == 5, "both are remembered")
        next.model.wheel.set(on: true)
        check(next.wheel.works && store.settings.wheelOn, "it can be turned on again")
    }
    do {
        let mac = FakeMac(store.settings, allowed: false), wheel = mac.model.wheel
        check(wheel.needsPermission && mac.time.wheel.pauses == [10], "without the permission, it tries every 10 seconds")
        mac.time.wheel.pass()
        check(mac.wheel.tries == 2 && mac.time.wheel.pauses == [10], "with one timer")
        mac.accessibility.given = true
        mac.time.wheel.pass()
        check(mac.wheel.works && !wheel.needsPermission && mac.time.wheel.running.isEmpty, "until it works")
    }
    do {
        let mac = FakeMac(store.settings, allowed: false)
        mac.model.wheel.openPrivacySettings()
        check(mac.accessibility.requests == 1, "the button opens System Settings")
        mac.accessibility.given = true
        mac.model.panelOpened()
        check(mac.wheel.works, "opening the panel also finds out")
        mac.accessibility.given = false
        mac.model.wheel.set(on: false)
        mac.model.wheel.set(on: true)
        mac.model.wheel.set(on: false)
        check(mac.time.wheel.running.isEmpty && !mac.model.wheel.needsPermission, "turned off while waiting, it stops trying")
    }

    // MARK: The permission reaches both features, whichever finds out
    for wheelFirst in [true, false] {
        let mac = FakeMac(store.settings, allowed: false), wheel = mac.model.wheel, awake = mac.model.awake
        wheel.set(on: true)
        awake.setStayActive(.two)
        check(wheel.needsPermission && awake.stayActiveFailed && awake.isOn, "both features wait for the permission")
        mac.accessibility.given = true
        check(wheel.needsPermission && awake.stayActiveFailed, "nobody has noticed yet")
        if wheelFirst { mac.time.wheel.pass() } else { awake.setStayActive(.one) }
        check(!wheel.needsPermission && mac.wheel.works && mac.time.wheel.running.isEmpty, "\(wheelFirst ? "the wheel" : "stay active") finds out: the wheel works")
        check(!awake.stayActiveFailed && mac.time.pointer.running.count == 1, "\(wheelFirst ? "the wheel" : "stay active") finds out: the other warning is gone too")
        awake.set(on: false)
    }

    do {
        let mac = FakeMac(store.settings, allowed: false), awake = mac.model.awake
        mac.model.wheel.set(on: false)  // or it would find out
        awake.setStayActive(.two)
        mac.model.panelOpened()
        check(awake.stayActiveFailed, "opening the panel doesn't hide stay active's warning")
        mac.model.panelClosed()
        mac.accessibility.given = true
        mac.model.panelOpened()
        check(!awake.stayActiveFailed && mac.time.pointer.running.count == 1, "unless the permission has been given")
        awake.set(on: false)
        mac.model.wheel.set(on: true)
    }

    // MARK: The permissions that are really used. Nothing is started or asked for
    do {
        @MainActor func permission(of part: Any) -> Permission? { Mirror(reflecting: part).descendant("permission") as? Permission }
        /// The page that would open, from a copy that can't ask macOS and opens nothing.
        @MainActor func page(of permission: Permission) -> String {
            var opened = ""
            let page = Mirror(reflecting: permission).descendant("page") as? String ?? ""
            Permission(page: page, check: { false }, openPage: { opened = $0.absoluteString }).request()
            return opened
        }
        let settings = store.settings, wheel = FakeWheel(FakePermission(given: false))
        check(permission(of: WheelFeature(settings: settings, wheel: wheel)) === Permission.accessibility, "the wheel uses Accessibility")
        check(permission(of: AwakeFeature(settings: settings)) === Permission.accessibility && permission(of: StayActive()) === Permission.accessibility, "and so does stay active")
        check(permission(of: LogitechDriver(settings: settings, receiver: FakeReceiver(), bluetooth: FakeBluetoothMouse())) === Permission.inputMonitoring
              && permission(of: BluetoothMouse()) === Permission.inputMonitoring, "Bluetooth uses Input Monitoring")
        let settingsPage = "x-apple.systempreferences:com.apple.preference.security?Privacy"
        check(page(of: .accessibility) == settingsPage && page(of: .inputMonitoring) == settingsPage + "_ListenEvent", "each opens its own page")
    }

    // MARK: Keep awake
    do {
        let mac = FakeMac(store.settings), awake = mac.model.awake
        check(!awake.isOn && awake.stayActive == .off && awake.detail == "Off", "keep awake starts off")
        awake.setStayActive(.four)
        check(awake.isOn && mac.time.pointer.running.count == 1 && mac.time.awake.running.isEmpty, "stay active turns it on, without an end")
        awake.set(on: false)
        check(mac.time.pointer.running.isEmpty && awake.stayActive == .four, "and rests while it is off")
        awake.setTime(.halfHour)
        awake.set(on: true)
        check(awake.until == mac.clock.addingTimeInterval(1800) && mac.time.awake.running.map(\.fireDate) == [awake.until], "a timer ends it")
        mac.time.awake.pass()
        check(awake.isOn, "but not too early")
        mac.clock += 1801
        mac.time.awake.pass()
        check(!awake.isOn && mac.time.awake.running.isEmpty && mac.time.pointer.running.isEmpty, "only when it is time")
        awake.set(on: true)
        mac.clock += 1801
        mac.wake()
        check(!awake.isOn, "also if that was while the Mac slept")

        mac.idle = 900
        awake.set(on: true)
        mac.accessibility.given = false  // so the pointer isn't really moved
        mac.time.pointer.pass()
        check(awake.stayActiveFailed && mac.time.pointer.running.count == 1, "a move that fails is shown, and tried again later")

        let next = FakeMac(store.settings)
        check(!next.model.awake.isOn && next.model.awake.stayActive == .off && next.time.pointer.running.isEmpty && next.model.awake.time == .halfHour,
              "both are off after starting again, and only how long is remembered")
        awake.set(on: false)
    }

    // MARK: Fans
    do {
        let mac = FakeMac(store.settings), fans = mac.model.fans
        check(!fans.isCool && mac.fans.state == .automatic, "the fans start on Auto")
        fans.set(cool: true)
        mac.fans.state = .cool
        check(fans.isCool && fans.state == .cool, "and can be on Cool")
        mac.fans.state = .failed
        check(!fans.isCool && fans.state == .failed && store.settings.coolFans, "if that fails, they are on Auto, but the choice is kept")

        let next = FakeMac(store.settings)
        check(next.model.fans.isCool && next.fans.state == .starting, "so the next start tries Cool again")
        next.fans.isInstalled = false
        check(next.model.fans.isCool && next.model.fans.helperInstalled, "a helper that disappears isn't noticed while hidden")
        next.model.panelOpened()
        check(!next.model.fans.isCool && !next.model.fans.helperInstalled && next.fans.state == .automatic && !store.settings.coolFans, "but as soon as the panel is open")
        next.fans.isInstalled = true
        next.time.second.pass()
        next.model.fans.set(cool: true)
        check(next.model.fans.helperInstalled && next.model.fans.isCool, "a new helper is noticed within a second")
        next.fans.isInstalled = false
        next.time.second.pass()
        check(!next.model.fans.isCool && !store.settings.coolFans, "and so is its removal")
        store.settings.coolFans = true
        let unknown = FakeMac(store.settings) { $0.fans.isSupported = false }
        check(!unknown.model.fans.isCool && unknown.fans.state == .automatic, "a Mac that Cool doesn't know stays on Auto")
        unknown.model.fans.setUpHelper()  // the pretend app says that it was changed, so nothing is opened
        check(unknown.model.fans.wasChanged, "the setup app isn't opened if Toggles was changed")
        let time = FakeTime(), looking = Visibility(panelOpen: true, open: [.apps])
        var isIntact = false
        let top = TopApps(service: "local.toggles.tests.none", isUntouched: { isIntact }, timers: time.timers)
        top.visibilityChanged(from: Visibility(), to: looking)
        check(top.wasChanged && time.running.isEmpty, "nor is the Top apps helper started")
        isIntact = true
        top.visibilityChanged(from: looking, to: Visibility())
        top.visibilityChanged(from: Visibility(), to: looking)
        check(!top.wasChanged && time.running.count == 1, "until Toggles is as it was built")
        top.visibilityChanged(from: looking, to: Visibility())
        store.settings.coolFans = true
        let without = FakeMac(store.settings) { $0.fans.isInstalled = false }
        check(!without.model.fans.isCool && without.fans.state == .automatic && !store.settings.coolFans, "starting without the helper turns Cool off")
    }

    // MARK: Devices. How their lists are joined is tested in Devices
    @MainActor func setThumb(_ mac: FakeMac, on: Bool) {
        guard let mouse = mac.model.devices.devices.first(where: { !$0.controls.isEmpty }) else { return check(false, "there is a mouse with a thumb button") }
        var thumb = mouse.controls[0]
        thumb.kind = .switch(on)
        mac.model.devices.set(thumb, of: mouse)
    }
    do {
        let mac = FakeMac(store.settings), devices = mac.model.devices
        check(mac.receiver.starts == 1 && mac.bluetooth.starts == 1 && mac.bluetooth.uses == [true], "the receiver and Bluetooth start, for the thumb button")
        mac.receiver.connectMaster()
        check(devices.devices.map(\.name) == ["MX Master 3S"] && devices.devices[0].controls.map(\.kind) == [.switch(true)] && mac.receiver.buttonIsOurs == true,
              "an MX Master gets its thumb button")
        mac.receiver.sent = []
        mac.wake()
        check(mac.receiver.sent.contains { $0[3] == 0x0B }, "it is set up again after the Mac has slept")
        mac.quit()
        check(mac.receiver.buttonIsOurs == false, "quitting gives the button back")
        setThumb(mac, on: false)
        check(devices.devices[0].controls.map(\.kind) == [.switch(false)], "it can be turned off")
        mac.receiver.sent = []
        mac.quit()
        check(mac.receiver.sent.isEmpty && mac.bluetooth.uses.last == false, "nothing to give back once it is off")
        mac.receiver.onDisconnect()
        check(devices.devices.map(\.isReachable) == [false] && devices.devices[0].detail == "Asleep or off" && devices.devices[0].controls.isEmpty, "a receiver that is unplugged takes its mice along")

        let next = FakeMac(store.settings)
        next.receiver.connectMaster()
        check(!next.logitech.features[0].isOn && next.bluetooth.uses == [false] && next.receiver.buttonIsOurs == nil, "off is remembered, and the mouse is left alone")
        setThumb(next, on: true)
        check(store.settings.thumbOn && next.receiver.sent.contains { $0[3] == 0x0B }, "until it is on again")
    }
    do {
        let mac = FakeMac(store.settings)
        mac.receiver.connectMaster()
        mac.bluetooth.state = .ready
        mac.bluetooth.answer()
        check(mac.receiver.buttonIsOurs == true && mac.bluetooth.buttonIsOurs == true, "the thumb button works on the receiver and over Bluetooth")
        setThumb(mac, on: false)
        check(mac.receiver.buttonIsOurs == false && mac.bluetooth.buttonIsOurs == false, "turned off, both get it back")
        mac.receiver.sent = []
        mac.bluetooth.sent = []
        setThumb(mac, on: true)
        mac.receiver.hear([0x11, 1, 0, 0x0B, 9])
        mac.bluetooth.answer()
        check(mac.receiver.sent.contains { $0[3] == 0x0B } && mac.receiver.buttonIsOurs == true, "turned on again, it is set up again on the receiver")
        check(mac.bluetooth.sent.contains { $0[3] == 0x0B } && mac.bluetooth.buttonIsOurs == true, "and over Bluetooth")
        mac.quit()
        check(mac.receiver.buttonIsOurs == false && mac.bluetooth.buttonIsOurs == false, "quitting gives both back")
        check(mac.bluetooth.finishedAfter == mac.bluetooth.sent.count, "and doesn't leave that waiting for an answer over Bluetooth")
    }
    do {
        let mac = FakeMac(store.settings), devices = mac.model.devices
        mac.accessories.list = [Accessory(id: 1, name: "MX Master 3S", percent: 55, charging: false, detail: nil, symbol: "computermouse.fill")]
        mac.bluetooth.state = .needsPermission
        check(devices.devices.isEmpty && devices.alert == .problem("Needs permission"), "over Bluetooth, the thumb button needs its own permission, which the closed row says")
        mac.model.panelOpened()
        check(devices.devices.count == 1 && devices.devices[0].problem?.button == "Allow…", "and so does the mouse, once macOS lists it")
        devices.solveProblem(of: devices.devices[0])
        check(devices.alert == .problem("Needs permission") && mac.inputMonitoring.requests == 1, "its button asks for it")
        mac.model.panelClosed()
        let uses = mac.bluetooth.uses.count
        mac.inputMonitoring.permission.granted()
        check(mac.bluetooth.uses.count == uses + 1, "and the thumb button starts once it is given")
        mac.model.panelOpened()
        check(mac.bluetooth.uses.count == uses + 2, "or when the panel opens")
        setThumb(mac, on: false)
        check(devices.devices[0].problem == nil && devices.alert == nil && devices.devices[0].controls.count == 1, "turned off, it needs nothing")
        setThumb(mac, on: true)
        mac.bluetooth.state = .ready
        check(mac.bluetooth.sent.count == 2 && devices.devices[0].problem == nil, "then the mouse is set up")
        mac.bluetooth.state = .failed
        check(devices.devices[0].problem != nil && devices.devices[0].problem?.button == nil && devices.alert == nil, "a failure is shown, but not in the closed row")
        mac.model.panelClosed()
        let tries = mac.bluetooth.uses
        mac.model.panelOpened()
        check(mac.bluetooth.uses == tries + [true], "opening the panel tries again after a failure")

        mac.accessories.list = [Accessory(id: 1, name: "Keyboard", percent: 5, charging: false, detail: nil, symbol: "keyboard")]
        mac.accessories.changed!()
        check(devices.devices == mac.accessories.list.map(\.device), "a new accessory is listed")
        var headset = Headset()
        _ = headset.handle([0x04, 0xFF, 11, 0, 0x96, 0xC3, 0x14, 0x04, 0x10, 2, 0, 0, 10, 0])
        mac.headset.onChange(headset)
        check(devices.devices.map(\.name) == ["Keyboard", "Sony INZONE"] && devices.devices[1].battery.percent == 10, "and so is the headset")
        mac.accessories.list = []
        mac.accessories.changed!()
        check(devices.alert == nil, "the closed row doesn't warn about the headset, because nobody asks it any more")
        mac.headset.onChange(nil)
        check(devices.devices.isEmpty, "until it has gone")
    }

    // MARK: Menu bar and login
    do {
        let mac = FakeMac(store.settings)
        mac.model.readings.set(.power, shown: false)
        mac.model.login.set(on: true)
        check(mac.model.login.isOn && mac.login.status == .enabled, "start at login turns on")
        mac.login.status = .notRegistered
        check(mac.model.login.isOn, "a change elsewhere isn't noticed while hidden")
        mac.model.panelOpened()
        check(!mac.model.login.isOn, "but when the panel opens")
        mac.login.refuses = true
        mac.model.login.set(on: true)
        check(!mac.model.login.isOn && mac.model.login.problem != nil, "if macOS refuses, it says so")
        check(FakeMac(store.settings).model.readings.shown == Set(BarPart.allCases).subtracting([.power]), "what is in the menu bar is remembered")
        let on = FakeMac(store.settings) { $0.login.status = .enabled }
        check(on.model.login.isOn, "and macOS remembers start at login")
    }
}
finish()
