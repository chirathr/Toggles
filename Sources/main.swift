// Toggles: a menu bar panel of small switches and readings. Reverses the mouse wheel, gives the MX Master's thumb
// button a job, keeps the Mac awake, and shows batteries, temperature, power, fans, memory, network speed and top apps.
// Sandboxed: no network and no access to files. Its only exceptions are USB and serial devices, for the
// mouse receiver and headset, the Mac's sensor chip, which it only reads, and talking to the fan helper.

import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = Model()
    private var menuBar: MenuBar?

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
        menuBar = MenuBar(model: model)
    }
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.run()
