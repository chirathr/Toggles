// Draws the panel and the menu bar items with made-up data, to see whether a change alters how they look.
// Run by Tests/pictures.sh. Nothing real is read or changed, because `Model.start()` is never called.
import SwiftUI

// MARK: Scenarios. The only part that knows how the features are filled

struct Scenario {
    let name: String
    let fill: @MainActor (Model) -> Void
}

let scenarios = [
    Scenario(name: "closed") { _ in },
    Scenario(name: "just-opened") {  // nothing is known yet, on a Mac without a battery or the fan helper
        $0.readings.now = Readings()
        $0.fans.helperInstalled = false
        $0.open = [.details, .apps]
    },
    Scenario(name: "details") { $0.open = [.details] },
    Scenario(name: "details-low-batteries") {
        $0.readings.now = Readings(cpu: 97, watts: 104, fans: [0, 0], memoryUsed: 35.2, memoryTotal: 36, memoryCompressed: 11.6, swapUsed: 4.3, pressure: .critical,
                               battery: MacBattery(percent: 14, minutesLeft: 47, health: 88, cycles: 412))
        $0.batteries.show([headphones(percent: 10), keyboard])
        $0.open = [.details]
    },
    Scenario(name: "awake-off") { $0.open = [.awake] },
    Scenario(name: "awake-on-warning") {
        keepAwake($0, .twoHours, until: halfPastSix, active: .two)
        $0.awake.stayActiveFailed = true
        $0.open = [.awake]
    },
    Scenario(name: "awake-forever-fans-cool") {
        keepAwake($0, .forever, until: nil)
        fans($0, .cool)
    },
    Scenario(name: "awake-active-fans-failed") {
        keepAwake($0, .forever, until: nil, active: .random)
        fans($0, .failed)
        $0.open = [.awake]
    },
    Scenario(name: "fans-unsupported") { $0.fans.isSupported = false },
    Scenario(name: "app-was-changed") {
        $0.fans.wasChanged = true
        $0.topApps.wasChanged = true
        $0.open = [.apps]
    },
    Scenario(name: "wheel-off-fans-starting") {
        $0.wheel.isOn = false
        $0.wheel.linesPerTick = 0
        fans($0, .starting)
        $0.open = [.wheel]
    },
    Scenario(name: "permissions-needed") {  // for the wheel, and for the thumb button while Devices is closed
        $0.wheel.needsPermission = true
        $0.batteries.show([master])
        $0.logitech.bluetoothMouse = .needsPermission
        $0.open = [.wheel]
    },
    Scenario(name: "devices-empty") { $0.open = [.devices] },
    Scenario(name: "devices-receiver") {
        $0.logitech.mice = receiver([.init(name: "MX Master 3S", percent: 60), .init(name: "LIFT VERTICAL ERGONOMIC MOUSE", percent: 15),
                            .init(name: "M650 L MOUSE", percent: 45, charging: true), .init(name: "MX Anywhere 3S", percent: 80, asleep: true)])
        $0.open = [.devices, .device("MX Master 3S")]
    },
    Scenario(name: "devices-bluetooth-ready") {
        $0.batteries.show([earbuds, keyboard, master])
        $0.logitech.bluetoothMouse = .ready
        $0.inzone.show(headset(charging: true, percent: nil, volume: 19))
        $0.open = [.devices, .device("MX Master 3S")]
    },
    Scenario(name: "devices-bluetooth-permission") {
        $0.batteries.show([master])
        $0.logitech.bluetoothMouse = .needsPermission
        $0.inzone.show(headset(charging: false, percent: 50, volume: 30))
        $0.open = [.devices, .device("MX Master 3S")]
    },
    Scenario(name: "devices-bluetooth-failed") {
        $0.batteries.show([headphones(percent: 10), master])
        $0.logitech.bluetoothMouse = .failed
        $0.inzone.show(headset(charging: true, percent: 70, volume: 0))
        $0.open = [.devices]
    },
    Scenario(name: "devices-bluetooth-off") {
        $0.batteries.show([master])
        $0.logitech.features = [ThumbButton(isOn: false)]
        $0.logitech.bluetoothMouse = .off
        $0.inzone.show(headset(charging: false, percent: nil, volume: nil))
        $0.open = [.devices, .device("MX Master 3S")]
    },
    Scenario(name: "devices-bluetooth-none") {
        $0.batteries.show([master])
        $0.open = [.devices, .device("MX Master 3S")]
    },
    Scenario(name: "devices-same-mouse-asleep") {  // it has moved from the receiver to Bluetooth, so it is listed once
        $0.logitech.mice = receiver([.init(name: "MX Master 3S", percent: 60, asleep: true)])
        $0.batteries.show([master])
        $0.logitech.bluetoothMouse = .ready
        $0.open = [.devices]
    },
    Scenario(name: "devices-same-mouse-connected") {
        $0.logitech.mice = receiver([.init(name: "MX Master 3S", percent: 60)])
        $0.batteries.show([master])
        $0.logitech.bluetoothMouse = .ready
        $0.open = [.devices]
    },
    Scenario(name: "devices-made-up") {  // every kind of control, among other devices
        $0.logitech.mice = receiver([.init(name: "MX Master 3S", percent: 60)])
        $0.batteries.show([keyboard])
        $0.madeUp.devices = [MadeUpDriver.lamp]
        $0.open = [.devices, .device("MX Master 3S"), .device("Desk Lamp")]
    },
    Scenario(name: "apps") {
        $0.topApps.shown = Array(apps.prefix(5))
        $0.open = [.apps]
    },
    Scenario(name: "apps-quitting") {
        $0.topApps.byMemory = true
        $0.topApps.showsTen = true
        $0.topApps.shown = apps
        $0.topApps.quitting = [apps[0].path: .confirming, apps[1].path: .refused, apps[3].path: .asked]
        $0.open = [.apps]
    },
    Scenario(name: "network") {
        $0.network.readings = NetworkReadings(kind: "Wi-Fi", linkSpeed: 674_000_000, address: "192.0.2.24", download: 1_240_000, upload: 45_000)
        $0.open = [.network]
    },
    Scenario(name: "network-none") { $0.open = [.network] },
    Scenario(name: "settings") {
        $0.login.isOn = true
        $0.readings.shown = [.cup, .battery, .memory]
        $0.open = [.settings]
    },
    Scenario(name: "settings-login-problem") {
        $0.fans.helperInstalled = false
        $0.login.problem = "Couldn't change this. Use System Settings → General → Login Items."
        $0.open = [.settings]
    },
]

