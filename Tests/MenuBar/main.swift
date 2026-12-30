// Checks that the menu bar is updated once for each change that it shows, and never for anything else.
// Uses BarContent.swift and Watcher.swift, which decide this, without putting anything in the real menu bar.
import AppKit

/// Lets the main thread do what is waiting for it.
@MainActor func nextTurn() {
    var done = false
    DispatchQueue.main.async { done = true }
    while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.001)) }
}

MainActor.assumeIsolated {
    let store = FakeStore(), mac = FakeMac(store.settings), model = mac.model!
    defer { store.remove() }
    var updates = 0, last: BarContent!, during: () -> Void = {}
    var watcher: Watcher? = Watcher({ BarContent(model.readings, model.awake) }, update: { updates += 1; last = $0; during() })
    check(updates == 1 && last.readings.rows == ["50°", "8W"] && last.readings.battery?.percent == 80, "shown at once")

    @MainActor func expect(_ count: Int, _ what: String, after change: () -> Void) {
        let before = updates
        change()
        check(updates == before, "\(what): not during the change")
        nextTurn()
        nextTurn()
        check(updates == before + count, "\(what): \(count == 0 ? "no update" : "one update")")
    }

    // Things that it doesn't show.
    model.panelOpened()
    nextTurn()
    expect(0, "the wheel") { model.wheel.set(on: false); model.wheel.setLinesPerTick(5) }
    expect(0, "a section") { model.toggle(.details) }
    expect(0, "a device") { mac.accessories.list = [Accessory(id: 1, name: "Keyboard", percent: 5, charging: false, detail: nil, symbol: "keyboard")]; mac.accessories.changed!() }
    expect(0, "the fans") { model.fans.set(cool: true) }
    expect(0, "a reading of the panel") {
        mac.sensors.values.fans = [2300]
        mac.sensors.values.swapUsed = 1
        mac.sensors.values.watts = 8.3  // still 8 W
        mac.time.second.pass()
        check(model.readings.now.watts == 8.3, "the panel has the new reading")
    }
    expect(0, "the health of the battery") { mac.sensors.values.battery?.health = 90; mac.sensors.batteryChanged() }
    expect(0, "the same readings again") { mac.time.second.pass() }
    model.panelClosed()
    nextTurn()

    // Things that it does show.
    expect(1, "the temperature") { mac.sensors.values.cpu = 70; mac.time.readings.pass() }
    check(last.readings.rows == ["70°", "8W"], "with the new value")
    expect(0, "less than 2 degrees and 1 watt") { mac.sensors.values.cpu = 71.9; mac.sensors.values.watts = 8.9; mac.time.readings.pass() }
    check(model.readings.now.cpu == 70 && model.readings.now.watts == 8.3, "the old readings are kept")
    expect(1, "2 degrees") { mac.sensors.values.cpu = 72; mac.time.readings.pass() }
    check(last.readings.rows == ["72°", "8W"], "only the temperature is new")
    expect(1, "1 watt") { mac.sensors.values.watts = 9.3; mac.time.readings.pass() }
    check(last.readings.rows == ["72°", "9W"], "and then the power")
    expect(1, "the battery") { mac.sensors.values.battery?.percent = 79; mac.sensors.batteryChanged() }
    expect(1, "the pressure") { mac.sensors.values.pressure = .high; mac.sensors.pressureChanged() }
    expect(1, "the cup") { model.awake.set(on: true) }
    check(last.cup?.isFull == true && last.cup?.tip == "Keep Mac awake: On until you turn it off", "with the new cup")
    expect(1, "the time in its tip") { model.awake.setStayActive(.two) }
    expect(1, "many changes in one turn") { for percent in 20...40 { mac.sensors.values.battery?.percent = percent; mac.sensors.batteryChanged() } }
    check(last.readings.battery?.percent == 40, "with the last of them")

    // What is hidden doesn't count any more.
    expect(1, "hiding the cup") { model.readings.set(.cup, shown: false) }
    check(last.cup == nil, "the cup is gone")
    expect(0, "keeping awake, with the cup hidden") { model.awake.set(on: false) }
    expect(1, "hiding the memory") { model.readings.set(.memory, shown: false) }
    expect(0, "the pressure, with the memory hidden") { mac.sensors.values.pressure = .critical; mac.sensors.pressureChanged() }
    expect(1, "hiding everything") { for part in BarPart.allCases { model.readings.set(part, shown: false) } }
    check(last.switches == false, "then there are switches")
    expect(1, "keeping awake, with only the switches") { model.awake.set(on: true) }
    check(last.switches == true, "which show it")
    model.awake.set(on: false)
    model.readings.set(.battery, shown: true)
    nextTurn()

    // It keeps working, and loses nothing.
    let before = updates
    for turn in 0..<500 {
        mac.sensors.values.battery?.percent = turn % 100
        mac.sensors.batteryChanged()
        nextTurn()
    }
    check(updates == before + 500 && last.readings.battery?.percent == 99, "500 changes, 500 updates")
    during = {
        during = {}
        mac.sensors.values.battery?.percent = 7
        mac.sensors.batteryChanged()
    }
    mac.sensors.values.battery?.percent = 6
    mac.sensors.batteryChanged()
    nextTurn()
    nextTurn()
    check(updates == before + 502 && last.readings.battery?.percent == 7, "a change during an update isn't lost")

    watcher = nil
    expect(0, "after it has gone") { mac.sensors.values.battery?.percent = 8; mac.sensors.batteryChanged() }
    _ = watcher
}
finish()
