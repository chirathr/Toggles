import Foundation

/// Things that can be shown in the menu bar. Each is also the name of its setting.
enum BarPart: String, CaseIterable {
    case cup = "cupShown", battery = "batteryShown", cpu = "cpuShown", power = "powerShown", memory = "memoryShown"
}

/// Everything that Toggles remembers. The names must stay as they are, or people lose what they chose.
struct Settings {
    private enum Name: String {
        case wheelOn, thumbOn, linesPerTick, coolFans, awakeMinutes
    }

    private let store: UserDefaults

    init(_ store: UserDefaults = .standard) {
        self.store = store
        store.register(defaults: [Name.wheelOn.rawValue: true, Name.thumbOn.rawValue: true, Name.linesPerTick.rawValue: 3])
        store.register(defaults: Dictionary(uniqueKeysWithValues: BarPart.allCases.map { ($0.rawValue, true) }))
    }

    var wheelOn: Bool {
        get { store.bool(forKey: Name.wheelOn.rawValue) }
        nonmutating set { store.set(newValue, forKey: Name.wheelOn.rawValue) }
    }

    var thumbOn: Bool {
        get { store.bool(forKey: Name.thumbOn.rawValue) }
        nonmutating set { store.set(newValue, forKey: Name.thumbOn.rawValue) }
    }

    /// 0 to 10, whatever is stored. See Flip.swift.
    var linesPerTick: Int {
        get { Self.clamped(store.integer(forKey: Name.linesPerTick.rawValue)) }
        nonmutating set { store.set(Self.clamped(newValue), forKey: Name.linesPerTick.rawValue) }
    }

    var coolFans: Bool {
        get { store.bool(forKey: Name.coolFans.rawValue) }
        nonmutating set { store.set(newValue, forKey: Name.coolFans.rawValue) }
    }

    var awakeTime: AwakeTime {
        get { AwakeTime(rawValue: store.integer(forKey: Name.awakeMinutes.rawValue)) ?? .forever }
        nonmutating set { store.set(newValue.rawValue, forKey: Name.awakeMinutes.rawValue) }
    }

    /// What is in the menu bar.
    var shown: Set<BarPart> { Set(BarPart.allCases.filter { store.bool(forKey: $0.rawValue) }) }

    func set(_ part: BarPart, shown: Bool) { store.set(shown, forKey: part.rawValue) }

    private static func clamped(_ lines: Int) -> Int { min(max(lines, 0), 10) }
}
