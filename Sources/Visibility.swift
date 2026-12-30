/// Parts of the panel that can be opened. Of the sections, one at a time, so that the panel never outgrows the screen.
enum PanelPart: String {
    case details, awake, wheel, thumb, devices, apps, network, settings

    var isSection: Bool { [.devices, .apps, .network, .settings].contains(self) }
}

/// What can be seen at the moment. Nothing should work for something that can't.
struct Visibility: Equatable {
    var panelOpen = false
    var screenOn = true
    /// These stay open while the panel is closed, but can't be seen then.
    var open: Set<PanelPart> = []

    var showsMenuBar: Bool { screenOn }
    var showsPanel: Bool { panelOpen && screenOn }

    func shows(_ part: PanelPart) -> Bool {
        showsPanel && open.contains(part) && (part != .thumb || open.contains(.devices))  // the thumb button is inside Devices
    }

    /// Seconds between readings: every second for the panel, and otherwise every 10, only for numbers in the menu bar.
    /// Nil, so no timer at all, with no such numbers or with the screen off.
    func readingPause(numbersInMenuBar: Bool) -> Double? {
        if showsPanel { return 1 }
        return showsMenuBar && numbersInMenuBar ? 10 : nil
    }
}
