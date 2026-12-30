import SwiftUI

/// The pieces that the panel is built from sit on one grid: an icon column, then text, with controls along the right edge.
enum PanelGrid {
    static let iconWidth: CGFloat = 20, iconGap: CGFloat = 8
}

/// Whether a part of the panel is open, and what a click on its title does.
struct Opening {
    let isOpen: Bool
    let toggle: () -> Void

    func button(@ViewBuilder label: () -> some View) -> some View {
        Button(action: toggle) { label().contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityValue(isOpen ? "Open" : "Closed")
    }
}

/// With `opening`, a click on the title shows or hides more.
struct Row<Control: View>: View {
    let icon: String, title: String, detail: String?, opening: Opening?
    @ViewBuilder let control: Control

    init(_ icon: String, _ title: String, _ detail: String?, _ opening: Opening? = nil, @ViewBuilder control: () -> Control) {
        (self.icon, self.title, self.detail, self.opening, self.control) = (icon, title, detail, opening, control())
    }

    var body: some View {
        HStack(spacing: PanelGrid.iconGap) {
            let label = HStack(spacing: PanelGrid.iconGap) {
                RowIcon(icon)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(title).lineLimit(1)
                        if let opening { Chevron(isOpen: opening.isOpen) }
                    }
                    if let detail { Text(detail).detail().lineLimit(1) }
                }
            }
            if let opening { opening.button { label } } else { label }
            Spacer(minLength: 8)
            control
        }
    }
}

/// A title that can be clicked anywhere, with an arrow at the right edge.
struct Opener<Label: View>: View {
    let opening: Opening
    @ViewBuilder let label: Label

    init(_ opening: Opening, @ViewBuilder label: () -> Label) { (self.opening, self.label) = (opening, label()) }

    var body: some View {
        opening.button {
            HStack(spacing: PanelGrid.iconGap) {
                label
                Chevron(isOpen: opening.isOpen)
            }
        }
    }
}

/// A title that opens a section below it. While it is closed, it can say in short what needs attention.
struct PanelSection<Summary: View, Content: View>: View {
    let icon: String, title: String, opening: Opening
    let summary: () -> Summary, content: () -> Content

    init(_ icon: String, _ title: String, _ opening: Opening, @ViewBuilder summary: @escaping () -> Summary = { EmptyView() },
         @ViewBuilder content: @escaping () -> Content) {
        (self.icon, self.title, self.opening, self.summary, self.content) = (icon, title, opening, summary, content)
    }

    var body: some View {
        Opener(opening) {
            RowIcon(icon)
            Text(title)
            Spacer(minLength: 8)
            if !opening.isOpen { summary() }
        }
        if opening.isOpen { content().card() }
    }
}

/// A setting that belongs to the row above it.
struct Option<Control: View>: View {
    let title: String, detail: String?
    @ViewBuilder let control: Control

    init(_ title: String, _ detail: String? = nil, @ViewBuilder control: () -> Control) {
        (self.title, self.detail, self.control) = (title, detail, control())
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let detail { Text(detail).detail().fixedSize() }
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) { control }
        }
        .indented()
    }
}

struct Switch: View {
    let name: String, isOn: Bool, set: (Bool) -> Void

    init(_ name: String, _ isOn: Bool, set: @escaping (Bool) -> Void) { (self.name, self.isOn, self.set) = (name, isOn, set) }

    var body: some View {
        Toggle(name, isOn: Binding(get: { isOn }, set: { set($0) })).labelsHidden().toggleStyle(.switch).controlSize(.mini)
    }
}

struct Heading: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View { Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary) }
}

struct Warning: View {
    let text: String, button: String?, press: () -> Void

    init(_ text: String, button: String? = nil, press: @escaping () -> Void = {}) { (self.text, self.button, self.press) = (text, button, press) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: PanelGrid.iconGap) {
                RowIcon("exclamationmark.triangle.fill", color: .orange)
                Text(text).font(.system(size: 10.5)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if let button { Button(button, action: press).controlSize(.small).indented() }
        }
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
        Image(systemName: name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(color).frame(width: PanelGrid.iconWidth)
    }
}

/// A checkbox whose box sits in the icon column.
struct TickStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: PanelGrid.iconGap) {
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
    /// Lines up with the text of the rows.
    func indented() -> some View { padding(.leading, PanelGrid.iconWidth + PanelGrid.iconGap) }

    /// What a section shows once it is open.
    func card() -> some View {
        padding(9).frame(maxWidth: .infinity, alignment: .leading).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }
}

extension Text {
    func detail() -> Text { font(.system(size: 10.5)).foregroundStyle(.secondary) }
}
