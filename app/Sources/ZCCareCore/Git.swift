import Foundation

/// The one way ZC Care runs git. A repository's own config can make git run
/// any program: core.fsmonitor, a filter's clean command, gpg.program for a
/// signed commit, a hook, or the upload-pack of a lazy fetch. Projects under
/// ~/Developer are written by tools and agents ZC Care does not trust, and
/// it reads them with nobody watching, so every run turns those settings
/// off and runs git in a sandbox that lets it start no other program, write
/// nothing and reach no network. A run the sandbox breaks fails, and its
/// caller then takes no answer as a no.
public struct Git: Sendable {
    /// The git binary itself, links resolved: the sandbox lets only it start.
    public var program: String
    public var home: String
    var runner: any Runner
    /// Shared by the copies of one Git, such as one scan's.
    private let stalls = Stalls()

    public init(program: String, home: String, runner: any Runner) {
        self.program = program
        self.home = home
        self.runner = runner
    }

    /// Runs that ran out of time after which git is not started again: a
    /// repository's config can name a pipe git then waits on for ever, and
    /// a scan of many such would never end.
    static let stallLimit = 3

    static let sandbox = "/usr/bin/sandbox-exec"

    /// Settings that run a program or write, off whatever the repository
    /// says: a setting given on the command line beats every config file.
    static let hardening = [
        "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-c", "log.showSignature=false",
        "-c", "core.untrackedCache=false", "-c", "protocol.allow=never",
    ]

    /// Starting a program, git's own helpers included, writing a file, the
    /// network, and asking another process to act are refused; reads are
    /// not. git needs no Mach service for these commands, so none is
    /// allowed. Only the files passed as W0, W1 and so on may be written.
    static func profile(writable count: Int) -> String {
        let files = (0..<count).map { #" (literal (param "W\#($0)"))"# }.joined()
        return """
        (version 1)
        (allow default)
        (deny network*)
        (deny process-fork)
        (deny process-exec*)
        (allow process-exec* (literal (param "GIT")))
        (deny mach-lookup)
        (deny appleevent-send)
        (deny lsopen)
        (deny file-write*)
        (allow file-write* (literal "/dev/null")\(files))
        """
    }

    /// Only what git needs: a login environment could carry GIT_DIR,
    /// GIT_EXTERNAL_DIFF, an askpass program or a config of its own.
    var environment: [String: String] {
        ["PATH": "/usr/bin:/bin", "HOME": home, "LANG": "C", "GIT_CONFIG_NOSYSTEM": "1", "GIT_NO_LAZY_FETCH": "1",
         "GIT_TERMINAL_PROMPT": "0", "GIT_OPTIONAL_LOCKS": "0"]
    }

    /// Runs git with `args`, allowed to write only the `writing` files.
    public func run(_ args: [String], writing: [String] = []) async throws -> CommandResult {
        guard stalls.count < Self.stallLimit else { throw CLIError(message: "git stopped answering", timedOut: true) }
        var sandboxed = ["-p", Self.profile(writable: writing.count), "-D", "GIT=" + program]
        for (i, file) in writing.enumerated() { sandboxed += ["-D", "W\(i)=" + file] }
        do {
            return try await runner.run(Self.sandbox, sandboxed + [program] + Self.hardening + args, env: environment)
        } catch let error as CLIError where error.timedOut {
            stalls.add()
            throw error
        }
    }

    /// The output of a run that exited 0, nil for any other.
    func output(_ args: [String]) async -> CommandResult? {
        let r = try? await run(args)
        return r?.status == 0 ? r : nil
    }

    /// Where a git installed by Homebrew lives, links resolved.
    static let homebrew = ["/opt/homebrew/Cellar/", "/usr/local/Cellar/", "/opt/homebrew/opt/"]

    /// The real git behind `path`, as found on the login PATH, when
    /// Homebrew installed it. Any other, such as one in ~/.local/bin that
    /// anything run as the user could have put there, gives way to the git
    /// of the developer folder xcode-select names. /usr/bin/git only hands
    /// over to that one, through xcrun. Nil when there is none: without the
    /// command line tools /usr/bin/git asks to install them.
    public static func locate(onPath path: String, runner: any Runner) async -> String? {
        if let real = realPath(path), homebrew.contains(where: real.hasPrefix), FileManager.default.isExecutableFile(atPath: real) {
            return real
        }
        guard let r = try? await runner.run("/usr/bin/xcode-select", ["-p"], env: ["PATH": "/usr/bin:/bin"]), r.status == 0 else { return nil }
        return developerGit(r.output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// The git in a developer folder, as installed: owned by root, so not
    /// one the user's programs could have swapped.
    static func developerGit(_ developer: String) -> String? {
        guard developer.hasPrefix("/"), let folder = realPath(developer), let found = realPath(folder + "/usr/bin/git"),
              found.hasPrefix(folder + "/") else { return nil }
        var info = stat()
        guard lstat(found, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == 0,
              FileManager.default.isExecutableFile(atPath: found) else { return nil }
        return found
    }

    /// The files `git config --global` writes: the global config and its
    /// lock, where a link leads, as git writes there. ~/.gitconfig, unless
    /// only ~/.config/git/config is there.
    public static func globalConfigFiles(home: String) -> [String] {
        let main = home + "/.gitconfig", xdg = home + "/.config/git/config"
        let fm = FileManager.default
        let file = !fm.fileExists(atPath: main) && fm.fileExists(atPath: xdg) ? xdg : main
        // The sandbox matches real paths, so a file not made yet takes its folder's.
        let folder = (file as NSString).deletingLastPathComponent, name = (file as NSString).lastPathComponent
        let real = realPath(file) ?? (realPath(folder) ?? folder) + "/" + name
        return [real, real + ".lock"]
    }

    static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}

/// A count shared across copies, safe from any thread.
private final class Stalls: @unchecked Sendable {
    private let lock = NSLock()
    private var runs = 0

    var count: Int { lock.withLock { runs } }

    func add() { lock.withLock { runs += 1 } }
}
