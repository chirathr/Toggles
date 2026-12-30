import Foundation

/// The only things that can ever be written to the sensor chip.
enum FanSetting: Equatable {
    case unlock          // lets anything other than macOS set the fans, on M1 to M4
    case manual(Int)     // per fan: 1 is manual, 0 gives it back to macOS
    case speed(Int)      // per fan, rpm
}

protocol FanChip {
    func value(_ key: String) -> Double?
    func write(_ setting: FanSetting, _ value: Double) -> Bool
    func manualMode(_ fan: Int) -> Double?
    func pause(_ seconds: Double)
}

/// Cool: always at least the lowest speed, and full speed well before macOS would choose it.
enum FanCurve {
    static let cool: [(temperature: Double, share: Double)] = [(55, 0), (65, 0.35), (75, 0.7), (85, 1)]

    /// From 0 (the fan's lowest speed) to 1 (its highest).
    static func share(at temperature: Double) -> Double {
        guard temperature > cool[0].temperature else { return 0 }
        for (low, high) in zip(cool, cool.dropFirst()) where temperature < high.temperature {
            return low.share + (high.share - low.share) * (temperature - low.temperature) / (high.temperature - low.temperature)
        }
        return 1
    }
}

/// Follows the temperature up within seconds, but down slowly, so that the fans don't keep changing pitch.
struct SmoothTemperature {
    private(set) var value: Double?

    mutating func add(_ new: Double) -> Double {
        guard let old = value, new < 90 else { value = new; return new }  // no waiting when it is really hot
        let now = new > old ? old + (new - old) * 0.4 : max(new, old - 0.5)
        value = now
        return now
    }
}

/// Runs the fans in Cool mode. Whenever anything is in doubt, it says so, and the caller gives the fans back to macOS.
final class FanControl<Chip: FanChip> {
    private struct Fan { let lowest, highest: Double; var speed = 0.0 }

    private let chip: Chip
    private var fans: [Fan] = []
    private var smooth = SmoothTemperature()
    private var missed = 0

    init(chip: Chip) { self.chip = chip }

    /// Takes over from macOS. Returns whether it worked.
    func begin() -> Bool {
        smooth = SmoothTemperature()
        missed = 0
        fans = []
        guard hottest() != nil, let count = chip.value("FNum"), (1...4).contains(count) else { return false }
        for fan in 0..<Int(count) {
            guard let low = chip.value("F\(fan)Mn"), let high = chip.value("F\(fan)Mx"), low >= 500, high > low, high <= 12000 else { return false }
            fans.append(Fan(lowest: low, highest: high))
        }
        if !setManual(attempts: 1) {
            guard attempt(20, { chip.write(.unlock, 1) }) else { return false }
            chip.pause(3)  // macOS needs a moment to let go
            guard setManual(attempts: 100) else { return false }
        }
        return step()
    }

    /// Call every 2 seconds. Returns false if it can no longer be sure of what it is doing.
    func step() -> Bool {
        guard !fans.isEmpty else { return false }
        guard let hottest = hottest() else {
            missed += 1
            return missed < 3
        }
        missed = 0
        let share = FanCurve.share(at: smooth.add(hottest))
        for index in fans.indices {
            guard chip.manualMode(index) == 1 else { return false }  // something else has taken over
            let fan = fans[index]
            let speed = (fan.lowest + (fan.highest - fan.lowest) * share).rounded()
            // Skip tiny changes, but always go all the way up or down.
            guard abs(speed - fan.speed) >= 100 || (speed != fan.speed && (share == 0 || share == 1)) else { continue }
            guard attempt(5, { chip.write(.speed(index), speed) }) else { return false }
            fans[index].speed = speed
        }
        return true
    }

    /// Gives the fans back to macOS. Safe to call at any time.
    @discardableResult
    func end() -> Bool {
        fans = []
        var worked = true
        for fan in 0..<Int(min(max(chip.value("FNum") ?? 0, 0), 4)) where chip.manualMode(fan) == 1 {
            if !attempt(20, { chip.write(.manual(fan), 0) }) { worked = false }
            _ = attempt(5, { chip.write(.speed(fan), 0) })
        }
        if let lock = chip.value("Ftst"), lock != 0, !attempt(20, { chip.write(.unlock, 0) }) { worked = false }
        return worked
    }

    private func hottest() -> Double? {
        let temperatures = (SensorChip.cpuCores + SensorChip.gpuCores).compactMap(chip.value).filter { $0 > 10 && $0 < 130 }
        return temperatures.count >= 5 ? temperatures.max() : nil  // a few odd sensors aren't enough to go by
    }

    private func setManual(attempts: Int) -> Bool {
        fans.indices.allSatisfy { fan in attempt(attempts, { chip.write(.manual(fan), 1) }) && chip.manualMode(fan) == 1 }
    }

    private func attempt(_ times: Int, _ action: () -> Bool) -> Bool {
        for time in 1...times {
            if action() { return true }
            if time < times { chip.pause(0.1) }
        }
        return false
    }
}
