import Security

/// The Top apps helper and Fan Helper Setup aren't sandboxed. macOS may let the first use Toggles' own permissions, and the second asks
/// for your password. Toggles belongs to you, so any program that runs as you could put something else in their place, and macOS
/// wouldn't notice by itself.
enum OwnCode {
    static let warning = "Toggles was changed. Install it again."

    /// Whether the app on disk is still exactly the one that is running, with all the helpers inside it. Call it right before starting
    /// one. It can't rule out a change in the moment after that.
    static func isUntouched() -> Bool {
        var running: SecCode?, onDisk: SecStaticCode?
        guard SecCodeCopySelf([], &running) == errSecSuccess, let running, SecCodeCheckValidity(running, [], nil) == errSecSuccess,
              SecCodeCopyStaticCode(running, [], &onDisk) == errSecSuccess, let onDisk else { return false }
        let everything = SecCSFlags(rawValue: kSecCSCheckNestedCode | kSecCSStrictValidate | kSecCSCheckAllArchitectures)
        return SecStaticCodeCheckValidity(onDisk, everything, nil) == errSecSuccess
    }
}
