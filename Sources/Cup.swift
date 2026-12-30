import AppKit

/// An optional second menu bar icon. One click turns keep-awake on or off: the cup is full while it is on.
@MainActor
final class Cup: NSObject {
    private let onClick: () -> Void
    private(set) var item: NSStatusItem?

    init(onClick: @escaping () -> Void) { self.onClick = onClick }

    func show(_ shown: Bool) {
        if shown, item == nil {
            let new = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            new.autosaveName = "Cup"  // macOS remembers where it has been dragged to
            new.button?.target = self
            new.button?.action = #selector(clicked)
            item = new
        } else if !shown, let old = item {
            NSStatusBar.system.removeStatusItem(old)
            item = nil
        }
    }

    func update(on: Bool, detail: String) {
        let image = NSImage(systemSymbolName: on ? "cup.and.saucer.fill" : "cup.and.saucer", accessibilityDescription: "Keep Mac awake, \(on ? "on" : "off")")
        image?.isTemplate = true
        item?.button?.image = image
        item?.button?.toolTip = "Keep Mac awake: \(detail)"
    }

    @objc private func clicked() { onClick() }
}