/// The drivers, by name. Only the pictures need this.
extension Model {
    var logitech: LogitechDriver { driver() }
    var batteries: BluetoothBatteryDriver { driver() }
    var inzone: InzoneDriver { driver() }
    var madeUp: MadeUpDriver { driver() }
    private func driver<Driver>() -> Driver { devices.drivers.lazy.compactMap { $0 as? Driver }.first! }
}
extension BluetoothBatteryDriver {
    func show(_ accessories: [Accessory]) { devices = accessories.map(\.device) }
}
extension InzoneDriver {
    func show(_ headset: Headset) { devices = [headset.device] }
}

/// What every scenario starts from. Sets everything that the panel shows, so that nothing depends on this Mac or its settings.
@MainActor func usualModel() -> Model {
    let settings = Settings()
    let logitech = LogitechDriver(settings: settings, receiver: FakeReceiver(), bluetooth: FakeBluetoothMouse())
    let model = Model(wheel: WheelFeature(settings: settings), devices: DeviceCenter(drivers: [logitech, BluetoothBatteryDriver(), InzoneDriver(), MadeUpDriver()]),
                      awake: AwakeFeature(settings: settings), fans: FanFeature(settings: settings), readings: ReadingsFeature(settings: settings),
                      login: LoginFeature(), topApps: TopApps(), network: NetworkWatch())
    model.readings.now = Readings(cpu: 52, watts: 8.4, fans: [2321, 2298], memoryUsed: 23.1, memoryTotal: 36, memoryCompressed: 2.1, swapUsed: 0.24, pressure: .normal,
                              battery: MacBattery(percent: 80, pluggedIn: true, health: 91, cycles: 203, chargerWatts: 90, chargerWattsNow: 8))
    model.fans.helperInstalled = true
    model.fans.isSupported = true
    fans(model, .automatic)
    model.awake.time = .forever
    model.wheel.isOn = true
    model.logitech.features = [ThumbButton()]
    model.wheel.linesPerTick = 3
    model.readings.shown = Set(BarPart.allCases)
    model.login.isOn = false
    return model
}

