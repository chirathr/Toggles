import SwiftUI

struct Panel: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("This Mac")
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow { reading("thermometer.medium", "Hottest CPU", model.readings.cpuText.map { $0 + "C" }); reading("bolt", "Power use", model.readings.wattsText) }
                GridRow { reading("fan", "Fans", model.readings.fansText); reading("memorychip", "Memory", model.readings.memoryText) }
            }
            if let battery = model.readings.battery { batteryRow(battery) }

            Divider()
            heading("Mice")
            if model.mice.known.isEmpty {
                Text("No mouse found on a Logitech Bolt receiver. Move the mouse to wake it.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.mice.known) { MouseRow(mouse: $0) }

            Divider()
            row("arrow.up.arrow.down", "Reverse mouse wheel", "The trackpad isn't affected") {
                Toggle("Reverse mouse wheel", isOn: Binding(get: { model.wheelOn }, set: { model.setWheel(on: $0) }))
            }
            if model.wheelOn {
                if model.needsPermission {
                    VStack(alignment: .leading, spacing: 6) {
                        warning("Needs permission: Privacy & Security → System & App Protection Override → + → Toggles.")
                        Button("Open Privacy & Security") { model.openPrivacySettings() }.controlSize(.small)
                    }
                    .padding(.leading, 30)
                } else {
                    Stepper(value: Binding(get: { model.linesPerTick }, set: { model.setLinesPerTick($0) }), in: 0...10) {
                        Text(tickSize).font(.callout).monospacedDigit()
                    }
                    .controlSize(.small)
                    .padding(.leading, 30)
                }
            }
            row("hand.point.up.left", "MX Master thumb button", "Opens Mission Control") {
                Toggle("MX Master thumb button", isOn: Binding(get: { model.thumbOn }, set: { model.setThumb(on: $0) }))
            }

            Divider()
            row("cup.and.saucer", "Keep Mac awake", model.awakeOn ? model.awakeDetail : "Stops the screen turning off") {
                Toggle("Keep Mac awake", isOn: Binding(get: { model.awakeOn }, set: { model.setAwake(on: $0) }))
            }
            Picker("How long", selection: Binding(get: { model.awakeTime }, set: { model.setAwakeTime($0) })) {
                ForEach(AwakeTime.allCases) { Text($0.label).tag($0) }
            }
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()
            .padding(.leading, 30)

            Divider()
            heading("Show in menu bar")
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                GridRow { barSwitch(.cup); barSwitch(.battery) }
                GridRow { barSwitch(.cpu); barSwitch(.power) }
            }

            Divider()
            row("power", "Start at login", nil) {
                Toggle("Start at login", isOn: Binding(get: { model.startsAtLogin }, set: { model.setStartsAtLogin($0) }))
            }
            if let problem = model.loginProblem { warning(problem) }

            Divider()
            HStack {
                Text("Quitting turns everything off").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }.controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private var tickSize: String {
        switch model.linesPerTick {
        case 0: "Tick size: set by macOS"
        case 1: "Tick size: 1 line"
        default: "Tick size: \(model.linesPerTick) lines"
        }
    }

    private func reading(_ icon: String, _ title: String, _ value: String?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).frame(width: 20).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(value ?? "–").monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func batteryRow(_ battery: MacBattery) -> some View {
        HStack(spacing: 10) {
            Image(systemName: batterySymbol(percent: battery.percent, charging: battery.charging)).frame(width: 20)
                .foregroundStyle(battery.isLow ? Color.red : .green)
            VStack(alignment: .leading, spacing: 1) {
                Text(battery.source == .holding ? battery.state : "\(battery.percent)% · \(battery.state)").monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                if let details = battery.details { Text(details).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            if let charger = battery.charger {
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(charger).monospacedDigit()
                    Text("Charger").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func barSwitch(_ part: BarPart) -> some View {
        Toggle(part.label, isOn: Binding(get: { model.shown.contains(part) }, set: { model.set(part, shown: $0) }))
            .toggleStyle(.checkbox)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ icon: String, _ title: String, _ detail: String?, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).frame(width: 20).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            control().labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

struct MouseRow: View {
    let mouse: Mouse

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: mouse.connected ? "computermouse.fill" : "computermouse").frame(width: 20)
                .foregroundStyle(mouse.connected ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(mouse.name ?? "Mouse").lineLimit(1)
                Text(mouse.connected ? "Connected" : "Asleep or off").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let percent = mouse.percent {
                HStack(spacing: 4) {
                    Text("\(percent)%").monospacedDigit()
                    Image(systemName: batterySymbol(percent: percent, charging: mouse.charging))
                }
                .foregroundStyle(percent <= 20 && !mouse.charging ? Color.red : .primary)
            }
        }
        .opacity(mouse.connected ? 1 : 0.6)
        .accessibilityElement(children: .combine)
    }
}
