// Toggles: a menu bar panel of small switches. Reverses the mouse wheel, gives the MX Master's thumb button a job, shows mouse batteries,
// and can keep the Mac awake.
// Sandboxed: no network and no access to files. Its only exception is USB devices, for the mouse receiver.

import SwiftUI

struct TogglesApp: App {
    @StateObject private var model: Model

    init() {
        let model = Model()
        model.start()
        _model = StateObject(wrappedValue: model)
    }

    var body: some Scene {
        MenuBarExtra { Panel(model: model) } label: { Image(nsImage: model.awakeOn ? Icon.awake : Icon.normal) }
            .menuBarExtraStyle(.window)
    }
}

TogglesApp.main()
