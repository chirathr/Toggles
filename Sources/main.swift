// MouseMenu: reverses the mouse wheel, gives the MX Master's thumb button a job, shows mouse batteries,
// and can keep the Mac awake.
// Sandboxed: no network and no access to files. Its only exception is USB devices, for the mouse receiver.

import SwiftUI

struct MouseMenuApp: App {
    @StateObject private var model: Model

    init() {
        let model = Model()
        model.start()
        _model = StateObject(wrappedValue: model)
    }

    var body: some Scene {
        // A cup in the menu bar shows that the Mac is being kept awake.
        MenuBarExtra("MouseMenu", systemImage: model.awakeOn ? "cup.and.saucer.fill" : "computermouse") { Panel(model: model) }
            .menuBarExtraStyle(.window)
    }
}

MouseMenuApp.main()
