import Combine
import SwiftUI

/// Things that can be shown in the menu bar, next to the Toggles icon. Each is also the name of its setting.
enum BarPart: String, CaseIterable, Identifiable {
    case cup = "cupShown", battery = "batteryShown", cpu = "cpuShown", power = "powerShown"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .cup: "Coffee cup"
        case .battery: "Battery"
        case .cpu: "CPU temperature"
        case .power: "Power use"
        }
    }
}

/// The icons in the menu bar. The cup is a one-click switch, and the others open the panel.
@MainActor
final class MenuBar: NSObject, NSPopoverDelegate {
    enum Item: String { case toggles = "Toggles", cup = "Cup", sensors = "Sensors", battery = "Battery" }

    private(set) var items: [Item: NSStatusItem] = [:]
    let popover = NSPopover()
    private var pictures: [Item: (content: AnyHashable, image: NSImage)] = [:]
    private let model: Model
    private var changes: AnyCancellable?

    init(model: Model) {
        self.model = model
        super.init()
        popover.behavior = .transient  // closes on a click elsewhere
        popover.delegate = self
        update()
        // Published values change just after this is announced, so wait for the next turn.
        changes = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.update() }
    }

    func update() {
        let readings = model.readings
        set(.toggles, image: model.awakeOn ? Icon.awake : Icon.normal, tip: "Toggles")
        set(.cup, image: model.shown.contains(.cup) ? Icon.cup(full: model.awakeOn) : nil, tip: "Keep Mac awake: \(model.awakeDetail)")
        let rows = [model.shown.contains(.cpu) ? readings.cpuText ?? "–" : nil, model.shown.contains(.power) ? readings.wattsText ?? "–" : nil].compactMap { $0 }
        set(.sensors, image: rows.isEmpty ? nil : drawn(.sensors, rows) { Icon.text(rows, widest: model.shown.contains(.power) ? "88.8 W" : "88°") }, tip: "Hottest CPU core and total power use")
        let battery = model.shown.contains(.battery) ? readings.battery : nil
        set(.battery, image: battery.map { battery in drawn(.battery, battery) { Icon.battery(battery) } }, tip: battery.map { "Battery \($0.percent)%. \($0.state)" } ?? "")
    }

    /// Draws again only when the content has changed.
    private func drawn(_ name: Item, _ content: some Hashable, _ draw: () -> NSImage) -> NSImage {
        if let last = pictures[name], last.content == AnyHashable(content) { return last.image }
        let image = draw()
        pictures[name] = (AnyHashable(content), image)
        return image
    }

    private func set(_ name: Item, image: NSImage?, tip: String) {
        guard let image else {
            if let old = items.removeValue(forKey: name) { NSStatusBar.system.removeStatusItem(old) }
            return
        }
        let item = items[name] ?? {
            let new = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            new.autosaveName = name.rawValue  // macOS remembers where it has been dragged to
            new.button?.target = self
            new.button?.action = name == .cup ? #selector(cupClicked) : #selector(clicked)
            items[name] = new
            return new
        }()
        guard let button = item.button else { return }
        if button.image !== image { button.image = image }
        if button.toolTip != tip {
            button.toolTip = tip
            button.setAccessibilityLabel(tip)
        }
    }

    @objc private func cupClicked() { model.setAwake(on: !model.awakeOn) }

    @objc private func clicked(_ button: NSStatusBarButton) {
        if popover.isShown { return popover.performClose(nil) }
        model.panelOpened()
        let content = NSHostingController(rootView: Panel(model: model))
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content
        NSApplication.shared.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
        model.panelClosed()
    }
}
