// Checks what is remembered, in a throwaway place. The real settings are never touched.
import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failures += 1 } }

// A path, because a plain name would leave a file behind in Preferences.
let folder = URL.temporaryDirectory.appending(path: "toggles-settings-tests-\(getpid())"), place = folder.appending(path: "test").path
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let store = UserDefaults(suiteName: place)!
func saved() -> [String: Any] { store.persistentDomain(forName: place) ?? [:] }

let settings = Settings(store)
check(settings.wheelOn && settings.thumbOn && settings.linesPerTick == 3, "the mouse switches start on, with 3 lines")
check(!settings.coolFans && settings.awakeTime == .forever, "the fans start on Auto, and awake lasts until turned off")
check(settings.shown == Set(BarPart.allCases), "everything starts in the menu bar")
check(saved().isEmpty, "looking saves nothing")

settings.wheelOn = false
settings.thumbOn = false
settings.linesPerTick = 7
settings.coolFans = true
settings.awakeTime = .twoHours
settings.set(.power, shown: false)
check(saved() as NSDictionary == ["wheelOn": false, "thumbOn": false, "linesPerTick": 7, "coolFans": true, "awakeMinutes": 120, "powerShown": false],
      "saves only what was chosen, under the names it always had")
check(BarPart.allCases.map(\.rawValue) == ["cupShown", "batteryShown", "cpuShown", "powerShown", "memoryShown"], "the names for the menu bar")

let later = Settings(UserDefaults(suiteName: place)!)
check(!later.wheelOn && !later.thumbOn && later.linesPerTick == 7 && later.coolFans && later.awakeTime == .twoHours, "choices are still there the next time")
check(later.shown == [.cup, .battery, .cpu, .memory], "also for the menu bar")
later.set(.power, shown: true)
check(settings.shown == Set(BarPart.allCases), "and can be changed back")

for (chosen, kept) in [(-1, 0), (0, 0), (10, 10), (11, 10)] {
    settings.linesPerTick = chosen
    check(settings.linesPerTick == kept && saved()["linesPerTick"] as? Int == kept, "\(chosen) lines is kept as \(kept)")
}
for (stored, read) in [(-5, 0), (99, 10)] {
    store.set(stored, forKey: "linesPerTick")
    check(settings.linesPerTick == read, "\(stored) stored lines is read as \(read)")
}
store.set("nonsense", forKey: "linesPerTick")
check(settings.linesPerTick == 0, "nonsense for lines is read as macOS's own speed")
for bad in [45, -1, "nonsense"] as [Any] {
    store.set(bad, forKey: "awakeMinutes")
    check(settings.awakeTime == .forever, "an unknown time (\(bad)) is read as until turned off")
}

store.removePersistentDomain(forName: place)
try FileManager.default.removeItem(at: folder)

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
