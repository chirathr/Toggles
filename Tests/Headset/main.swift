// Uses messages recorded from a real headset. Nothing is sent to one.
import Darwin

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }
func message(_ subject: UInt8, _ values: [UInt8], from: UInt8 = 0x14, kind: UInt8 = 0xA0) -> [UInt8] {
    let body = [0, 0x96, 0xC3, from, subject, kind, 1, 0] + values
    return [0x04, 0xFF, UInt8(body.count + 1)] + body + [body.reduce(0, &+)]
}
func asks(_ headset: Headset, _ to: UInt8, _ subject: UInt8) -> Bool {
    let q = headset.nextQuestion
    return q.count == 12 && q[..<6] == [0x01, 0, 0xFC, 8, 0x96, 0xC3] && q[6] == to && q[7] == subject && q[8] == 1 && q[4..<11].reduce(0, &+) == q[11]
}
let recorded: [UInt8] = [0x04, 0xFF, 0x0B, 0, 0x96, 0xC3, 0x14, 0x04, 0x10, 2, 0, 1, 0xC8, 0x4C]
let half = message(0x04, [0, 50]), loud = message(0x21, [0, 30, 0xFF])
let gone = message(0x01, [0], from: 0x12, kind: 0x10), here = message(0x01, [1], from: 0x12, kind: 0x10)

var headset = Headset()
check(!headset.connected && asks(headset, 0x21, 0x01), "first asks the dongle whether a headset is there")
check(headset.handle(gone) && headset == Headset(), "none is")
check(headset.handle(here) && headset.connected && asks(headset, 0x41, 0x04), "one is, so asks it for the battery")
check(headset.handle(recorded) && headset.charging && headset.percent == nil && headset.detail == "Charging", "charging, with the level unknown")
check(!headset.isComplete && asks(headset, 0x41, 0x21), "then asks for the volume")
check(headset.handle(loud) && headset.volumePercent == 100 && headset.detail == "Charging  Volume 100%", "full volume")
check(headset.isComplete && asks(headset, 0x21, 0x01), "then keeps checking that it is still there")
check(headset.handle(half) && headset.percent == 50 && !headset.charging && headset.detail == "Volume 100%", "unplugged at 50%")
check(headset.handle(message(0x21, [0, 19, 0xFF])) && headset.volumePercent == 63, "volume in between")
check(headset.handle(message(0x04, [1, 20])) && headset.percent == 20 && headset.detail == "Charging  Volume 63%", "charging with a known level")
let before = headset
check(!headset.handle(message(0x22, [0, 45])) && !headset.handle(message(0x04, [0, 70], kind: 0x01)) && !headset.handle(message(0x04, [0, 70], from: 0x12))
    && !headset.handle(message(0x04, [0])) && headset == before, "ignores other subjects, senders, questions and short messages")
check(headset.handle(here) && headset == before, "still there")
check(headset.handle(gone) && headset == Headset(), "switched off, so everything is forgotten")
headset = before
check(headset.handle(message(0x04, [0, 0xFF])) && headset == Headset(), "or the headset says so itself")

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
