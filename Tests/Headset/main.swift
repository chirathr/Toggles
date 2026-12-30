// Uses messages recorded from a real headset. Nothing is sent to one.
import Darwin

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }
func message(_ subject: UInt8, _ values: [UInt8], kind: UInt8 = 0xA0) -> [UInt8] {
    let body = [0, 0x96, 0xC3, 0x14, subject, kind, 1, 0] + values
    return [0x04, 0xFF, UInt8(body.count + 1)] + body + [body.reduce(0, &+)]
}
let recorded: [UInt8] = [0x04, 0xFF, 0x0B, 0, 0x96, 0xC3, 0x14, 0x04, 0x10, 2, 0, 1, 0xC8, 0x4C]
let half = message(0x04, [0, 50]), loud = message(0x21, [0, 30, 0xFF])

var headset = Headset()
check(headset.nextQuestion == [0x01, 0, 0xFC, 8, 0x96, 0xC3, 0x41, 0x04, 1, 2, 0, 0xA1], "asks for the battery first, only reading")
check(!headset.connected && headset.detail == "Off", "starts as off")
check(headset.handle(recorded) && headset.connected && headset.charging && headset.percent == nil, "charging, with the level unknown")
check(headset.detail == "Charging", "says so")
check(headset.nextQuestion == [0x01, 0, 0xFC, 8, 0x96, 0xC3, 0x41, 0x21, 1, 3, 0, 0xBF], "then asks for the volume, only reading")
check(headset.handle(half) && headset.percent == 50 && !headset.charging && headset.detail == "Connected", "unplugged at 50%")
check(headset.handle(loud) && headset.volumePercent == 100 && headset.detail == "Volume 100%", "full volume")
check(headset.nextQuestion == nil, "then has nothing left to ask")
check(headset.handle(message(0x21, [0, 19, 0xFF])) && headset.volumePercent == 63, "volume in between")
check(headset.handle(message(0x04, [1, 20])) && headset.percent == 20 && headset.detail == "Charging  Volume 63%", "charging with a known level")
let before = headset
check(!headset.handle(message(0x22, [0, 45])) && !headset.handle(message(0x04, [0, 70], kind: 0x01)) && headset == before, "ignores other subjects and questions")
check(headset.handle(message(0x04, [0, 0xFF])) && !headset.connected && headset.percent == nil && headset.detail == "Off", "switched off")

var stream = HeadsetStream()
check(stream.add(recorded + half) == [recorded, half], "splits messages that arrive together")
check(stream.add(half.prefix(5)).isEmpty && stream.add(half.dropFirst(5)) == [half], "joins a message that arrives in pieces")
check(stream.add([9, 9, 4] + loud) == [loud], "skips stray bytes")
var damaged = half; damaged[12] = 99
check(stream.add(damaged + loud) == [loud], "skips a damaged message, but not the next")
for n in 0...300 { for v in [UInt8(0), 0x04, 0xFF] { for m in stream.add([UInt8](repeating: v, count: n)) { _ = headset.handle(m) } } }
for n in 0...40 { _ = headset.handle([UInt8](repeating: 0x96, count: n)) }
check(true, "survives junk of every length")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
