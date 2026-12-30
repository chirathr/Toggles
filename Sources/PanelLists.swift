import SwiftUI

/// The apps using the most, in the panel.
struct TopAppsList: View {
    @ObservedObject var top: TopApps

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
    @ObservedObject var network: NetworkWatch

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
