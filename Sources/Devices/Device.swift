/// Everything that the panel shows about a device. The driver that knows the device fills it in.
struct Device: Equatable, Identifiable {
    /// Unique among all devices, so it starts with the kind of device, and the same for as long as the device is there.
    let id: String
    let symbol: String, name: String
    var detail: String?
    var battery = Battery()
    /// Dimmed if not, such as a mouse that is asleep.
    var isReachable = true
    var controls: [DeviceControl] = []
    var problem: Problem?
    var product: Product?
    /// This only adds its controls and problem to the same device from another driver. By itself it isn't listed.
    var isAddition = false

    struct Battery: Equatable {
        var percent: Int?
        var charging = false
        /// False if it is read only while Devices is open. It may be old afterwards, so the closed row doesn't warn about it.
        var isAlwaysCurrent = true

        /// Some devices don't say how full they are while charging.
        var isKnown: Bool { percent != nil || charging }
        var isLow: Bool { !charging && (percent ?? 100) <= 20 }
    }

    struct Problem: Equatable {
        let text: String
        var button: String?
        /// A few words for the closed Devices row, if it matters that much.
        var summary: String?
    }

    /// The maker's and the product's number, from the list that USB uses.
    struct Product: Equatable { let maker: Int, number: Int }

    /// Whether another driver means the same model, by its numbers. If one of them isn't known, the other name has to start with this one.
    func isSameModel(as other: Device) -> Bool {
        if let product, let theirs = other.product { return product == theirs }
        return other.name.lowercased().hasPrefix(name.lowercased())
    }
}

/// Something about a device that can be changed.
struct DeviceControl: Equatable, Identifiable {
    enum Kind: Equatable {
        case `switch`(Bool)
        /// Which one is chosen, counted from 0, and what they are called.
        case choice(Int, of: [String])
        /// Every step is passed on while it is dragged. The panel shows no number, so say what it means in `detail`.
        case slider(Int, in: ClosedRange<Int>)
    }

    /// Unique within the device.
    let id: String
    let title: String
    var detail: String?
    var kind: Kind
}
