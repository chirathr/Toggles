import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }

/// Behaves like an M3 Pro: manual mode is refused until it has been unlocked for a while.
final class FakeChip: FanChip {
    var values: [String: Double] = ["FNum": 2, "Ftst": 0, "F0Mn": 2317, "F0Mx": 6800, "F1Mn": 2317, "F1Mx": 6800]
    var mode: [Double] = [3, 3], speed: [Double] = [0, 0], waited = 0.0, letsGoAfter = 2.0, broken = false, stubborn = false, notes: [String] = [], writes = 0
    init() { heat(50) }
    func heat(_ t: Double?) { for k in SensorChip.cpuCores + SensorChip.gpuCores { values[k] = t.map { $0 - 5 } }; values["Tf14"] = t }
    func value(_ key: String) -> Double? { values[key] }
    func manualMode(_ fan: Int) -> Double? { mode[fan] }
    func note(_ text: String) { notes.append(text) }
    var lastAnswer: String { "fake" }
    func pause(_ s: Double) { if values["Ftst"] == 1 { waited += s } }
    func write(_ setting: FanSetting, _ value: Double) -> Bool {
        writes += 1
        if broken { return false }
        switch setting {
        case .unlock: values["Ftst"] = value; if value == 0 { mode = [3, 3]; waited = 0 }; return true
        case .manual(let f): if value == 1 && (stubborn || values["Ftst"] != 1 || waited < letsGoAfter) { return false }; mode[f] = value; return true
        case .speed(let f): speed[f] = value; return true
        }
    }
    var isAutomatic: Bool { mode.allSatisfy { $0 != 1 } && values["Ftst"] == 0 }
}

check(FanCurve.share(at: 20) == 0 && FanCurve.share(at: 55) == 0 && FanCurve.share(at: 85) == 1 && FanCurve.share(at: 110) == 1, "lowest when cool, full from 85°")
check(abs(FanCurve.share(at: 70) - 0.525) < 0.001, "in between it follows the line")
check((0..<130).allSatisfy { FanCurve.share(at: Double($0 + 1)) >= FanCurve.share(at: Double($0)) }, "hotter never means slower")
var s = SmoothTemperature()
check(s.add(50) == 50 && s.add(60) == 54 && s.add(40) == 53.5 && s.add(95) == 95, "up quickly, down slowly, at once when hot")

let chip = FakeChip(), fans = FanControl(chip: chip)
check(fans.begin() && chip.mode == [1, 1] && chip.speed == [2317, 2317], "takes over at the lowest speed")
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

check(fans.begin(), "can start again")
chip.heat(nil); check(fans.step() && fans.step() && !fans.step(), "gives up when the sensors stop answering")
_ = fans.end(); check(chip.isAutomatic && !fans.begin() && chip.isAutomatic, "won't start without sensors")
chip.heat(50); _ = fans.begin(); chip.mode = [3, 1]
check(fans.step() && chip.mode == [1, 1], "asks again if macOS takes a fan back")
chip.mode = [3, 3]; chip.stubborn = true
check(!fans.step() && chip.notes.last!.contains("lost the fans"), "lets go when something else really wants them, and says why")
chip.stubborn = false
_ = fans.end()
chip.letsGoAfter = 15; check(fans.begin(), "waits up to 20 seconds for macOS to let go"); _ = fans.end()
chip.letsGoAfter = 1000; check(!fans.begin(), "gives up if macOS won't let go"); _ = fans.end()
check(chip.isAutomatic, "and leaves macOS in charge")
let odd = FakeChip(); odd.values["F1Mx"] = 100; check(!FanControl(chip: odd).begin() && odd.writes == 0, "refuses odd fan limits")
let denied = FakeChip(); denied.broken = true; check(!FanControl(chip: denied).begin(), "fails cleanly without permission")

let speed = FanWriter.message("F0Tg", 2317, 4, "flt ")!
check(speed.count == 80 && Array(speed[0..<4]) == Array("F0Tg".utf8.reversed()) && speed[42] == 6 && Array(speed[48..<52]) == [0x00, 0xD0, 0x10, 0x45], "writes a speed")
check(FanWriter.message("F0Tg", 20000, 4, "flt ") == nil && FanWriter.message("F0Tg", .nan, 4, "flt ") == nil && FanWriter.message("Ftst", 2, 1, "ui8 ") == nil && FanWriter.message("F0Tg", 1, 2, "fpe2") == nil, "refuses anything unexpected")

print(failures == 0 ? "All passed" : "\(failures) failed")
if failures > 0 { fatalError() }
