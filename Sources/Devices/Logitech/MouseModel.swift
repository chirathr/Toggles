/// The Logitech mice on which Toggles changes something. Any other mouse is only asked for its name and battery.
struct MouseModel {
    /// How the names of these mice start.
    let name: String
    let features: [any MouseFeature.Type]

    /// To add a feature, add it to every model that has it.
    static let all = [
        MouseModel(name: "MX Master", features: [
            ThumbButton.self,
        ]),
    ]

    func has(_ feature: any MouseFeature) -> Bool { features.contains { $0 == type(of: feature) } }
}

extension [MouseModel] {
    func model(of name: String) -> MouseModel? { first { name.hasPrefix($0.name) } }
}
