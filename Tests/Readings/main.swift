import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }

let question = SensorMessage.ask(.read, key: "PSTR", length: 4)
check(question.count == 80 && Array(question[0..<4]) == [0x52, 0x54, 0x53, 0x50] && question[28] == 4 && question[42] == 5, "asks for a value")
check(SensorMessage.ask(.describe, key: "PSTR")[42] == 9, "asks what a value is")
check(SensorMessage.Question(rawValue: 6) == nil, "can't write (6 is the write command)")
func reply(type: String = "flt ", length: UInt8 = 4, _ data: [UInt8] = [], result: UInt8 = 0) -> [UInt8] {
    var r = [UInt8](repeating: 0, count: 80)
    r[28] = length; r.replaceSubrange(32..<36, with: type.utf8.reversed()); r[40] = result; r.replaceSubrange(48..<48 + data.count, with: data)
    return r
}
let info = SensorMessage.description(reply())
check(info?.length == 4 && info?.type == "flt ", "understands what a value is")
check(SensorMessage.description(reply(result: 132)) == nil && SensorMessage.description(reply(length: 200)) == nil, "missing or odd values are ignored")
check(SensorMessage.value(reply([0, 0, 0x48, 0x42]), type: "flt ") == 50, "reads decimals")
check(SensorMessage.value(reply([203, 0]), type: "ui16") == 203 && SensorMessage.value(reply([2]), type: "ui8 ") == 2, "reads whole numbers")
check(SensorMessage.value(reply([0, 0, 0xC0, 0x7F]), type: "flt ") == nil && SensorMessage.value(reply(), type: "ch8*") == nil, "ignores what isn't a number")
check((0..<80).allSatisfy { SensorMessage.value([UInt8](repeating: 0xFF, count: $0), type: "flt ") == nil && SensorMessage.description([UInt8](repeating: 0, count: $0)) == nil }, "survives short replies")

check(Readings.hottest([41, 61.4, 0, -5, 200]) == 61.4 && Readings.hottest([]) == nil, "finds the hottest core")
var r = Readings()
check(r.cpuText == nil && r.wattsText == nil && r.wholeWattsText == nil && r.fansText == nil && r.memoryText == nil, "shows nothing it doesn't know")
r = Readings(cpu: 61.4, watts: 7.52, fans: [0, 0], memoryUsed: 24.07, memoryTotal: 36)
check(r.cpuText == "61°" && r.wattsText == "7.5 W" && r.wholeWattsText == "8W" && r.fansText == "Off" && r.memoryText == "24/36 GB", "reads well")
r.fans = [2317, 2501.6]; r.watts = 102.4
check(r.fansText == "2502 rpm" && r.wattsText == "102 W" && r.wholeWattsText == "102W", "with fans on and under load too")

r.fans = [1e30, 2317]
check(r.fansText == "2317 rpm", "leaves out impossible fan speeds")

var m = Readings()
check(m.memoryFill(steps: 12) == nil && m.swapText == nil && m.availableText == nil, "shows no memory it doesn't know")
m.memoryTotal = 36; m.memoryUsed = 24; m.memoryCompressed = 2.14; m.swapUsed = 0
check(m.memoryFill(steps: 12) == 8 && m.availableText == "12 GB" && m.compressedText == "2.1 GB" && m.swapText == "0 GB", "memory reads well")
m.memoryUsed = 0.1; let least = m.memoryFill(steps: 12); m.memoryUsed = 40
check(least == 1 && m.memoryFill(steps: 12) == 12 && m.availableText == "0 GB", "the bar stays inside its outline")
check([1, 2, 4].map { MemoryPressure(rawValue: $0)?.text } == ["Normal", "High", "Critical"] && MemoryPressure(rawValue: 3) == nil, "understands macOS's pressure levels")
check(Readings.steady(57, 58.9, within: 2) == 57 && Readings.steady(57, 59, within: 2) == 59 && Readings.steady(57, 54, within: 2) == 54
      && Readings.steady(nil, 50, within: 2) == 50 && Readings.steady(50, nil, within: 2) == nil, "ignores wobbles, but not real changes")

var b = MacBattery(percent: 80, minutesLeft: 185)
check(b.time == "3:05" && b.state == "3:05 left" && !b.isLow, "time left on battery")
b.minutesLeft = -1
check(b.time == nil && b.state == "On battery", "while macOS works the time out")
b.pluggedIn = true; b.minutesLeft = 0
check(b.time == nil && b.state == "Holding at 80%" && b.source == .holding, "held at a charge limit")
b.charging = true; b.minutesLeft = 45
check(b.time == "0:45" && b.state == "Charging, full in 0:45" && b.source == .charging, "charging")
check(b.shortState == "0:45 to full" && MacBattery(percent: 80, pluggedIn: true).shortState == "Holding"
      && MacBattery(percent: 100, pluggedIn: true).shortState == "Full" && MacBattery(percent: 50, minutesLeft: 61).shortState == "1:01 left", "short states")
b.percent = 15
check(!b.isLow && MacBattery(percent: 20).isLow, "low only when not charging")
b.chargerWatts = 90
check(b.charger == "90 W", "the charger's size")
b.chargerWattsNow = 8.27
check(b.charger == "8/90 W", "what the charger is giving")
b.pluggedIn = false
check(b.charger == nil && MacBattery(percent: 50).source == .battery, "no charger on battery")
check([5, 25, 50, 75, 100].map { batterySymbol(percent: $0, charging: false) } == ["0", "25", "50", "75", "100"].map { "battery.\($0)percent" }, "battery pictures")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
