import Combine
import SwiftUI

/// Things that can be shown in the menu bar. Each is also the name of its setting.
enum BarPart: String, CaseIterable {
    case cup = "cupShown", battery = "batteryShown", cpu = "cpuShown", power = "powerShown", memory = "memoryShown"
}

/// Two items in the menu bar: the readings, which open the panel, and the cup, where a click keeps the Mac awake.
/// They are separate because, in the real menu bar, an item can't reliably tell which part of it was clicked.
@MainActor
final class MenuBar: NSObject, NSPopoverDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let popover = NSPopover()
    private let model: Model
    private var changes: AnyCancellable?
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
        update()
        // Published values change just after this is announced, so wait for the next turn.
        changes = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.update() }
    }

    func update() {
        updateCup()
        guard let button = item.button else { return }
        let readings = model.readings
        let battery = model.shown.contains(.battery) ? readings.battery : nil
        let rows = [model.shown.contains(.cpu) ? readings.cpuText ?? "–" : nil, model.shown.contains(.power) ? readings.wholeWattsText ?? "–" : nil].compactMap { $0 }

        let memory = model.shown.contains(.memory) ? readings.memoryFill(steps: Icon.memorySteps) : nil
        let hasNothing = battery == nil && rows.isEmpty && memory == nil  // then two switches are shown, because something must open the panel

        // Draw again only when something visible has changed.
        let content: [AnyHashable] = [battery?.percent, battery?.source, battery?.time, rows, memory, memory == nil ? nil : readings.pressure, hasNothing && model.awakeOn]
        if content != drawn {
            drawn = content
            var pieces = [battery.map(Icon.battery), rows.isEmpty ? nil : Icon.text(rows, widest: model.shown.contains(.power) ? "88W" : "88°"),
                          memory.map { Icon.memory(fill: $0, readings.pressure) }].compactMap { $0 }
            if hasNothing { pieces = [Icon.switches(awake: model.awakeOn)] }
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
        let tip = ["Toggles", battery.map { "Battery \($0.percent)%. \($0.state)" }, memory.flatMap { _ in readings.memoryText }.map {
            "Memory \($0). \(readings.pressure.text) pressure"
        }].compactMap { $0 }.joined(separator: "\n")
        if button.toolTip != tip {
            button.toolTip = tip
            button.setAccessibilityLabel(tip)
        }
    }

    private func updateCup() {
        guard model.shown.contains(.cup) else {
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
        if cupIsFull != model.awakeOn {
            cupIsFull = model.awakeOn
            item.button?.image = Icon.joined([Icon.cup(full: model.awakeOn)])
        }
        let tip = "Keep Mac awake: \(model.awakeDetail)"
        if item.button?.toolTip != tip {
            item.button?.toolTip = tip
            item.button?.setAccessibilityLabel(tip)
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
