// Plays made-up mouse messages through the button logic. Nothing is sent to a real mouse.
import Darwin

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }
func msg(_ b: [UInt8]) -> [UInt8] { b + [UInt8](repeating: 0, count: 20 - b.count) }

let press = msg([0x11, 1, 9, 0x00, 0x00, 0xC3]), release = msg([0x11, 1, 9, 0x00])
let lookUps: [Action] = [.send(msg([0x11, 1, 0, 0x0B, 0x1B, 0x04])), .send(msg([0x11, 1, 0, 0x0C, 0x1D, 0x4B]))]

var b = ThumbButton()
check(b.handle(msg([0x11, 1, 4, 0x00, 1])) == [] && b.setUpAgain() == [], "says nothing until there is an MX Master")
check(b.use(slots: [1]) == lookUps, "asks the MX Master for its features")
check(b.use(slots: [1]) == [] && b.setUpAgain() == lookUps, "asks again only when told to")
check(b.handle(msg([0x11, 2, 4, 0x00, 1])) == [] && b.handle([0x10, 2, 0x41, 0x10, 0x02, 0, 0]) == [] && b.handle(msg([0x11, 2, 0, 0x0B, 9])) == [],
      "never sends anything to another mouse")
check(b.handle(msg([0x11, 1, 0, 0x0B, 9])) == [.send(msg([0x11, 1, 9, 0x3B, 0x00, 0xC3, 0x03]))], "then redirects only the thumb button")
check(b.handle(msg([0x11, 1, 0, 0x0C, 4])) == [], "notes the connection feature")
check(b.release() == [.send(msg([0x11, 1, 9, 0x3B, 0x00, 0xC3, 0x02]))], "can give the button back")
check(ThumbButton().release() == [], "with no mouse there is nothing to give back")
check(b.handle(press) == [.showMissionControl], "press opens Mission Control")
check(b.handle(press) == [], "holding doesn't open it again")
check(b.handle(release) == [], "release does nothing")
check(b.handle(press) == [.showMissionControl], "next press opens it again")
_ = b.handle(release)
check(b.handle(msg([0x11, 1, 9, 0x00, 0x00, 0x53])) == [], "another button is ignored")
check(b.handle(msg([0x11, 1, 9, 0x00, 0x00, 0x53, 0x00, 0xC3])) == [.showMissionControl], "works while another button is held")
check(b.handle(msg([0x11, 1, 9, 0x3B, 0x00, 0xC3, 0x03])) == [], "the reply to our own request isn't a press")
check(b.handle(msg([0x11, 1, 9, 0x2A, 0x00, 0xC3])) == [], "a reply to another program isn't a press")
check(b.handle(msg([0x11, 1, 4, 0x00, 1, 1, 1])) == lookUps, "sets up again when the mouse restarts")
check(b.handle([0x10, 1, 0x41, 0x10, 0x02, 0x34, 0xB0]) == [] && b.handle([0x10, 1, 0x41, 0x10, 0x42, 0x34, 0xB0]) == [], "leaves the receiver's own messages to Mice")
check(b.use(slots: []) == [] && b.use(slots: [1]) == lookUps, "sets up again when the mouse has reconnected")
check(b.handle(msg([0x11, 1, 0xFF, 9, 0x3B, 2])) == [] && b.handle([0x10, 3, 0x8F, 0, 0x0B, 9, 0]) == [], "ignores errors")
check(b.handle([]) == [] && b.handle([0x11, 1]) == [] && b.handle(msg([0x11, 200, 9, 0])) == [], "ignores broken messages")
var gone = b
check(gone.use(slots: []) == [] && gone.handle(press) == [] && gone.release() == [], "forgets an MX Master that has been replaced")
var asleep = ThumbButton()
_ = asleep.use(slots: [1])
check(asleep.handle(msg([0x11, 1, 4, 0x00, 1])) == lookUps, "sets up a mouse that was asleep at launch")
check(asleep.handle(msg([0x11, 1, 0, 0x0B, 0])) == [], "leaves a mouse without the feature alone")
var both = ThumbButton()
_ = both.use(slots: [1, 0xFF])
check(both.handle(msg([0x11, 0xFF, 0, 0x0B, 7])) == [.send(msg([0x11, 0xFF, 7, 0x3B, 0x00, 0xC3, 0x03]))], "sets up a mouse on Bluetooth")
check(both.handle(msg([0x11, 0xFF, 7, 0x00, 0x00, 0xC3])) == [.showMissionControl] && both.handle(msg([0x11, 1, 7, 0x00, 0x00, 0xC3])) != [.showMissionControl], "and keeps it apart from one on the receiver")
check(b.set(.switch(false)) == [] && !b.isOn && b.control.kind == .switch(false), "can be turned off")
check(HIDPP.restored([0, 9, 0, 0, 0xC3] + [UInt8](repeating: 0, count: 14), slot: 0xFF) == msg([0x11, 0xFF, 9, 0, 0, 0xC3]), "over Bluetooth, the start of a message is put back")
for n in 0...20 { for v in [UInt8(0), 0xFF, 0x11] { _ = b.handle([UInt8](repeating: v, count: n)) } }
check(true, "survives junk of every length")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
