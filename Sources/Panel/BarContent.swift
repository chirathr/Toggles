/// What the menu bar shows of the readings, and nothing that can change without being seen there.
struct BarReadings: Equatable {
    let battery: MacBattery?
    let rows: [String], showsPower: Bool
    let memoryFill: Int?, memoryText: String?
    let pressure: MemoryPressure

    @MainActor
    init(_ now: Readings, shown: Set<BarPart>) {
        battery = shown.contains(.battery) ? now.battery.map {
            MacBattery(percent: $0.percent, pluggedIn: $0.pluggedIn, charging: $0.charging, minutesLeft: $0.time == nil ? nil : $0.minutesLeft)
        } : nil
        rows = [shown.contains(.cpu) ? now.cpuText ?? "–" : nil, shown.contains(.power) ? now.wholeWattsText ?? "–" : nil].compactMap { $0 }
        showsPower = shown.contains(.power)
        memoryFill = shown.contains(.memory) ? now.memoryFill(steps: Icon.memorySteps) : nil
        memoryText = memoryFill == nil ? nil : now.memoryText
        pressure = memoryFill == nil ? .normal : now.pressure
    }

    var isEmpty: Bool { battery == nil && rows.isEmpty && memoryFill == nil }
}

/// Everything that the menu bar shows.
struct BarContent {
    let readings: BarReadings
    /// Instead of the readings if there are none, because something must open the panel. The second switch is on while the Mac is kept awake.
    let switches: Bool?
    let cup: (isFull: Bool, tip: String)?

    /// Reads only what is shown, because a change to anything that is read here updates the menu bar.
    @MainActor
    init(_ readings: ReadingsFeature, _ awake: AwakeFeature) {
        self.readings = readings.bar
        switches = readings.bar.isEmpty ? awake.isOn : nil
        cup = readings.shown.contains(.cup) ? (awake.isOn, "Keep Mac awake: \(awake.detail)") : nil
    }
}
