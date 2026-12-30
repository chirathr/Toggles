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

    /// The panel has just been opened, so what isn't kept up to date while it is closed has to be looked at again.
    func justOpened(since old: Visibility) -> Bool { panelOpen && !old.panelOpen }
}
