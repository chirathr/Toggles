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

    /// The copies belong to root, so nothing can change them later without a password. Both copies are checked against the
    /// hashes from the build before anything is run.
    static func install(from folder: String, helperHash: String, jobHash: String) -> String? {
        guard helperHash.count == 40, jobHash.count == 64, (helperHash + jobHash).allSatisfy(\.isHexDigit) else { return nil }
        return """
            set -e
            \(stop)
            /usr/bin/install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools
            /usr/bin/install -o root -g wheel -m 755 \(quoted("\(folder)/\(name)")) \(program)
            /usr/bin/install -o root -g wheel -m 644 \(quoted("\(folder)/\(name).plist")) \(job)
            \(check(program: program, helperHash: helperHash, job: job, jobHash: jobHash)) || { /bin/rm -f \(program) \(job); echo "The helper isn't the one that was built." >&2; exit 1; }
            /bin/launchctl bootstrap system \(job)
            """
    }

    /// Succeeds only if both files are exactly the ones that were built.
    static func check(program: String, helperHash: String, job: String, jobHash: String) -> String {
        """
        { /usr/bin/codesign --verify --strict -R='cdhash H"\(helperHash)"' \(quoted(program)) && [ "$(/usr/bin/shasum -a 256 < \(quoted(job)))" = '\(jobHash)  -' ]; }
        """
    }

    /// Asks the helper to give the fans back and quit. If it says that it couldn't, it has to stay, because it keeps trying.
    static func handBack(_ job: String) -> String {
        """
        /bin/launchctl kill TERM \(job) 2>/dev/null || true
        for i in $(/usr/bin/seq 100); do /bin/launchctl print \(job) 2>/dev/null | /usr/bin/grep -q 'state = running' || break; /bin/sleep 0.2; done
        if /bin/launchctl print \(job) 2>/dev/null | /usr/bin/grep -qE 'last exit code = 1($|:)'; then
            echo "The helper couldn't give the fans back to macOS, so it was left in place to keep trying. Restart the Mac, and then remove it." >&2
            exit 1
        fi
        """
    }

    static let remove = """
        set -e
        \(handBack("system/\(name)"))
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
