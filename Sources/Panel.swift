import SwiftUI

/// The panel. Everything sits on one grid: an icon column, then text, with controls along the right edge.
struct Panel: View {
    @ObservedObject var model: Model

    static let iconWidth: CGFloat = 20, iconGap: CGFloat = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("This Mac")
            readings
            Divider()

            row("fan.fill", "Fans", model.fanHelperInstalled ? fanDetail : "Cool mode needs a helper") {
                if model.fanHelperInstalled {
                    Picker("Fans", selection: Binding(get: { model.coolFans }, set: { model.setFans(cool: $0) })) {
                        Text("Auto").tag(false)
                        Text("Cool").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                    Button { model.setUpFanHelper() } label: { Image(systemName: "gearshape.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).help("Reinstall or remove the fan helper").accessibilityLabel("Reinstall or remove the fan helper")
                } else {
                    Button("Install…") { model.setUpFanHelper() }.controlSize(.small)
                }
            }
            Divider()

            heading("Devices")
            if model.receiverMice.isEmpty, model.accessories.isEmpty, model.headset == nil {
                indented { Text("Bluetooth devices with a battery, mice on a Logitech Bolt receiver and Sony INZONE headsets appear here.").detail() }
            }
            ForEach(model.receiverMice) { mouse in
                DeviceRow(symbol: "computermouse.fill", name: mouse.name ?? "Mouse", detail: mouse.connected ? "Connected" : "Asleep or off",
                          percent: mouse.percent, charging: mouse.charging, connected: mouse.connected)
                if mouse.connected, mouse.hasThumbButton { thumbButton }
            }
            ForEach(model.accessories) {
                DeviceRow(symbol: $0.symbol, name: $0.name, detail: $0.detail, percent: $0.percent, charging: $0.charging)
                if model.bluetoothMouse != .none, BluetoothMouse.hasThumbButton($0.name) {
                    thumbButton
                    if model.thumbOn { bluetoothProblem }
                }
            }
            if let headset = model.headset {
                DeviceRow(symbol: "headphones", name: "Sony INZONE", detail: headset.detail,
                          percent: headset.percent, charging: headset.charging, connected: headset.connected)
            }
            Divider()

            row("arrow.up.arrow.down", "Reverse mouse wheel", "The trackpad isn't affected") {
                toggle("Reverse mouse wheel", model.wheelOn) { model.setWheel(on: $0) }
            }
            if model.wheelOn {
                if model.needsPermission { permission } else { tickSize }
            }
            Divider()

            row("cup.and.saucer.fill", "Keep Mac awake", model.awakeOn ? model.awakeDetail : "Stops the screen turning off") {
                toggle("Keep Mac awake", model.awakeOn) { model.setAwake(on: $0) }
            }
            indented {
                HStack {
                    Text("How long")
                    Spacer(minLength: 8)
                    Picker("How long", selection: Binding(get: { model.awakeTime }, set: { model.setAwakeTime($0) })) {
                        ForEach(AwakeTime.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden().controlSize(.small).fixedSize()
                }
            }
            indented {
                HStack {
                    Text("Show cup in menu bar")
                    Spacer(minLength: 8)
                    toggle("Show cup in menu bar", model.shown.contains(.cup)) { model.set(.cup, shown: $0) }
                }
            }
            Divider()

            heading("Readings in menu bar")
            Grid(alignment: .leading, verticalSpacing: 10) {
                GridRow { barSwitch("Battery", .battery); barSwitch("Temperature", .cpu) }
                GridRow { barSwitch("Memory", .memory); barSwitch("Power", .power) }
            }
            Divider()

            row("power", "Start at login", nil) {
                toggle("Start at login", model.startsAtLogin) { model.setStartsAtLogin($0) }
            }
            if let problem = model.loginProblem { warning(problem) }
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

    // MARK: Parts

    /// Four equal, centred columns: the Mac, its memory and its battery.
    @ViewBuilder private var readings: some View {
        let now = model.readings
        HStack(spacing: 6) {
            reading(now.cpuText.map { $0 + "C" }, "CPU")
            reading(now.wattsText, "Power")
            reading(now.memoryText, "Memory")
            reading(now.fansText, "Fans")
        }
        HStack(spacing: 6) {
            reading(now.pressure.text, "Pressure", symbol: "circle.fill", color: Color(nsColor: now.pressure.color), size: 6)
            reading(now.availableText, "Available")
            reading(now.compressedText, "Compressed")
            reading(now.swapText, "Swap")
        }
        if let battery = now.battery {
            HStack(spacing: 6) {
                reading("\(battery.percent)%", battery.shortState, symbol: batterySymbol(percent: battery.percent, charging: battery.charging),
                        color: battery.isLow ? .red : .green)
                reading(battery.charger ?? "None", "Charger")
                reading(battery.health.map { "\($0)%" }, "Health")
                reading(battery.cycles.map(String.init), "Cycles")
            }
        }
    }

    private var thumbButton: some View {
        indented {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Thumb button")
                    Text("Opens Mission Control").detail()
                }
                Spacer(minLength: 8)
                toggle("Thumb button opens Mission Control", model.thumbOn) { model.setThumb(on: $0) }
            }
        }
    }

    @ViewBuilder private var bluetoothProblem: some View {
        if model.bluetoothMouse == .needsPermission {
            VStack(alignment: .leading, spacing: 6) {
                warning("Over Bluetooth, the thumb button needs Input Monitoring.")
                indented { Button("Allow…") { model.allowBluetoothMouse() }.controlSize(.small) }
            }
        } else if model.bluetoothMouse == .failed {
            warning("Couldn't reach the thumb button. Switch the mouse off and on.")
        }
    }

    private var tickSize: some View {
        indented {
            HStack {
                Text("Tick size")
                Spacer(minLength: 8)
                Text(model.linesPerTick == 0 ? "Set by macOS" : model.linesPerTick == 1 ? "1 line" : "\(model.linesPerTick) lines")
                    .monospacedDigit().foregroundStyle(.secondary)
                Stepper("Tick size", value: Binding(get: { model.linesPerTick }, set: { model.setLinesPerTick($0) }), in: 0...10)
                    .labelsHidden().controlSize(.small)
            }
        }
    }

    private var permission: some View {
        VStack(alignment: .leading, spacing: 6) {
            warning("Needs permission. Add Toggles under System & App Protection Override.")
            indented { Button("Open Privacy & Security") { model.openPrivacySettings() }.controlSize(.small) }
        }
    }

    private var fanDetail: String {
        switch model.fanState {
        case .automatic: "Set by macOS"
        case .starting: "Starting…"
        case .cool: "Keeping cool"
        case .failed: "Failed, on Auto"
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
    }

    private func warning(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Self.iconGap) {
            RowIcon("exclamationmark.triangle.fill", color: .orange)
            Text(text).font(.system(size: 10.5)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Lines up with the text of the rows.
    private func indented(@ViewBuilder _ content: () -> some View) -> some View {
        content().padding(.leading, Self.iconWidth + Self.iconGap)
    }

    private func reading(_ value: String?, _ title: String, symbol: String? = nil, color: Color = .green, size: CGFloat = 10.5) -> some View {
        VStack(spacing: 1) {
            HStack(spacing: 3) {
                Text(value ?? "–").monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                if let symbol { Image(systemName: symbol).font(.system(size: size, weight: .medium)).foregroundStyle(color) }
            }
            Text(title).detail().monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func row(_ icon: String, _ title: String, _ detail: String?, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: Self.iconGap) {
            RowIcon(icon)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let detail { Text(detail).detail() }
            }
            Spacer(minLength: 8)
            control()
        }
    }

    private func toggle(_ name: String, _ isOn: Bool, _ set: @escaping (Bool) -> Void) -> some View {
        Toggle(name, isOn: Binding(get: { isOn }, set: set)).labelsHidden().toggleStyle(.switch).controlSize(.mini)
    }

    private func barSwitch(_ name: String, _ part: BarPart) -> some View {
        Toggle(name, isOn: Binding(get: { model.shown.contains(part) }, set: { model.set(part, shown: $0) }))
            .toggleStyle(TickStyle()).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Every icon has the same weight and is centred in the same column.
struct RowIcon: View {
    let name: String
    let color: Color

    init(_ name: String, color: Color = .secondary) {
        self.name = name
        self.color = color
    }

    var body: some View {
        Image(systemName: name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(color).frame(width: Panel.iconWidth)
    }
}

/// A checkbox whose box sits in the icon column.
struct TickStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: Panel.iconGap) {
                RowIcon(configuration.isOn ? "checkmark.square.fill" : "square", color: configuration.isOn ? .accentColor : .secondary)
                configuration.label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

struct DeviceRow: View {
    let symbol: String, name: String, detail: String
    let percent: Int?, charging: Bool
    var connected = true

    var body: some View {
        HStack(spacing: Panel.iconGap) {
            RowIcon(symbol)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).lineLimit(1)
                Text(detail).detail().lineLimit(1)
            }
            Spacer(minLength: 8)
            if percent != nil || charging {  // some devices don't say how full they are while charging
                HStack(spacing: 5) {
                    if let percent { Text("\(percent)%").monospacedDigit() }
                    Image(systemName: batterySymbol(percent: percent ?? 0, charging: charging)).font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle((percent ?? 0) <= 20 && !charging ? Color.red : .green)
                }
            }
        }
        .opacity(connected ? 1 : 0.5)
        .accessibilityElement(children: .combine)
    }
}

private extension Text {
    func detail() -> Text { font(.system(size: 10.5)).foregroundStyle(.secondary) }
}
