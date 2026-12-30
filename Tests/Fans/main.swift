import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }

/// Behaves like an M3 Pro: manual mode is refused until it has been unlocked for a while.
final class FakeChip: FanChip {
    var values: [String: Double] = ["FNum": 2, "Ftst": 0, "F0Mn": 2317, "F0Mx": 6800, "F1Mn": 2317, "F1Mx": 6800]
    var mode: [Double] = [3, 3], speed: [Double] = [0, 0], waited = 0.0, blocked = 0.0, silent = false, letsGoAfter = 2.0, broken = false, keepsManual = false, missing: Set<String> = [], stubborn = false, notes: [String] = [], writes = 0
    init() { heat(50) }
    func heat(_ t: Double?) { for k in SensorChip.cpuCores + SensorChip.gpuCores { values[k] = t.map { $0 - 5 } }; values["Tf14"] = t }
    func isMissing(_ key: String) -> Bool { !silent && missing.contains(key) }
    func value(_ key: String) -> Double? { silent || missing.contains(key) ? nil : key == "F0Tg" ? speed[0] : key == "F1Tg" ? speed[1] : values[key] }
    func manualMode(_ fan: Int) -> Double? { silent ? nil : mode[fan] }
    func note(_ text: String) { notes.append(text) }
    var lastAnswer: String { "fake" }
    func pause(_ s: Double) { blocked += s; pass(s) }
    func pass(_ s: Double) { if values["Ftst"] == 1 { waited += s } }
    func write(_ setting: FanSetting, _ value: Double) -> Bool {
        writes += 1
        if broken || silent { return false }
        switch setting {
        case .unlock: values["Ftst"] = value; if value == 0, !keepsManual { mode = [3, 3]; waited = 0 }; return true
        case .manual(let f): if value == 0 && keepsManual { return false }; if value == 1 && (stubborn || values["Ftst"] != 1 || waited < letsGoAfter) { return false }; mode[f] = value; return true
        case .speed(let f): speed[f] = value; return true
        }
    }
    var isAutomatic: Bool { mode.allSatisfy { $0 != 1 } && values["Ftst"] == 0 }
}

/// What the helper does: steps at the right pace until it is in control or has failed.
func takeOver(_ fans: FanControl<FakeChip>, _ chip: FakeChip) -> Bool {
    guard fans.begin() else { return false }
    while !fans.inControl { chip.pass(fans.pace); if !fans.step() { return false } }
    return true
}

check(FanCurve.share(at: 20) == 0 && FanCurve.share(at: 55) == 0 && FanCurve.share(at: 85) == 1 && FanCurve.share(at: 110) == 1, "lowest when cool, full from 85°")
check(abs(FanCurve.share(at: 70) - 0.525) < 0.001, "in between it follows the line")
check((0..<130).allSatisfy { FanCurve.share(at: Double($0 + 1)) >= FanCurve.share(at: Double($0)) }, "hotter never means slower")
var s = SmoothTemperature()
check(s.add(50) == 50 && s.add(60) == 54 && s.add(40) == 53.5 && s.add(95) == 95, "up quickly, down slowly, at once when hot")

let chip = FakeChip(), fans = FanControl(chip: chip)
check(takeOver(fans, chip) && chip.mode == [1, 1] && chip.speed == [2317, 2317], "takes over at the lowest speed")
check(fans.pace == 2, "then checks every 2 seconds")
chip.heat(80); for _ in 1...15 { _ = fans.step() }
check(chip.speed[0] > 5800 && chip.speed[0] < 6300 && chip.speed[0] == chip.speed[1], "speeds up with the GPU")
chip.heat(95); check(fans.step() && chip.speed == [6800, 6800], "full speed at once when hot")
let before = chip.writes; for _ in 1...10 { _ = fans.step() }
check(chip.writes == before, "writes nothing when nothing changes")
chip.heat(45); _ = fans.step(); check(chip.speed[0] == 6800, "doesn't drop at once")
for _ in 1...200 { _ = fans.step() }
check(chip.speed == [2317, 2317], "slows down in the end")
check(fans.end() && chip.isAutomatic, "gives the fans back")
check(!fans.step(), "does nothing afterwards")

