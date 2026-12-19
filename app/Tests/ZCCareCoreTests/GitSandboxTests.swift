import Foundation
import Testing
@testable import ZCCareCore

/// The git on this Mac, as the app finds it; nil when there is none.
private func installedGit() async -> String? {
    let found = ["/opt/homebrew/bin/git", "/usr/local/bin/git", "/usr/bin/git"].first(where: FileManager.default.isExecutableFile)
    guard let found else { return nil }
    return await Git.locate(onPath: found, runner: ProcessRunner(timeout: 10))
}

/// Runs git outside the sandbox, for building the repository, with no
/// config but the repository's: the owner's signs every commit.
private func plainGit(_ program: String, _ repo: URL, _ args: [String]) async throws -> String {
    let env = ["PATH": "/usr/bin:/bin", "HOME": repo.path, "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"]
    let r = try await ProcessRunner(timeout: 30).run(program, ["-C", repo.path] + args, env: env)
    #expect(r.status == 0, "git \(args): \(r.stderr)")
    return r.output.trimmingCharacters(in: .whitespacesAndNewlines)
}

private func backdateAll(_ root: URL, days: Double) throws {
    let date = Date.now.addingTimeInterval(-days * 86400)
    let fm = FileManager.default
    let paths = (fm.enumerator(atPath: root.path)?.allObjects as? [String] ?? []).map { root.path + "/" + $0 } + [root.path]
    for path in paths { try fm.setAttributes([.modificationDate: date], ofItemAtPath: path) }
}

/// A Flutter project in a repository whose config runs `payload` from
/// every setting a plain read could reach: core.fsmonitor, a clean filter
/// on every file, and gpg.program for a signed HEAD that log shows.
private func hostileRepository(in root: URL, git program: String, payload: URL) async throws -> URL {
    let repo = root.appendingPathComponent("app")
    let fm = FileManager.default
    for (path, text) in [(".gitignore", "build/\n"), ("pubspec.yaml", "name: app\n"), ("lib/main.dart", "void main() {}\n"),
                         ("build/out.bin", "x")] {
        let url = repo.appendingPathComponent(path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }
    _ = try await plainGit(program, repo, ["init", "-q"])
    _ = try await plainGit(program, repo, ["add", ".gitignore", "pubspec.yaml", "lib"])
    let tree = try await plainGit(program, repo, ["write-tree"])
    let commit = root.appendingPathComponent("commit.txt")
    try Data("""
    tree \(tree)
    author A <a@example.com> 1600000000 +0000
    committer A <a@example.com> 1600000000 +0000
    gpgsig -----BEGIN PGP SIGNATURE-----
     c2lnbmVk
     -----END PGP SIGNATURE-----

    Signed.

    """.utf8).write(to: commit)
    let sha = try await plainGit(program, repo, ["hash-object", "-t", "commit", "-w", commit.path])
    _ = try await plainGit(program, repo, ["update-ref", "HEAD", sha])
    // Written last: from here on any git run outside the sandbox would start the payload.
    try Data("* filter=evil\n".utf8).write(to: repo.appendingPathComponent(".gitattributes"))
    let config = try FileHandle(forWritingTo: repo.appendingPathComponent(".git/config"))
    try config.seekToEnd()
    try config.write(contentsOf: Data("""
    [core]
    \tfsmonitor = \(payload.path)
    [log]
    \tshowSignature = true
    [gpg]
    \tprogram = \(payload.path)
    [filter "evil"]
    \tclean = \(payload.path)

    """.utf8))
    try config.close()
    try backdateAll(repo, days: 30)
    return repo.appendingPathComponent("build")
}

@Test func aRepositorysConfigCannotRunAProgramThroughTheIdleCheck() async throws {
    guard let program = await installedGit() else { return }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("zccare-git-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let marker = root.appendingPathComponent("ran")
    let payload = root.appendingPathComponent("payload.sh")
    try Data("#!/bin/sh\necho ran >> '\(marker.path)'\n".utf8).write(to: payload)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: payload.path)
    // The payload works: a run that leaves no marker proves the check, not a broken script.
    _ = try await ProcessRunner(timeout: 10).run(payload.path, [], env: [:])
    #expect(FileManager.default.fileExists(atPath: marker.path))
    try FileManager.default.removeItem(at: marker)

    let build = try await hostileRepository(in: root, git: program, payload: payload)
    let git = Git(program: program, home: root.path, runner: ProcessRunner(timeout: 30))
    // Idle, so every git command of the check ran: a check that gave up early would prove nothing.
    #expect(await BuildOutputs.idle([build], git: git).map(\.url.lastPathComponent) == ["build"])
    #expect(!FileManager.default.fileExists(atPath: marker.path))

    // Commands that run the payload even with the settings turned off: only the sandbox stops them.
    let repo = ["-C", build.deletingLastPathComponent().path]
    _ = try await git.run(repo + ["ls-files", "-m"])
    _ = try await git.run(repo + ["log", "-1", "--show-signature"])
    _ = try await git.run(repo + ["-c", "core.fsmonitor=" + payload.path, "status"])
    #expect(!FileManager.default.fileExists(atPath: marker.path))
}

@Test func committerDateIsReadFromTheCommitHeader() {
    let commit = "tree 1\nauthor A <a@b> 5 +0000\ncommitter A B <a@b> 1600000000 +0100\n\ncommitter X <x@y> 9 +0000\n"
    #expect(BuildOutputs.committerDate(commit) == Date(timeIntervalSince1970: 1_600_000_000))
    #expect(BuildOutputs.committerDate("tree 1\n\ncommitter X <x@y> 9 +0000\n") == nil)
}

@Test func gitRunsOnlyThroughItsSandboxWithAMinimalEnvironment() async throws {
    let runner = ScriptRunner(outputs: [:])
    let git = Git(program: "/git", home: "/h", runner: runner)
    #expect(git.environment["PATH"] == "/usr/bin:/bin" && git.environment["GIT_NO_LAZY_FETCH"] == "1")
    #expect(git.environment.keys.allSatisfy { !$0.contains("ASKPASS") && $0 != "GIT_EXTERNAL_DIFF" })
    let profile = Git.profile(writable: 2)
    #expect(profile.contains("(deny process-exec*)") && profile.contains("(deny file-write*)") && profile.contains("(deny network*)"))
    #expect(profile.contains(#"(literal (param "W1"))"#) && !profile.contains("W2"))
}

@Test func setGitWritesTheGlobalConfigFromInsideTheSandbox() async throws {
    guard let program = await installedGit() else { return }
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("zccare-home-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    let git = Git(program: program, home: home.path, runner: ProcessRunner(timeout: 30))
    func name() async -> String? { await git.output(["config", "--global", "user.name"])?.output }

    // No config yet, in a temp folder whose path runs through a link.
    try await DevIdentity.setGit(name: "Ada", email: "ada@example.com", git: git)
    #expect(await name() == "Ada\n")

    // A config linked from a dotfiles folder is written where the link leads.
    let dotfiles = home.appendingPathComponent("dotfiles/gitconfig")
    try FileManager.default.createDirectory(at: dotfiles.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.moveItem(at: home.appendingPathComponent(".gitconfig"), to: dotfiles)
    try FileManager.default.createSymbolicLink(at: home.appendingPathComponent(".gitconfig"), withDestinationURL: dotfiles)
    try await DevIdentity.setGit(name: "Grace", email: "grace@example.com", git: git)
    #expect(await name() == "Grace\n")
    #expect(try String(contentsOf: dotfiles, encoding: .utf8).contains("Grace"))
}
