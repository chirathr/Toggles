// Checks that nothing works for what can't be seen, with the real features and pretend hardware.
import AppKit

MainActor.assumeIsolated {
    let store = FakeStore()
    defer { store.remove() }
    let sections: [PanelPart] = [.devices, .apps, .network, .settings]
    var mac = FakeMac(store.settings)

    /// Only what the menu bar needs, whatever is open in the panel.
    @MainActor func checkClosed(_ name: String) {
        _ = mac.sensors.reads()
        check(mac.time.readings.pauses == [10] && mac.time.readings.running[0].tolerance == 5 && mac.timers.count == 1, "\(name): one timer, every 10 seconds")
        let questions = mac.headset.questions, looks = mac.accessories.reads
        mac.time.readings.pass()
        check(mac.sensors.reads() == ["cpu", "watts", "memory"], "\(name): only the numbers in the menu bar are read")
        check(!mac.headset.isOpen && mac.headset.questions == questions, "\(name): the headset's port is closed")
        check(mac.accessories.changed == nil && mac.accessories.reads == looks, "\(name): accessories aren't looked at")
    }

    /// Nothing at all.
    @MainActor func checkDark(_ name: String) {
        _ = mac.sensors.reads()
        check(mac.timers.isEmpty && !mac.headset.isOpen && mac.sensors.reads().isEmpty, "\(name): nothing runs")
    }

    checkClosed("just started")
    check(mac.headset.questions == 0 && mac.accessories.reads == 0, "just started: no device was looked at")

    for section in sections {
        mac.model.toggle(section)
        checkClosed("\(section) open, but not the panel")
        mac.screen(on: false)
        checkDark("\(section) open, but not the panel, screen off")
        mac.screen(on: true)
        checkClosed("\(section) open, but not the panel, screen on again")

        mac.model.panelOpened()
        _ = mac.sensors.reads()
        let before = mac.headset.questions
        check(mac.time.second.pauses == [1] && mac.time.readings.running.isEmpty, "\(section) seen: every second, and no second timer for readings")
        mac.time.second.pass()
        check(mac.sensors.reads() == ["all"], "\(section) seen: everything but the details is read")
        check(mac.headset.isOpen == (section == .devices) && mac.headset.questions == before + (section == .devices ? 1 : 0), "\(section) seen: the headset is asked only in Devices")
        check(mac.time.apps.running.count == (section == .apps ? 1 : 0), "\(section) seen: the activity helper runs only in Top apps")
        check(mac.time.network.pauses == (section == .network ? [1] : []), "\(section) seen: the network is read only in Network")
        check(mac.accessories.changed != nil, "\(section) seen: accessories are watched, for the warning about low batteries")

        mac.screen(on: false)
        checkDark("\(section) seen, screen off")
        mac.screen(on: true)
        check(mac.time.second.pauses == [1] && mac.headset.isOpen == (section == .devices), "\(section) seen: goes on when the screen is on")
        mac.model.panelClosed()
        checkClosed("\(section) seen, then closed")
    }

    // Opening one section closes the other.
    mac.model.panelOpened()
    mac.model.toggle(.devices)
    let asked = mac.headset.questions
    check(mac.headset.isOpen && mac.model.open == [.devices], "Devices opens")
    mac.model.toggle(.network)
    check(!mac.headset.isOpen && mac.time.network.running.count == 1 && mac.model.open == [.network], "Network replaces it, and the port closes")
    mac.time.second.pass()
    check(mac.headset.questions == asked, "and the headset isn't asked any more")
    mac.model.toggle(.network)
    check(mac.time.network.running.isEmpty, "closing Network stops it")
    _ = mac.sensors.reads()
    mac.model.toggle(.details)
    check(mac.sensors.reads() == ["all and details"], "details are read at once")
    mac.model.panelClosed()

    // The menu bar has less to read, or nothing.
    for (part, reads) in [(BarPart.cpu, ["watts", "memory"]), (.power, ["memory"]), (.memory, [])] {
        mac.model.readings.set(part, shown: false)
        _ = mac.sensors.reads()
        mac.time.readings.pass()
        check(mac.sensors.reads() == reads && mac.time.readings.pauses == (reads.isEmpty ? [] : [10]), "without \(part) in the menu bar: \(reads.isEmpty ? "no timer" : "only the rest")")
    }
    mac.model.readings.set(.battery, shown: false)
    _ = mac.sensors.reads()
    mac.sensors.batteryChanged()
    check(mac.sensors.reads().isEmpty, "without the battery in the menu bar, it isn't read")
    mac.model.panelOpened()
    check(mac.sensors.reads() == ["battery", "all and details"] && mac.time.second.pauses == [1], "but the panel reads it all")
    mac.model.panelClosed()
    check(mac.timers.isEmpty, "and then nothing runs")
    mac = FakeMac(store.settings)
    check(mac.timers.isEmpty && mac.sensors.reads() == ["pressure"], "also after starting again")
}
finish()