@MainActor func fans(_ model: Model, _ state: FanLink.State) {
    model.fans.state = state
    model.fans.isCool = state == .cool || state == .starting
}

/// Only what the panel shows. The Mac isn't really kept awake.
@MainActor func keepAwake(_ model: Model, _ time: AwakeTime, until: Date?, active: StayActiveTime = .off) {
    model.awake.isOn = true
    model.awake.time = time
    model.awake.until = until
    model.awake.stayActive = active
}

/// In this Mac's own time zone, so that it always reads 18:30.
let halfPastSix = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 18, minute: 30))!

let master = Accessory(id: 1, name: "MX Master 3S", percent: 55, charging: false, detail: nil, symbol: "computermouse.fill")
let keyboard = Accessory(id: 2, name: "Magic Keyboard", percent: 18, charging: false, detail: nil, symbol: "keyboard.fill")
let earbuds = Accessory(id: 3, name: "AirPods Pro", percent: 30, charging: true, detail: "L 32%  R 30%  Case 100%", symbol: "headphones")
func headphones(percent: Int) -> Accessory { Accessory(id: 4, name: "WH-1000XM3", percent: percent, charging: false, detail: nil, symbol: "headphones") }

struct FakeMouse {
    let name: String, percent: UInt8
    var charging = false, asleep = false
}

/// Fills the list with the messages that real mice would send.
func receiver(_ fakes: [FakeMouse]) -> Mice {
    var mice = Mice()
    func say(_ bytes: [UInt8]) { _ = mice.handle(bytes + [UInt8](repeating: 0, count: 20 - bytes.count)) }
    for (slot, fake) in zip(Mice.slots, fakes) {
        let letters = Array(fake.name.utf8)
        say([0x11, slot, 0, 0x01, 3])
        say([0x11, slot, 0, 0x02, 8])
        say([0x11, slot, 3, 0x03, UInt8(letters.count)])
        for start in stride(from: 0, to: letters.count, by: 16) { say([0x11, slot, 3, 0x15 + UInt8(start / 16)] + letters.dropFirst(start).prefix(16)) }
        say([0x11, slot, 8, 0x14, fake.percent, 8, fake.charging ? 1 : 0])
        if fake.asleep { _ = mice.handle([0x10, slot, 0x41, 0x10, 0x42, 0, 0]) }
    }
    return mice
}

/// Volume is out of 30.
func headset(charging: Bool, percent: UInt8?, volume: UInt8?) -> Headset {
    var headset = Headset()
    func say(_ subject: UInt8, _ values: [UInt8]) { _ = headset.handle([0x04, 0xFF, 11, 0, 0x96, 0xC3, 0x14, subject, 0x10, 2, 0] + values + [0]) }
    say(0x04, [charging ? 1 : 0, percent ?? 0xC8])
    if let volume { say(0x21, [0, volume]) }
    return headset
}

/// Real paths only for apps that every Mac has, because their icons are drawn. Not Calendar, whose icon could show the date.
let apps = [
    app("/System/Applications/Mail.app", "Mail", 142, 8400), app("/System/Applications/Utilities/Terminal.app", "Terminal", 38, 1240),
    app("/opt/example/model-server", "model-server", 12.4, 964, canQuit: false), app("/System/Applications/TextEdit.app", "TextEdit", 4.4, 412),
    app("/System/Library/CoreServices/Finder.app", "Finder", 0.8, 280, canQuit: false),
    app("/System/Applications/Notes.app", "An app with a name that is too long to fit", 0.6, 233), app("/System/Applications/Music.app", "Music", 0.4, 164),
    app("/System/Applications/Maps.app", "Maps", 0.2, 120), app("/System/Applications/Photos.app", "Photos", 0.1, 88), app("/opt/example/sync", "sync", 0, 9, canQuit: false),
]
func app(_ path: String, _ name: String, _ cpu: Double, _ megabytes: UInt64, canQuit: Bool = true) -> AppUsage {
    var app = AppUsage(path: path, name: name, cpu: cpu, memory: megabytes << 20, isApp: path.hasSuffix(".app"))
    app.canQuit = canQuit
    return app
}

