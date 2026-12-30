import Foundation

/// The only things that can ever be written to the sensor chip.
enum FanSetting: Equatable {
    case unlock          // lets anything other than macOS set the fans, on M1 to M4
    case manual(Int)     // per fan: 1 is manual, 0 gives it back to macOS
    case speed(Int)      // per fan, rpm
}

protocol FanChip {
    func value(_ key: String) -> Double?
    /// The chip has no such value. False if it just didn't answer.
    func isMissing(_ key: String) -> Bool
    func write(_ setting: FanSetting, _ value: Double) -> Bool
    func manualMode(_ fan: Int) -> Double?
    func pause(_ seconds: Double)
    func note(_ text: String)  // for the log
    var lastAnswer: String { get }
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
/// Nothing here waits for long, so that the caller can always stop it at once.
final class FanControl<Chip: FanChip> {
    private static var sensors: [String] { SensorChip.cpuCores + SensorChip.gpuCores }
    private let chip: Chip
    private var fans: [(lowest: Double, highest: Double)] = []
    private var smooth = SmoothTemperature()
    private var missed = 0
    private var waits = 0
    private(set) var inControl = false

    init(chip: Chip) { self.chip = chip }

    /// Seconds until the next `step`.
    var pace: Double { inControl ? 2 : 0.25 }

    /// Starts taking over from macOS, which can need a while to let go. Returns false if it can't be done.
    /// Then call `step` at the `pace` above. The fans are ours once `inControl` is true.
    func begin() -> Bool {
        smooth = SmoothTemperature()
        missed = 0
        waits = 0
        inControl = false
        fans = []
        // On another chip some of these are missing, and the hottest part may be one that isn't known here.
        guard !Self.sensors.contains(where: chip.isMissing) else { return gaveUp("this chip isn't known") }
        guard let hottest = hottest(), let count = chip.value("FNum"), (1...4).contains(count) else { return gaveUp("no sensors or fans") }
        for fan in 0..<Int(count) {
            guard let low = chip.value("F\(fan)Mn"), let high = chip.value("F\(fan)Mx"), low >= 500, high > low, high <= 12000 else { return gaveUp("odd limits for fan \(fan)") }
            fans.append((low, high))
        }
        chip.note("taking over \(fans.count) fans at \(Int(hottest)) degrees")
        inControl = setManual(tries: 1)
        if inControl { return step() }
        chip.note("not straight away (\(chip.lastAnswer)), so unlocking")
        return attempt(5, { chip.write(.unlock, 1) }) || gaveUp("couldn't unlock: \(chip.lastAnswer)")
    }

    /// Returns false if it can no longer be sure of what it is doing.
    func step() -> Bool {
        guard !fans.isEmpty else { return false }
        if !inControl {
            // Leave macOS alone for 3 seconds, then keep asking for about 25 more.
            waits += 1
            guard waits > 12, setManual(tries: 1) else { return waits < 100 || gaveUp("macOS kept the fans: \(chip.lastAnswer), modes \(modes)") }
            inControl = true
            chip.note("in control, modes \(modes)")
        }
        guard let hottest = hottest() else {
            missed += 1
            return missed < 3 || gaveUp("the sensors stopped answering")
        }
        missed = 0
        let share = FanCurve.share(at: smooth.add(hottest))
        for (index, fan) in fans.enumerated() {
            // If macOS has taken a fan back, ask once more. If something else really wants it, let it have it.
            guard chip.manualMode(index) == 1 || setManual(tries: 10) else { return gaveUp("lost the fans, modes \(modes)") }
            let speed = (fan.lowest + (fan.highest - fan.lowest) * share).rounded()
            // Compare with what the chip has, not with what was last asked for, because macOS may have changed it.
            // Skip tiny changes, but always go all the way up or down.
            if let now = chip.value("F\(index)Tg"), abs(speed - now) < 100, speed == now || (share > 0 && share < 1) { continue }
            guard attempt(5, { chip.write(.speed(index), speed) }) else { return gaveUp("couldn't set the speed: \(chip.lastAnswer)") }
        }
        return true
    }

    /// Gives the fans back to macOS. Safe to call at any time. Returns true only if macOS certainly has them.
    @discardableResult
    func end() -> Bool {
        fans = []
        inControl = false
        if chip.isMissing("FNum") { return true }  // there are none
        guard let count = chip.value("FNum") else { return gaveUp("can't tell who has the fans: \(chip.lastAnswer)") }
        var worked = true, changed = false
        for fan in 0..<Int(min(max(count, 0), 4)) where !isFree(fan) {
            changed = true
            if attempt(20, { chip.write(.manual(fan), 0) && isFree(fan) }) {
                _ = attempt(5, { chip.write(.speed(fan), 0) })  // macOS sets it from here on
            } else {
                worked = false
                // Nobody may be in charge of it until the next try, so make sure that it cools.
                if let highest = chip.value("F\(fan)Mx") { _ = attempt(5, { chip.write(.speed(fan), highest) }) }
            }
        }
        if let lock = chip.value("Ftst"), lock != 0 {
            changed = true
            if !attempt(20, { chip.write(.unlock, 0) && chip.value("Ftst") == 0 }) { worked = false }
        }
        if changed { chip.note(worked ? "gave the fans back" : "couldn't give the fans back: \(chip.lastAnswer), modes \(modes)") }
        return worked
    }

    private func isFree(_ fan: Int) -> Bool { chip.manualMode(fan).map { $0 != 1 } ?? false }

    private func gaveUp(_ reason: String) -> Bool {
        chip.note("gave up: \(reason)")
        return false
    }

    private var modes: String { (0..<2).map { chip.manualMode($0).map { "\(Int($0))" } ?? "-" }.joined(separator: ",") }

    private func hottest() -> Double? {
        let temperatures = Self.sensors.compactMap(chip.value).filter { $0 > 10 && $0 < 130 }
        return temperatures.count >= 5 ? temperatures.max() : nil  // a few odd sensors aren't enough to go by
    }

    /// The tries are shared by all fans.
    private func setManual(tries: Int) -> Bool {
        attempt(tries) {
            fans.indices.allSatisfy { fan in chip.manualMode(fan) == 1 || (chip.write(.manual(fan), 1) && chip.manualMode(fan) == 1) }
        }
    }

    private func attempt(_ times: Int, _ action: () -> Bool) -> Bool {
        for time in 1...times {
            if action() { return true }
            if time < times { chip.pause(0.1) }
        }
        return false
    }
}
