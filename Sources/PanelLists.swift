import SwiftUI

/// The apps using the most, in the panel.
struct TopAppsList: View {
    @Bindable var top: TopApps

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Sort by", selection: $top.byMemory) {
                    Text("CPU").tag(false)
                    Text("Memory").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                Spacer()
                Button(top.showsTen ? "Show 5" : "Show 10") { top.showsTen.toggle() }.buttonStyle(.plain).font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
            if let apps = top.shown {
                VStack(alignment: .leading, spacing: 8) { ForEach(apps, content: row) }
                    .contentShape(Rectangle()).onHover { top.isPointedAt = $0 }
            } else {
                Text(top.failed ? "Couldn't start the helper. Close and open this section." : "Looking…").detail()
            }
        }
    }

    @ViewBuilder private func row(_ app: AppUsage) -> some View {
        let state = top.quitting[app.path]
        HStack(spacing: 5) {
            Group {
                if let icon = top.icon(app) { Image(nsImage: icon).resizable().frame(width: 16, height: 16) } else { RowIcon("terminal") }
            }
            .frame(width: 18)
            Text(app.name).lineLimit(1)
            Spacer(minLength: 0)
            switch state {
            case nil:
                Text(app.cpuText).monospacedDigit().foregroundStyle(top.byMemory ? .secondary : .primary).frame(width: 36, alignment: .trailing)
                Text(app.memoryText).monospacedDigit().foregroundStyle(top.byMemory ? .primary : .secondary).frame(width: 46, alignment: .trailing)
            case .asked: Text("Quitting…").detail()
            case .refused: Button("Force quit…") { top.confirm(app, true) }.controlSize(.small)
            case .confirming: EmptyView()
            }
            Button { top.quit(app) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(.tertiary) }
                .buttonStyle(.plain).help("Quit \(app.name)").accessibilityLabel("Quit \(app.name)")
                .opacity(app.canQuit && state == nil ? 1 : 0).disabled(!app.canQuit || state != nil)
        }
        .font(.system(size: 11.5))
        .frame(height: 17)
        if state == .confirming {
            HStack(spacing: 6) {
                Text("Lose unsaved work?").font(.system(size: 10.5)).foregroundStyle(.orange).fixedSize()
                Spacer(minLength: 0)
                Button("Cancel") { top.confirm(app, false) }
                Button("Force quit") { top.forceQuit(app) }
            }
            .controlSize(.small)
        }
    }
}

struct NetworkList: View {
    let network: NetworkWatch

    var body: some View {
        let now = network.readings
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Reading(value: NetworkReadings.text(now.download), title: "Download", symbol: "arrow.down", color: .secondary, size: 9)
                Reading(value: NetworkReadings.text(now.upload), title: "Upload", symbol: "arrow.up", color: .secondary, size: 9)
                Reading(value: now.linkText, title: now.kind ?? "Not connected")
            }
            Divider()
            line("Local IP") { Text(now.address ?? "–").monospacedDigit().textSelection(.enabled).lineLimit(1).minimumScaleFactor(0.7) }
            line("Public IP") { Button("Show in browser") { network.showPublicAddress() }.controlSize(.small) }
        }
    }

    private func line(_ title: String, @ViewBuilder _ value: () -> some View) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            value()
        }
    }
}