/// Each row is one state of the menu bar.
@MainActor func menuBarRows() -> [[NSImage]] {
    func battery(_ percent: Int, pluggedIn: Bool = false, charging: Bool = false, _ minutes: Int? = nil) -> Icon.Piece {
        Icon.battery(MacBattery(percent: percent, pluggedIn: pluggedIn, charging: charging, minutesLeft: minutes))
    }
    let empty = Icon.joined([Icon.cup(full: false)]), full = Icon.joined([Icon.cup(full: true)])
    return [
        [Icon.joined([battery(80, pluggedIn: true), Icon.text(["54°", "7W"], widest: "88W"), Icon.memory(fill: 8, .normal)]), empty],
        [Icon.joined([battery(62, pluggedIn: true, charging: true, 48), Icon.text(["97°", "104W"], widest: "88W"), Icon.memory(fill: 11, .high)]), full],
        [Icon.joined([battery(14, 47), Icon.text(["61°"], widest: "88°"), Icon.memory(fill: 12, .critical)]), empty],
        [Icon.joined([battery(100)]), Icon.joined([Icon.text(["–", "–"], widest: "88W"), Icon.memory(fill: 1, .normal)])],
        [Icon.joined([Icon.switches(awake: false)]), empty, Icon.joined([Icon.switches(awake: true)]), full],
    ]
}

// MARK: Drawing

/// Off the screen, and the same on every screen. It is never in use, so switches that are on are grey, not in colour.
final class PictureWindow: NSWindow {
    override var backingScaleFactor: CGFloat { 2 }
}

/// A panel in a window that has its final size before the panel is put in. If it changes later, SwiftUI sometimes leaves a few rows
/// where they were, and doesn't put that right by itself.
@MainActor func window(_ model: Model, _ look: NSAppearance.Name) -> NSWindow {
    let window = PictureWindow(contentRect: NSRect(x: -5000, y: -5000, width: 290, height: 500), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.colorSpace = .sRGB
    window.appearance = NSAppearance(named: look)
    let panel = NSHostingView(rootView: Panel(model: model))
    window.contentView = panel  // its size is right only once it is in a window
    let size = panel.fittingSize, height = size.height.rounded(.up)
    window.setContentSize(NSSize(width: size.width, height: height))
    window.contentView = NSHostingView(rootView: Panel(model: model).frame(height: height, alignment: .top).background(Color(nsColor: .windowBackgroundColor)))
    window.orderFrontRegardless()
    return window
}

/// Draws everything again in new windows, until each picture is the same twice in a row. Looking at the same window twice
/// isn't enough, because rows that are in the wrong place stay there.
@MainActor func steadyPictures(_ panels: [(name: String, model: Model, look: NSAppearance.Name)]) -> [(name: String, png: Data)] {
    var last: [String: Data] = [:], steady: [String: Data] = [:]
    for _ in 1...6 {
        let windows = panels.filter { steady[$0.name] == nil }.map { ($0.name, window($0.model, $0.look)) }
        if windows.isEmpty { break }
        RunLoop.main.run(until: Date().addingTimeInterval(1))  // switches slide into place
        for (name, window) in windows {
            let new = picture(window).representation(using: .png, properties: [:])!
            if last[name] == new { steady[name] = new } else if last[name] != nil { print("Drawn again, because two pictures differed: \(name)") }
            last[name] = new
            window.close()
        }
    }
    let unsteady = panels.map(\.name).filter { steady[$0] == nil }
    guard unsteady.isEmpty else {
        print("FAILED: never the same twice in a row: \(unsteady.joined(separator: ", "))")
        exit(1)
    }
    return panels.map { ($0.name, steady[$0.name]!) }
}

@MainActor func picture(_ window: NSWindow) -> NSBitmapImageRep {
    let view = window.contentView!, picture = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: picture)
    return picture
}

