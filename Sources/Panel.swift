import SwiftUI

/// The panel. Everything sits on one grid: an icon column, then text, with controls along the right edge.
struct Panel: View {
    @ObservedObject var model: Model

    static let iconWidth: CGFloat = 20, iconGap: CGFloat = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            opener(.details) { heading("This Mac") }
            readings
            Divider()

            row("fan.fill", "Fans", model.fanHelperInstalled ? fanDetail : "Cool mode needs a helper") {
                if model.fanHelperInstalled {
                    Picker("Fans", selection: Binding(get: { model.coolFans }, set: { model.setFans(cool: $0) })) {
                        Text("Auto").tag(false)
                        Text("Cool").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                } else {
                    Button("Install…") { model.setUpFanHelper() }.controlSize(.small)
                }
            }
            row("cup.and.saucer.fill", "Keep Mac awake", model.awakeOn ? model.awakeDetail : "Stops the screen turning off", .awake) {
                toggle("Keep Mac awake", model.awakeOn) { model.setAwake(on: $0) }
            }
            if model.open.contains(.awake) { awakeOptions }
            if model.stayActiveFailed { warning("Staying active needs the same permission as the wheel.") }
            row("arrow.up.arrow.down", "Reverse mouse wheel", nil, .wheel) {
                toggle("Reverse mouse wheel", model.wheelOn) { model.setWheel(on: $0) }
            }
            if model.open.contains(.wheel) { tickSize }
            if model.wheelOn, model.needsPermission { permission }
            Divider()

            section(.devices, "headphones", "Devices") { lowBattery }
            if model.open.contains(.devices) { devices.card() }
            section(.apps, "chart.bar.fill", "Top apps")
            if model.open.contains(.apps) { TopAppsList(top: model.topApps).card() }
            section(.network, "network", "Network")
            if model.open.contains(.network) { NetworkList(network: model.network).card() }
            section(.settings, "gearshape.fill", "Settings")
            if model.open.contains(.settings) { settings.card() }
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

    /// Four equal, centred columns: what matters most, and then the details of the memory, fans and battery.
    @ViewBuilder private var readings: some View {
        let now = model.readings
        HStack(spacing: 6) {
            reading(now.cpuText.map { $0 + "C" }, "CPU")
            reading(now.wattsText, "Power")
            reading(now.memoryText, "Memory", symbol: "circle.fill", color: Color(nsColor: now.pressure.color), size: 6)
            if let battery = now.battery {
                reading("\(battery.percent)%", battery.shortState, symbol: batterySymbol(percent: battery.percent, charging: battery.charging),
                        color: battery.isLow ? .red : .green)
            }
        }
        if model.open.contains(.details) {
            HStack(spacing: 6) {
                reading(now.pressure.text, "Pressure")
                reading(now.availableText, "Available")
                reading(now.compressedText, "Compressed")
                reading(now.swapText, "Swap")
            }
            HStack(spacing: 6) {
                reading(now.fansText, "Fans")
                if let battery = now.battery {
                    reading(battery.charger ?? "None", "Charger")
                    reading(battery.health.map { "\($0)%" }, "Health")
                    reading(battery.cycles.map(String.init), "Cycles")
                }
            }
        }
    }

    @ViewBuilder private var awakeOptions: some View {
        option("How long") {
            Picker("How long", selection: Binding(get: { model.awakeTime }, set: { model.setAwakeTime($0) })) {
                ForEach(AwakeTime.allCases) { Text($0.label).tag($0) }
            }
            .labelsHidden().controlSize(.small).fixedSize()
        }
        option("Stay active", "Moves the pointer") {
            Picker("Stay active", selection: Binding(get: { model.stayActive }, set: { model.setStayActive($0) })) {
                ForEach(StayActiveTime.allCases) { Text($0.label).tag($0) }
            }
            .labelsHidden().controlSize(.small).fixedSize()
        }
    }

    private var tickSize: some View {
        option("Tick size") {
            Text(model.linesPerTick == 0 ? "Set by macOS" : model.linesPerTick == 1 ? "1 line" : "\(model.linesPerTick) lines")
                .monospacedDigit().foregroundStyle(.secondary)
            Stepper("Tick size", value: Binding(get: { model.linesPerTick }, set: { model.setLinesPerTick($0) }), in: 0...10)
                .labelsHidden().controlSize(.small)
        }
    }

    private var permission: some View {
        VStack(alignment: .leading, spacing: 6) {
            warning("Needs permission. Add Toggles under System & App Protection Override.")
            indented { Button("Open Privacy & Security") { model.openPrivacySettings() }.controlSize(.small) }
        }
    }

    // MARK: Devices

    private var devices: some View {
        VStack(alignment: .leading, spacing: 9) {
            if model.receiverMice.isEmpty, model.accessories.isEmpty, model.headset == nil {
                Text("Bluetooth devices with a battery, mice on a Logitech Bolt receiver and Sony INZONE headsets appear here.").detail()
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.receiverMice) { mouse in
                let hasButton = mouse.connected && mouse.hasThumbButton
                device("computermouse.fill", mouse.name ?? "Mouse", mouse.connected ? nil : "Asleep or off", mouse.percent, mouse.charging, hasThumbButton: hasButton)
                    .opacity(mouse.connected ? 1 : 0.5)
                if hasButton, model.open.contains(.thumb) { thumbButton }
            }
            ForEach(model.accessories) {
                let hasButton = model.bluetoothMouse != .none && BluetoothMouse.hasThumbButton($0.name)
                device($0.symbol, $0.name, $0.detail, $0.percent, $0.charging, hasThumbButton: hasButton)
                if hasButton {
                    if model.open.contains(.thumb) { thumbButton }
                    if model.thumbOn { bluetoothProblem }
                }
            }
            if let headset = model.headset {
                device("headphones", "Sony INZONE", headset.detail, headset.percent, headset.charging)
            }
        }
    }

    private func device(_ symbol: String, _ name: String, _ detail: String?, _ percent: Int?, _ charging: Bool, hasThumbButton: Bool = false) -> some View {
        row(symbol, name, detail, hasThumbButton ? .thumb : nil) {
            if percent != nil || charging {  // some devices don't say how full they are while charging
                HStack(spacing: 5) {
                    if let percent { Text("\(percent)%").monospacedDigit() }
                    Image(systemName: batterySymbol(percent: percent ?? 0, charging: charging)).font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle((percent ?? 0) <= 20 && !charging ? Color.red : .green)
                }
            }
        }
    }

    /// Shown while Devices is closed: what needs attention, or else nothing.
    @ViewBuilder private var lowBattery: some View {
        let batteries = model.receiverMice.filter(\.connected).map { ($0.name ?? "Mouse", $0.percent, $0.charging) } + model.accessories.map { ($0.name, $0.percent, $0.charging) }
        if !model.open.contains(.devices) {
            if model.thumbOn, model.bluetoothMouse == .needsPermission {
                Text("Needs permission").font(.system(size: 10.5)).foregroundStyle(.orange)
            } else if let low = batteries.filter({ !$0.2 && ($0.1 ?? 100) <= 20 }).min(by: { $0.1! < $1.1! }) {
                Text("\(low.0) \(low.1!)%").font(.system(size: 10.5)).foregroundStyle(.red).lineLimit(1)
            }
        }
    }

    private var thumbButton: some View {
        option("Thumb button", "Opens Mission Control") {
            toggle("Thumb button opens Mission Control", model.thumbOn) { model.setThumb(on: $0) }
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

    // MARK: Settings

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("Show in menu bar")
            Grid(alignment: .leading, verticalSpacing: 8) {
                GridRow { barSwitch("Battery", .battery); barSwitch("Temperature", .cpu) }
                GridRow { barSwitch("Memory", .memory); barSwitch("Power", .power) }
                GridRow { barSwitch("Cup", .cup) }
            }
            Divider()
            row("power", "Start at login", nil) {
                toggle("Start at login", model.startsAtLogin) { model.setStartsAtLogin($0) }
            }
            if let problem = model.loginProblem { warning(problem) }
            if model.fanHelperInstalled {
                row("fan.fill", "Fan helper", nil) { Button("Reinstall or remove…") { model.setUpFanHelper() }.controlSize(.small) }
            }
        }
    }

    // MARK: Pieces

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
        Reading(value: value, title: title, symbol: symbol, color: color, size: size)
    }