struct DevicesList: View {
    let devices: DeviceCenter
    let thumb: Opening

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if devices.receiverMice.isEmpty, devices.accessories.isEmpty, devices.headset == nil {
                Text("Bluetooth devices with a battery, mice on a Logitech Bolt receiver and Sony INZONE headsets appear here.").detail()
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(devices.receiverMice) { mouse in
                let hasButton = mouse.connected && mouse.hasThumbButton
                device("computermouse.fill", mouse.name ?? "Mouse", mouse.connected ? nil : "Asleep or off", mouse.percent, mouse.charging, hasThumbButton: hasButton)
                    .opacity(mouse.connected ? 1 : 0.5)
                if hasButton, thumb.isOpen { thumbButton }
            }
            ForEach(devices.accessories) {
                let hasButton = devices.bluetoothMouse != .none && BluetoothMouse.hasThumbButton($0.name)
                device($0.symbol, $0.name, $0.detail, $0.percent, $0.charging, hasThumbButton: hasButton)
                if hasButton {
                    if thumb.isOpen { thumbButton }
                    if devices.thumbOn { bluetoothProblem }
                }
            }
            if let headset = devices.headset {
                device("headphones", "Sony INZONE", headset.detail, headset.percent, headset.charging)
            }
        }
    }

    private func device(_ symbol: String, _ name: String, _ detail: String?, _ percent: Int?, _ charging: Bool, hasThumbButton: Bool = false) -> some View {
        Row(symbol, name, detail, hasThumbButton ? thumb : nil) {
            if percent != nil || charging {  // some devices don't say how full they are while charging
                HStack(spacing: 5) {
                    if let percent { Text("\(percent)%").monospacedDigit() }
                    Image(systemName: batterySymbol(percent: percent ?? 0, charging: charging)).font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle((percent ?? 0) <= 20 && !charging ? Color.red : .green)
                }
            }
        }
    }

    private var thumbButton: some View {
        Option("Thumb button", "Opens Mission Control") {
            Switch("Thumb button opens Mission Control", devices.thumbOn) { devices.setThumb(on: $0) }
        }
    }

    @ViewBuilder private var bluetoothProblem: some View {
        if devices.bluetoothMouse == .needsPermission {
            VStack(alignment: .leading, spacing: 6) {
                Warning("Over Bluetooth, the thumb button needs Input Monitoring.")
                Button("Allow…") { devices.allowBluetoothMouse() }.controlSize(.small).indented()
            }
        } else if devices.bluetoothMouse == .failed {
            Warning("Couldn't reach the thumb button. Switch the mouse off and on.")
        }
    }
}

/// Shown while Devices is closed: what needs attention, or else nothing.
struct DevicesSummary: View {
    let devices: DeviceCenter

    var body: some View {
        let batteries = devices.receiverMice.filter(\.connected).map { ($0.name ?? "Mouse", $0.percent, $0.charging) } + devices.accessories.map { ($0.name, $0.percent, $0.charging) }
        if devices.thumbOn, devices.bluetoothMouse == .needsPermission {
            Text("Needs permission").font(.system(size: 10.5)).foregroundStyle(.orange)
        } else if let low = batteries.filter({ !$0.2 && ($0.1 ?? 100) <= 20 }).min(by: { $0.1! < $1.1! }) {
            Text("\(low.0) \(low.1!)%").font(.system(size: 10.5)).foregroundStyle(.red).lineLimit(1)
        }
    }
}

struct SettingsList: View {
    let readings: ReadingsFeature, login: LoginFeature, fans: FanFeature

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Heading("Show in menu bar")
            Grid(alignment: .leading, verticalSpacing: 8) {
                GridRow { barSwitch("Battery", .battery); barSwitch("Temperature", .cpu) }
                GridRow { barSwitch("Memory", .memory); barSwitch("Power", .power) }
                GridRow { barSwitch("Cup", .cup) }
            }
            Divider()
            Row("power", "Start at login", nil) {
                Switch("Start at login", login.isOn) { login.set(on: $0) }
            }
            if let problem = login.problem { Warning(problem) }
            if fans.helperInstalled {
                Row("fan.fill", "Fan helper", nil) { Button("Reinstall or remove…") { fans.setUpHelper() }.controlSize(.small) }
            }
        }
    }

    private func barSwitch(_ name: String, _ part: BarPart) -> some View {
        Toggle(name, isOn: Binding(get: { readings.shown.contains(part) }, set: { readings.set(part, shown: $0) }))
            .toggleStyle(TickStyle()).frame(maxWidth: .infinity, alignment: .leading)
    }
}
