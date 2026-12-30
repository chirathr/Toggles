import Observation

/// The Sony INZONE headset. Its port is open only while Devices can be seen.
///
/// It is only asked questions (see Headset.swift). If its settings are ever to be changed, those messages belong in a file of their
/// own, and only `set(_:of:)` here should send them, so that nothing is changed unless the user does it.
@MainActor @Observable
final class InzoneDriver: DeviceDriver {
    private(set) var devices: [Device] = []

    private let link: any HeadsetPort
    private var isSeen = false

    init(link: any HeadsetPort = HeadsetLink()) { self.link = link }

    func start() {
        link.onChange = { [weak self] headset in self?.devices = headset.map { [$0.device] } ?? [] }
    }

    func visibilityChanged(from old: Visibility, to now: Visibility) {
        let wasSeen = isSeen
        isSeen = now.shows(.devices)
        if !isSeen { link.close() } else if !wasSeen { link.refresh() }
    }

    func secondPassed() {
        if isSeen { link.refresh() }
    }
}

extension Headset {
    var device: Device {
        Device(id: "inzone", symbol: "headphones", name: "Sony INZONE", detail: detail, battery: .init(percent: percent, charging: charging, isAlwaysCurrent: false))
    }
}
