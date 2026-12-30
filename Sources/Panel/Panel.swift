import SwiftUI

/// The panel. Each part gets only its own feature, so that a change redraws nothing else.
struct Panel: View {
    let model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ReadingsRows(readings: model.readings, details: opening(.details))
            Divider()

            FanRow(fans: model.fans)
            AwakeRows(awake: model.awake, options: opening(.awake))
            WheelRows(wheel: model.wheel, options: opening(.wheel))
            Divider()

            PanelSection("headphones", "Devices", opening(.devices)) {
                DevicesSummary(devices: model.devices)
            } content: {
                DevicesList(devices: model.devices) { opening(.device($0.name)) }
            }
            PanelSection("chart.bar.fill", "Top apps", opening(.apps)) { TopAppsList(top: model.topApps) }
            PanelSection("network", "Network", opening(.network)) { NetworkList(network: model.network) }
            PanelSection("gearshape.fill", "Settings", opening(.settings)) {
                SettingsList(readings: model.readings, login: model.login, fans: model.fans)
            }
            Divider()

            HStack {
                Text("Quitting turns everything off").detail()
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }.controlSize(.small)
            }
        }
        .font(.system(size: 12))
        .padding(14)
        .frame(width: 290)
    }

    private func opening(_ part: PanelPart) -> Opening {
        Opening(isOpen: model.open.contains(part)) { model.toggle(part) }
    }
}
