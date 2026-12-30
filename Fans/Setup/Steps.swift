import Foundation

/// What is run as an administrator. Every path is fixed, except where the setup app itself is.
enum Steps {
    static let name = "local.toggles.fans"
    static let program = "/Library/PrivilegedHelperTools/\(name)"
    static let job = "/Library/LaunchDaemons/\(name).plist"

    /// Stopping the helper makes it give the fans back to macOS. This waits until it has gone.
    private static let stop = """
        /bin/launchctl bootout system/\(name) 2>/dev/null || true
        for i in $(/usr/bin/seq 100); do /bin/launchctl print system/\(name) >/dev/null 2>&1 || break; /bin/sleep 0.2; done
        """

    /// The copies belong to root, so nothing can change them later without a password. The copy is checked against the
    /// hash from the build before it is ever run.
    static func install(from folder: String, hash: String) -> String? {
        guard hash.count == 40, hash.allSatisfy(\.isHexDigit) else { return nil }
        return """
            set -e
            \(stop)
            /usr/bin/install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools
            /usr/bin/install -o root -g wheel -m 755 \(quoted("\(folder)/\(name)")) \(program)
            /usr/bin/codesign --verify --strict -R='cdhash H"\(hash)"' \(program) || { /bin/rm -f \(program); echo "The helper isn't the one that was built." >&2; exit 1; }
            /usr/bin/install -o root -g wheel -m 644 \(quoted("\(folder)/\(name).plist")) \(job)
            /bin/launchctl bootstrap system \(job)
            """
    }

    static let remove = """
        set -e
        \(stop)
        /bin/rm -f \(job) \(program)
        """

    /// Safe inside a shell command, whatever the path contains.
    static func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// The AppleScript that asks for the password and runs a command.
    static func asAdministrator(_ command: String, prompt: String) -> String {
        func literal(_ text: String) -> String {
            "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        return "do shell script \(literal(command)) with prompt \(literal(prompt)) with administrator privileges"
    }
}