    /// With `opens`, a click on the title shows or hides more.
    private func row(_ icon: String, _ title: String, _ detail: String?, _ opens: PanelPart? = nil, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: Self.iconGap) {
            let label = HStack(spacing: Self.iconGap) {
                RowIcon(icon)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(title).lineLimit(1)
                        if let opens { Chevron(isOpen: model.open.contains(opens)) }
                    }
                    if let detail { Text(detail).detail().lineLimit(1) }
                }
            }
            if let opens { button(opens) { label } } else { label }
            Spacer(minLength: 8)
            control()
        }
    }

    /// A row that opens one of the sections. The whole row can be clicked.
    private func section(_ part: PanelPart, _ icon: String, _ title: String, @ViewBuilder summary: () -> some View = { EmptyView() }) -> some View {
        opener(part) {
            RowIcon(icon)
            Text(title)
            Spacer(minLength: 8)
            summary()
        }
    }

    private func opener(_ part: PanelPart, @ViewBuilder label: () -> some View) -> some View {
        button(part) {
            HStack(spacing: Self.iconGap) {
                label()
                if !part.isSection { Spacer(minLength: 8) }
                Chevron(isOpen: model.open.contains(part))
            }
        }
    }

    private func button(_ part: PanelPart, @ViewBuilder label: () -> some View) -> some View {
        Button { model.toggle(part) } label: { label().contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityValue(model.open.contains(part) ? "Open" : "Closed")
    }

    /// A setting that belongs to the row above it.
    private func option(_ title: String, _ detail: String? = nil, @ViewBuilder control: () -> some View) -> some View {
        indented {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    if let detail { Text(detail).detail().fixedSize() }
                }
                Spacer(minLength: 8)
                HStack(spacing: 8) { control() }
            }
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

struct Chevron: View {
    let isOpen: Bool

    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .bold)).foregroundStyle(.tertiary).rotationEffect(.degrees(isOpen ? 90 : 0))
    }
}

/// A number with its name below it.
struct Reading: View {
    let value: String?, title: String
    var symbol: String?
    var color = Color.green
    var size: CGFloat = 10.5

    var body: some View {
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
}

extension View {
    /// What a section shows once it is open.
    func card() -> some View {
        padding(9).frame(maxWidth: .infinity, alignment: .leading).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }
}

extension Text {
    func detail() -> Text { font(.system(size: 10.5)).foregroundStyle(.secondary) }
}
