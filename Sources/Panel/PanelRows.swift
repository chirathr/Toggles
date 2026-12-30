import SwiftUI

/// Four equal, centred columns: what matters most, and then the details of the memory, fans and battery.
struct ReadingsRows: View {
    let readings: ReadingsFeature
    let details: Opening

    var body: some View {
        let now = readings.now
        Opener(details) {
            Heading("This Mac")
            Spacer(minLength: 8)
        }
        HStack(spacing: 6) {
            Reading(value: now.cpuText.map { $0 + "C" }, title: "CPU")
            Reading(value: now.wattsText, title: "Power")
            Reading(value: now.memoryText, title: "Memory", symbol: "circle.fill", color: Color(nsColor: now.pressure.color), size: 6)
            if let battery = now.battery {
                Reading(value: "\(battery.percent)%", title: battery.shortState, symbol: batterySymbol(percent: battery.percent, charging: battery.charging),
                        color: battery.isLow ? .red : .green)
            }
        }
        if details.isOpen {
            HStack(spacing: 6) {
                Reading(value: now.pressure.text, title: "Pressure")
                Reading(value: now.availableText, title: "Available")
                Reading(value: now.compressedText, title: "Compressed")
                Reading(value: now.swapText, title: "Swap")
            }
            HStack(spacing: 6) {
                Reading(value: now.fansText, title: "Fans")
                if let battery = now.battery {
                    Reading(value: battery.charger ?? "None", title: "Charger")
                    Reading(value: battery.health.map { "\($0)%" }, title: "Health")
                    Reading(value: battery.cycles.map(String.init), title: "Cycles")
                }
            }
        }
    }
}

struct FanRow: View {
    let fans: FanFeature

    @ViewBuilder var body: some View {
        Row("fan.fill", "Fans", !fans.isSupported ? "Cool mode doesn't support this Mac" : fans.helperInstalled ? detail : "Cool mode needs a helper") {
            if !fans.isSupported {
                EmptyView()
            } else if fans.helperInstalled {
                Picker("Fans", selection: Binding(get: { fans.isCool }, set: { fans.set(cool: $0) })) {
                    Text("Auto").tag(false)
                    Text("Cool").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
            } else {
                Button("Install…") { fans.setUpHelper() }.controlSize(.small)
            }
        }
        if fans.wasChanged { Warning(OwnCode.warning) }
    }

    private var detail: String {
        switch fans.state {
        case .automatic: "Set by macOS"
        case .starting: "Starting…"
        case .cool: "Keeping cool"
        case .failed: "Failed, on Auto"
        }
    }
}

struct AwakeRows: View {
    let awake: AwakeFeature
    let options: Opening

    var body: some View {
        Row("cup.and.saucer.fill", "Keep Mac awake", awake.isOn ? awake.detail : "Stops the screen turning off", options) {
            Switch("Keep Mac awake", awake.isOn) { awake.set(on: $0) }
        }
        if options.isOpen {
            Option("How long") {
                Picker("How long", selection: Binding(get: { awake.time }, set: { awake.setTime($0) })) {
                    ForEach(AwakeTime.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().controlSize(.small).fixedSize()
            }
            Option("Stay active", "Moves the pointer") {
                Picker("Stay active", selection: Binding(get: { awake.stayActive }, set: { awake.setStayActive($0) })) {
                    ForEach(StayActiveTime.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().controlSize(.small).fixedSize()
            }
        }
        if awake.stayActiveFailed { Warning("Staying active needs the same permission as the wheel.") }
    }
}

struct WheelRows: View {
    let wheel: WheelFeature
    let options: Opening

    var body: some View {
        Row("arrow.up.arrow.down", "Reverse mouse wheel", nil, options) {
            Switch("Reverse mouse wheel", wheel.isOn) { wheel.set(on: $0) }
        }
        if options.isOpen {
            Option("Tick size") {
                Text(wheel.linesPerTick == 0 ? "Set by macOS" : wheel.linesPerTick == 1 ? "1 line" : "\(wheel.linesPerTick) lines")
                    .monospacedDigit().foregroundStyle(.secondary)
                Stepper("Tick size", value: Binding(get: { wheel.linesPerTick }, set: { wheel.setLinesPerTick($0) }), in: 0...10)
                    .labelsHidden().controlSize(.small)
            }
        }
        if wheel.isOn, wheel.needsPermission {
            Warning("Needs permission. Add Toggles under System & App Protection Override.", button: "Open Privacy & Security") { wheel.openPrivacySettings() }
        }
    }
}
