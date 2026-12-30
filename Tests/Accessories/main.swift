import AppKit

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }
func source(_ id: Int, _ name: String, _ now: Int, _ category: String = "Headset", _ more: [String: Any] = [:]) -> [String: Any] {
    ["Type": "Accessory Source", "Is Present": true, "Power Source ID": id, "Name": name, "Current Capacity": now, "Max Capacity": 100, "Accessory Category": category].merging(more) { $1 }
}

let earbuds = source(1, "Earbuds", 30, "Headset", ["Group Identifier": "A", "Part Identifier": "Combined", "Combined Parts": [
    ["Part Identifier": "Left", "Current Capacity": 32, "Max Capacity": 100], ["Part Identifier": "Right", "Current Capacity": 30, "Max Capacity": 100]]])
let box = source(2, "Earbuds Case", 100, "Audio Battery Case", ["Group Identifier": "A", "Part Identifier": "Case", "Is Charging": true])
let mac: [String: Any] = ["Type": "InternalBattery", "Name": "InternalBattery-0", "Power Source ID": 9, "Current Capacity": 80, "Max Capacity": 100]

var list = Accessory.list(from: [mac, source(3, "WH-1000XM3", 10), box, earbuds, source(4, "MX Master 3S", 60, "Mouse", ["Is Present": NSNull()])])
check(list.map(\.name) == ["Earbuds", "MX Master 3S", "WH-1000XM3"], "lists accessories, but not the Mac's own battery")
check(list[0].detail == "L 32%  R 30%  Case 100%" && list[0].percent == 30 && !list[0].charging, "earbuds include their parts and case")
check(list[2].detail == nil && list[2].percent == 10, "headphones without parts need no more words")
check(list.map(\.symbol) == ["headphones", "computermouse.fill", "headphones"], "each kind has its own picture")
list = Accessory.list(from: [box])
check(list.map(\.name) == ["Earbuds Case"] && list[0].charging, "a case by itself is still shown")
check(Accessory.list(from: [source(5, "Gone", 50, "Mouse", ["Is Present": false])]).isEmpty, "leaves out what isn't there")
check(Accessory.list(from: [[:], source(6, "", 50), source(7, "Odd", 500), source(8, "Odd", -1), source(9, "Odd", 5, "Mouse", ["Max Capacity": 0]), ["Type": "Accessory Source", "Name": 5]]).isEmpty, "ignores nonsense")
check(Accessory.list(from: [source(10, "Half", 5, "Mouse", ["Max Capacity": 10])]).first?.percent == 50, "works out the percentage")
let numbered = Accessory.list(from: [source(11, "By USB", 50, "Mouse", ["Vendor ID": 1133, "Product ID": 7, "Vendor ID Source": 2]),
                                     source(12, "By another list", 50, "Mouse", ["Vendor ID": 1133, "Product ID": 7, "Vendor ID Source": 1]), source(13, "Neither", 50, "Mouse", ["Product ID": 7])])
check(numbered.map(\.product) == [.init(maker: 1133, number: 7), nil, nil], "knows the maker and product, but only by USB's numbers")
let kinds = ["Mouse", "Keyboard", "Trackpad", "Game Controller", "Headset", "Something new"]
check(kinds.allSatisfy { NSImage(systemSymbolName: Accessory.list(from: [source(1, "x", 1, $0)])[0].symbol, accessibilityDescription: nil) != nil }, "every picture exists")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