check(takeOver(fans, chip), "can start again")
chip.heat(nil); check(fans.step() && fans.step() && !fans.step(), "gives up when the sensors stop answering")
_ = fans.end(); check(chip.isAutomatic && !fans.begin() && chip.isAutomatic, "won't start without sensors")
chip.heat(50); _ = takeOver(fans, chip); chip.mode = [3, 1]; chip.speed = [0, 2317]
check(fans.step() && chip.mode == [1, 1] && chip.speed == [2317, 2317], "asks again if macOS takes a fan back, and sets its speed")
chip.speed = [2317, 5000]; check(fans.step() && chip.speed == [2317, 2317], "corrects a speed that something else has changed")
chip.mode = [3, 3]; chip.stubborn = true
check(!fans.step() && chip.notes.last!.contains("lost the fans"), "lets go when something else really wants them, and says why")
chip.stubborn = false
_ = fans.end()
chip.letsGoAfter = 20; chip.blocked = 0
check(takeOver(fans, chip) && chip.blocked < 0.5, "waits over 20 seconds for macOS to let go, without blocking"); _ = fans.end()
chip.letsGoAfter = 1000; check(!takeOver(fans, chip) && chip.blocked < 0.5, "gives up if macOS won't let go"); _ = fans.end()
check(chip.isAutomatic, "and leaves macOS in charge")
_ = fans.begin(); check(!fans.inControl && fans.step() && fans.end() && chip.isAutomatic, "can stop while still taking over")
chip.letsGoAfter = 2; _ = takeOver(fans, chip)
chip.broken = true; check(!fans.end() && !chip.isAutomatic, "says so if the fans couldn't be given back"); chip.broken = false
chip.silent = true; check(!fans.end(), "or if the chip doesn't answer"); chip.silent = false
chip.blocked = 0; check(fans.end() && chip.isAutomatic && chip.blocked == 0, "and gives them back when tried again")
let stuck = FakeChip(); _ = takeOver(FanControl(chip: stuck), stuck); stuck.broken = true; stuck.blocked = 0
_ = FanControl(chip: stuck).end(); check(stuck.blocked < 10, "never takes long over it")
let jammed = FakeChip(), jammedFans = FanControl(chip: jammed); _ = takeOver(jammedFans, jammed); jammed.keepsManual = true
check(!jammedFans.end() && jammed.mode == [1, 1] && jammed.speed == [6800, 6800], "runs a fan at full speed if it can't be given back")
jammed.keepsManual = false; check(jammedFans.end() && jammed.isAutomatic && jammed.speed == [0, 0], "and gives it back on the next try")
let other = FakeChip(); other.missing = ["Tf19"]
check(!FanControl(chip: other).begin() && other.writes == 0 && other.notes.last!.contains("isn't known"), "refuses a chip with even one sensor missing, however many it has")
let fanless = FakeChip(); fanless.missing = ["FNum", "Ftst"]
check(!FanControl(chip: fanless).begin() && FanControl(chip: fanless).end() && fanless.writes == 0, "has nothing to give back on a Mac without fans, so it can stop")
let odd = FakeChip(); odd.values["F1Mx"] = 100; check(!FanControl(chip: odd).begin() && odd.writes == 0, "refuses odd fan limits")
let denied = FakeChip(); denied.broken = true; check(!FanControl(chip: denied).begin(), "fails cleanly without permission")

let speed = FanWriter.message("F0Tg", 2317, 4, "flt ")!
check(speed.count == 80 && Array(speed[0..<4]) == Array("F0Tg".utf8.reversed()) && speed[42] == 6 && Array(speed[48..<52]) == [0x00, 0xD0, 0x10, 0x45], "writes a speed")
check(FanWriter.message("F0Tg", 20000, 4, "flt ") == nil && FanWriter.message("F0Tg", .nan, 4, "flt ") == nil && FanWriter.message("Ftst", 2, 1, "ui8 ") == nil && FanWriter.message("F0Tg", 1, 2, "fpe2") == nil, "refuses anything unexpected")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
