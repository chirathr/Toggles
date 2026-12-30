import SwiftUI

/// Two items in the menu bar: the readings, which open the panel, and the cup, where a click keeps the Mac awake.
/// They are separate because, in the real menu bar, an item can't reliably tell which part of it was clicked.
@MainActor
final class MenuBar: NSObject, NSPopoverDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let popover = NSPopover()
    private let model: Model
    private var watcher: Watcher<BarContent>?
    private var drawn: [AnyHashable]?
    private(set) var cup: NSStatusItem?
    private var cupIsFull: Bool?

    init(model: Model) {
        self.model = model
        super.init()
        item.autosaveName = "Toggles"  // macOS remembers where it has been dragged to
        item.button?.target = self
        item.button?.action = #selector(clicked)
        popover.behavior = .transient  // closes on a click elsewhere
        popover.delegate = self
        watcher = Watcher({ BarContent(model.readings, model.awake) }, update: { [weak self] in self?.show($0) })
    }

    private func show(_ now: BarContent) {
        updateCup(now.cup)
        guard let button = item.button else { return }
        let readings = now.readings, battery = readings.battery, memory = readings.memoryFill

        // Draw again only when something visible has changed.
        let content: [AnyHashable] = [battery?.percent, battery?.source, battery?.time, readings.rows, memory, memory == nil ? nil : readings.pressure, now.switches]
        if content != drawn {
            drawn = content
            var pieces = [battery.map(Icon.battery), readings.rows.isEmpty ? nil : Icon.text(readings.rows, widest: readings.showsPower ? "88W" : "88°"),
                          memory.map { Icon.memory(fill: $0, readings.pressure) }].compactMap { $0 }
            if let switches = now.switches { pieces = [Icon.switches(awake: switches)] }
            let oldWidth = button.image?.size.width
            button.image = Icon.joined(pieces)
            if popover.isShown, oldWidth != button.image?.size.width {
                // Keep the open panel centred, once the menu bar has moved the item.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    guard let self, self.popover.isShown, let button = self.item.button else { return }
                    self.popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
                }
            }
        }
        let tip = ["Toggles", battery.map { "Battery \($0.percent)%. \($0.state)" }, readings.memoryText.map {
            "Memory \($0). \(readings.pressure.text) pressure"
        }].compactMap { $0 }.joined(separator: "\n")
        if button.toolTip != tip {
            button.toolTip = tip
            button.setAccessibilityLabel(tip)
        }
    }

    private func updateCup(_ now: (isFull: Bool, tip: String)?) {
        guard let now else {
            cup.map(NSStatusBar.system.removeStatusItem)
            cup = nil
            cupIsFull = nil
            return
        }
        let item = cup ?? {
            let new = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            new.autosaveName = "Cup"
            new.button?.target = self
            new.button?.action = #selector(cupClicked)
            cup = new
            return new
        }()
        if cupIsFull != now.isFull {
            cupIsFull = now.isFull
            item.button?.image = Icon.joined([Icon.cup(full: now.isFull)])
        }
        if item.button?.toolTip != now.tip {
            item.button?.toolTip = now.tip
            item.button?.setAccessibilityLabel(now.tip)
        }
    }

    @objc private func cupClicked() { model.awake.set(on: !model.awake.isOn) }

    @objc private func clicked(_ button: NSStatusBarButton) {
        if popover.isShown { return popover.performClose(nil) }
        model.panelOpened()
        let content = NSHostingController(rootView: Panel(model: model))
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content
        NSApplication.shared.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        let window = popover.contentViewController?.view.window
        window?.makeKey()
        DispatchQueue.main.async { window?.makeFirstResponder(nil) }  // no highlight around the first switch
    }

    func popoverDidClose(_ notification: Notification) {
        guard !popover.isShown else { return }  // opened again while it was closing
        popover.contentViewController = nil
        model.panelClosed()
    }
}