@MainActor func menuBarPicture(_ look: NSAppearance.Name) -> NSBitmapImageRep {
    let rows = menuBarRows(), size = NSSize(width: 220, height: 34 * rows.count)
    let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.retagging(with: .sRGB)!
    picture.size = size
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
    NSAppearance(named: look)!.performAsCurrentDrawingAppearance {
        NSColor(white: look == .darkAqua ? 0.12 : 0.93, alpha: 1).set()
        NSRect(origin: .zero, size: size).fill()
        for (index, row) in rows.enumerated() {
            var x: CGFloat = 12
            for image in row {
                image.draw(at: NSPoint(x: x, y: size.height - CGFloat(index) * 34 - 28), from: .zero, operation: .sourceOver, fraction: 1)
                x += image.size.width + 16
            }
        }
    }
    NSGraphicsContext.current = nil
    return picture
}

/// The colour of every pixel, or nil if there is no such picture.
func pixels(_ file: URL) -> (width: Int, height: Int, colours: Data)? {
    guard let data = try? Data(contentsOf: file), let image = NSBitmapImageRep(data: data)?.cgImage,
          let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return (image.width, image.height, Data(bytes: context.data!, count: image.width * image.height * 4))
}

/// Says what is different, or nil if nothing is.
func difference(_ old: URL, _ new: URL) -> String? {
    guard let old = pixels(old) else { return "isn't in the reference folder" }
    guard let new = pixels(new) else { return "wasn't drawn" }
    guard (old.width, old.height) == (new.width, new.height) else { return "was \(old.width) x \(old.height) pixels, and is now \(new.width) x \(new.height)" }
    let changed = stride(from: 0, to: old.colours.count, by: 4).count { old.colours[$0..<$0 + 4] != new.colours[$0..<$0 + 4] }
    return changed == 0 ? nil : "has \(changed) different pixels"
}

// MARK: Run: <folder> <reference folder, or nothing>

// Without a bundle, the settings are kept under the name of the program, and never mixed with those of the real app.
let settingsName = ProcessInfo.processInfo.processName
precondition(Bundle.main.bundleIdentifier == nil && settingsName == "toggles-pictures", "run this with Tests/pictures.sh")
let folder = URL(fileURLWithPath: CommandLine.arguments[1]), reference = CommandLine.arguments[2]

let names: [String] = MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.accessory)
    UserDefaults.standard.removePersistentDomain(forName: settingsName)
    defer { UserDefaults.standard.removePersistentDomain(forName: settingsName) }

    let looks: [(NSAppearance.Name, String)] = [(.aqua, "light"), (.darkAqua, "dark")]
    var panels: [(name: String, model: Model, look: NSAppearance.Name)] = [], names: [String] = []
    func save(_ png: Data, _ name: String) {
        try! png.write(to: folder.appendingPathComponent(name))
        names.append(name)
    }
    for scenario in scenarios {
        let model = usualModel()
        scenario.fill(model)
        for (look, word) in looks { panels.append(("\(scenario.name)-\(word).png", model, look)) }
    }
    for (name, png) in steadyPictures(panels) { save(png, name) }
    for (look, word) in looks { save(menuBarPicture(look).representation(using: .png, properties: [:])!, "menu-bar-\(word).png") }
    return names
}
print("\(names.count) pictures in \(folder.path)")

if !reference.isEmpty {
    let old = URL(fileURLWithPath: reference)
    let expected = (try? FileManager.default.contentsOfDirectory(atPath: reference))?.filter { $0.hasSuffix(".png") } ?? []
    var problems = 0
    for name in Set(names).union(expected).sorted() {
        // A picture left in the folder by an earlier run doesn't count.
        guard let problem = names.contains(name) ? difference(old.appendingPathComponent(name), folder.appendingPathComponent(name)) : "wasn't drawn" else { continue }
        print("DIFFERENT  \(name) \(problem)")
        problems += 1
    }
    print(problems == 0 ? "All the same as in \(reference)" : "\(problems) differ from \(reference)")
    exit(problems == 0 ? 0 : 1)
}
