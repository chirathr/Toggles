import Combine
import SwiftUI

/// Things that can be shown in the menu bar. Each is also the name of its setting.
enum BarPart: String, CaseIterable, Identifiable {
    case cup = "cupShown", battery = "batteryShown", cpu = "cpuShown", power = "powerShown"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .cup: "Coffee cup"
        case .battery: "Battery"
        case .cpu: "Temperature"
        case .power: "Power use"
        }
    }
}

/// The item in the menu bar. Clicking the cup keeps the Mac awake, and clicking the rest opens the panel.
/// It is one item because macOS puts wide gaps between separate ones.
@MainActor
final class MenuBar: NSObject, NSPopoverDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let popover = NSPopover()
    private let model: Model
    private var changes: AnyCancellable?
    private var drawn: [AnyHashable]?
    private var cupWidth: CGFloat = 0  // 0 when it is hidden

    init(model: Model) {
        self.model = model
        super.init()
        item.autosaveName = "Toggles"  // macOS remembers where it has been dragged to
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        popover.behavior = .transient  // closes on a click elsewhere
        popover.delegate = self
        update()
        // Published values change just after this is announced, so wait for the next turn.
        changes = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.update() }
    }

    func update() {
        guard let button = item.button else { return }
        let readings = model.readings
        let battery = model.shown.contains(.battery) ? readings.battery : nil
        let rows = [model.shown.contains(.cpu) ? readings.cpuText ?? "–" : nil, model.shown.contains(.power) ? readings.wattsText ?? "–" : nil].compactMap { $0 }
        let hasCup = model.shown.contains(.cup)

        // Draw again only when something visible has changed.
        let content: [AnyHashable] = [battery?.percent, battery?.source, battery?.time, rows, hasCup, model.awakeOn]
        if content != drawn {
            drawn = content
            var pieces = [battery.map(Icon.battery), rows.isEmpty ? nil : Icon.text(rows, widest: model.shown.contains(.power) ? "88.8W" : "88°")].compactMap { $0 }
            if pieces.isEmpty { pieces = [Icon.switches(awake: model.awakeOn)] }  // something must open the panel
            let cup = Icon.cup(full: model.awakeOn)
            if hasCup { pieces.append(cup) }
            cupWidth = hasCup ? cup.width : 0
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
        let tip = [battery.map { "Battery \($0.percent)%. \($0.state)" }, "Keep Mac awake: \(model.awakeDetail)"].compactMap { $0 }.joined(separator: "\n")
        if button.toolTip != tip {
            button.toolTip = tip
            button.setAccessibilityLabel("Toggles. \(tip)")
        }
    }

    /// The cup is at the right end of the picture, which is centred in its window.
    /// Its area also takes half the gap before it and the margin after it.
    func isCup(at x: CGFloat, windowWidth: CGFloat) -> Bool {
        guard cupWidth > 0, let image = item.button?.image else { return false }
        return x >= (windowWidth + image.size.width) / 2 - cupWidth - Icon.gap / 2
    }

    @objc private func clicked(_ button: NSStatusBarButton) {
        // Uses the window that was clicked, because each screen has its own copy of the item.
        if let event = NSApplication.shared.currentEvent, event.type == .leftMouseUp, let window = event.window,
           isCup(at: event.locationInWindow.x, windowWidth: window.frame.width) {
            model.setAwake(on: !model.awakeOn)
        } else {
            togglePanel(from: button)
        }
    }

    private func togglePanel(from button: NSStatusBarButton) {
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
        popover.contentViewController = nil
        model.panelClosed()
    }
}
