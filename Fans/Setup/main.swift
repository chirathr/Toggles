// Installs, reinstalls or removes the fan helper. Toggles opens this, because it is sandboxed and can't do it itself.
// macOS asks for the password. Neither this nor Toggles ever sees it.

import AppKit

@MainActor
func ask(_ title: String, _ text: String, _ buttons: [String], style: NSAlert.Style = .informational) -> Int {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = text
    alert.alertStyle = style
    buttons.forEach { alert.addButton(withTitle: $0) }
    NSApplication.shared.activate()
    alert.window.level = .floating
    return alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
}

@MainActor
func run(_ command: String?, prompt: String) {
    guard let command else {
        _ = ask("That didn't work", "This copy of Toggles is incomplete. Build and install it again.", ["OK"], style: .warning)
        return
    }
    var error: NSDictionary?
    NSAppleScript(source: Steps.asAdministrator(command, prompt: prompt))?.executeAndReturnError(&error)
    guard let error, error[NSAppleScript.errorNumber] as? Int != -128 else { return }  // -128: cancelled
    _ = ask("That didn't work", error[NSAppleScript.errorMessage] as? String ?? "macOS didn't say why.", ["OK"], style: .warning)
}

@MainActor
func setUp() {
    let folder = Bundle.main.resourcePath ?? ""
    func hash(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
    let install = Steps.install(from: folder, helperHash: hash("FanHelperHash"), jobHash: hash("FanJobHash"))
    let about = """
        Only an administrator can set the fans, so Cool mode needs a small helper. It has no network access, and it gives \
        the fans back to macOS when Toggles quits or anything goes wrong.
        """
    if FileManager.default.fileExists(atPath: Steps.program) {
        switch ask("The fan helper is installed", about, ["Reinstall", "Remove", "Cancel"]) {
        case 0: run(install, prompt: "Toggles wants to reinstall its fan helper.")
        case 1: run(Steps.remove, prompt: "Toggles wants to remove its fan helper.")
        default: break
        }
    } else if ask("Install the fan helper?", about, ["Install", "Cancel"]) == 0 {
        run(install, prompt: "Toggles wants to install its fan helper.")
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
MainActor.assumeIsolated { setUp() }
