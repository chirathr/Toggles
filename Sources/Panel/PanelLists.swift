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
                Text(top.wasChanged ? OwnCode.warning : top.failed ? "Couldn't start the helper. Close and open this section." : "Looking…").detail()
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
    let options: (Device) -> Opening

    var body: some View {
        let all = devices.devices
        VStack(alignment: .leading, spacing: 9) {
            if all.isEmpty {
                Text("Bluetooth devices with a battery, mice on a Logitech Bolt receiver and Sony INZONE headsets appear here.").detail()
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(all) { device in
                let options = device.controls.isEmpty ? nil : options(device)
                Row(device.symbol, device.name, device.detail, options) { battery(device.battery) }
                    .opacity(device.isReachable ? 1 : 0.5)
                if let options, options.isOpen {
                    ForEach(device.controls) { control in
                        DeviceOption(control: control) { devices.set($0, of: device) }
                    }
                }
                if let problem = device.problem {
                    Warning(problem.text, button: problem.button) { devices.solveProblem(of: device) }
                }
            }
        }
    }

    @ViewBuilder private func battery(_ battery: Device.Battery) -> some View {
        if battery.isKnown {
            HStack(spacing: 5) {
                if let percent = battery.percent { Text("\(percent)%").monospacedDigit() }
                Image(systemName: batterySymbol(percent: battery.percent ?? 0, charging: battery.charging)).font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(battery.isLow ? Color.red : .green)
            }
        }
    }
}

struct DeviceOption: View {
    let control: DeviceControl
    /// Called with the same control, but with its new value.
    let set: (DeviceControl) -> Void

    var body: some View {
        Option(control.title, control.detail) {
            switch control.kind {
            case .switch(let isOn):
                Switch(name, isOn) { set(to: .switch($0)) }
            case .choice(let chosen, let names):
                Picker(name, selection: Binding(get: { chosen }, set: { set(to: .choice($0, of: names)) })) {
                    ForEach(names.indices, id: \.self) { Text(names[$0]).tag($0) }
                }
                .labelsHidden().controlSize(.small).fixedSize()
            case .slider(let value, let range):
                Slider(value: Binding(get: { Double(value) }, set: { set(to: .slider(Int($0.rounded()), in: range)) }),
                       in: Double(range.lowerBound)...Double(range.upperBound)) { Text(name) }
                    .labelsHidden().controlSize(.small).frame(width: 110)
            }
        }
    }

    /// For VoiceOver.
    private var name: String { [control.title, control.detail].compactMap { $0 }.joined(separator: ", ") }

    private func set(to kind: DeviceControl.Kind) {
        var changed = control
        changed.kind = kind
        set(changed)
    }
}

/// Shown while Devices is closed: what needs attention, or else nothing.
struct DevicesSummary: View {
    let devices: DeviceCenter

    var body: some View {
        switch devices.alert {
        case .problem(let text): Text(text).font(.system(size: 10.5)).foregroundStyle(.orange)
        case .lowBattery(let text): Text(text).font(.system(size: 10.5)).foregroundStyle(.red).lineLimit(1)
        case nil: EmptyView()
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
