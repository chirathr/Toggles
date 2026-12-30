// Checks what counts as visible, because everything else must do nothing.
import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }

let all: Set<PanelPart> = [.details, .awake, .wheel, .thumb, .devices, .apps, .network, .settings]
let start = Visibility()
check(start.showsMenuBar && !start.showsPanel && start.open.isEmpty, "at first, only the menu bar")

for screenOn in [true, false] {
    for panelOpen in [true, false] {
        let now = Visibility(panelOpen: panelOpen, screenOn: screenOn, open: all), name = "panel \(panelOpen ? "open" : "closed"), screen \(screenOn ? "on" : "off")"
        let seen = panelOpen && screenOn
        check(now.showsPanel == seen && now.showsMenuBar == screenOn, "\(name): \(seen ? "both" : screenOn ? "only the menu bar" : "nothing")")
        check(all.allSatisfy { now.shows($0) == seen }, "\(name): open parts are \(seen ? "" : "not ")seen")
        check(all.allSatisfy { !Visibility(panelOpen: panelOpen, screenOn: screenOn).shows($0) }, "\(name): closed parts never are")
        check(now.readingPause(numbersInMenuBar: true) == (seen ? 1 : screenOn ? 10 : nil), "\(name): readings with numbers in the menu bar")
        check(now.readingPause(numbersInMenuBar: false) == (seen ? 1 : nil), "\(name): readings without them")
    }
}

for part in all.subtracting([.thumb]) {
    let now = Visibility(panelOpen: true, open: [part])
    check(all.filter(now.shows) == [part], "only \(part) is open")
}
check(!Visibility(panelOpen: true, open: [.thumb, .apps]).shows(.thumb), "the thumb button can't be seen with Devices closed")
check(Visibility(panelOpen: true, open: [.thumb, .devices]).shows(.thumb), "but can with it open")

check(Set(all.filter(\.isSection)) == [.devices, .apps, .network, .settings], "sections, of which one is open at a time")
check(Visibility(open: [.apps]) != Visibility(open: [.network]) && Visibility(screenOn: false) != start, "every change is noticed")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
