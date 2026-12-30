import Foundation

/// A Bluetooth device with a battery, such as headphones, from any maker. macOS keeps track of these, but mostly shows Apple's.
struct Accessory: Equatable, Identifiable {
    let id: Int
    let name: String
    let percent: Int
    let charging: Bool
    let detail: String?  // the parts, for earbuds
    let symbol: String
    var product: Device.Product?

    /// From macOS's descriptions. A charging case is shown with its earbuds rather than by itself.
    static func list(from sources: [[String: Any]]) -> [Accessory] {
        let present = sources.filter { $0["Type"] as? String == "Accessory Source" && $0["Is Present"] as? Bool != false }
        func isCase(_ source: [String: Any]) -> Bool { source["Part Identifier"] as? String == "Case" }
        func group(_ source: [String: Any]) -> String? { source["Group Identifier"] as? String }

        return present.compactMap { source -> Accessory? in
            guard let id = source["Power Source ID"] as? Int, let name = source["Name"] as? String, !name.isEmpty, let percent = percent(source) else { return nil }
            let family = group(source).map { mine in present.filter { group($0) == mine } } ?? []
            if isCase(source), family.contains(where: { !isCase($0) }) { return nil }

            var parts = (source["Combined Parts"] as? [[String: Any]] ?? []).compactMap { part in
                (part["Part Identifier"] as? String).flatMap { name in Self.percent(part).map { "\(name.prefix(1)) \($0)%" } }
            }
            if !isCase(source), let box = family.first(where: isCase).flatMap(Self.percent) { parts.append("Case \(box)%") }
            let detail = parts.joined(separator: "  ")  // like L 32%  R 30%  Case 100%
            return Accessory(id: id, name: name, percent: percent, charging: source["Is Charging"] as? Bool == true,
                             detail: detail.isEmpty ? nil : detail,
                             symbol: symbol(source["Accessory Category"] as? String ?? ""), product: product(source))
        }
        .sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    private static func percent(_ source: [String: Any]) -> Int? {
        guard let now = source["Current Capacity"] as? Int, case let most = source["Max Capacity"] as? Int ?? 100, (1...10000).contains(most), (0...most).contains(now) else { return nil }
        return now * 100 / most
    }

    /// Some devices give numbers from Bluetooth's own list of makers (source 1), which can't be compared with those from USB's (source 2).
    private static func product(_ source: [String: Any]) -> Device.Product? {
        guard source["Vendor ID Source"] as? Int == 2, let maker = source["Vendor ID"] as? Int, let number = source["Product ID"] as? Int else { return nil }
        return .init(maker: maker, number: number)
    }

    private static func symbol(_ category: String) -> String {
        switch category {
        case "Mouse": "computermouse.fill"
        case "Keyboard": "keyboard.fill"
        case "Trackpad": "rectangle.and.hand.point.up.left.fill"
        case "Game Controller": "gamecontroller.fill"
        case "Headset", "Headphone", "Headphones", "Audio Battery Case": "headphones"
        default: "wave.3.right"
        }
    }
}
