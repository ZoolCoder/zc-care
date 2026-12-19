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

    public init(program: String, home: String, runner: any Runner) {
        self.program = program
        self.home = home
        self.runner = runner
    }

    static let sandbox = "/usr/bin/sandbox-exec"

    /// Settings that run a program or write, off whatever the repository
    /// says: a setting given on the command line beats every config file.
    static let hardening = [
        "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-c", "log.showSignature=false",
        "-c", "core.untrackedCache=false", "-c", "protocol.allow=never",
    ]

    /// Starting a program, git's own helpers included, writing a file and
    /// the network are refused; reads are not. Only the files passed as
    /// W0, W1 and so on may be written.
    static func profile(writable count: Int) -> String {
        let files = (0..<count).map { #" (literal (param "W\#($0)"))"# }.joined()
        return """
        (version 1)
        (allow default)
        (deny network*)
        (deny process-fork)
        (deny process-exec*)
        (allow process-exec* (literal (param "GIT")))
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
        var sandboxed = ["-p", Self.profile(writable: writing.count), "-D", "GIT=" + program]
        for (i, file) in writing.enumerated() { sandboxed += ["-D", "W\(i)=" + file] }
        return try await runner.run(Self.sandbox, sandboxed + [program] + Self.hardening + args, env: environment)
    }

    /// The output of a run that exited 0, nil for any other.
    func output(_ args: [String]) async -> CommandResult? {
        let r = try? await run(args)
        return r?.status == 0 ? r : nil
    }

    /// The real git behind `path`, as found on the login PATH. /usr/bin/git
    /// only hands over to the git of the developer folder xcode-select
    /// names, and would start xcrun, so that one is taken instead. Nil when
    /// there is none: without the command line tools /usr/bin/git asks to
    /// install them.
    public static func locate(onPath path: String, runner: any Runner) async -> String? {
        guard let real = realPath(path) else { return nil }
        guard real == "/usr/bin/git" else { return FileManager.default.isExecutableFile(atPath: real) ? real : nil }
        guard let r = try? await runner.run("/usr/bin/xcode-select", ["-p"], env: ["PATH": "/usr/bin:/bin"]), r.status == 0 else { return nil }
        let developer = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard developer.hasPrefix("/"), let found = realPath(developer + "/usr/bin/git"), found != "/usr/bin/git",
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
