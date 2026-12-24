import Foundation
import Testing
@testable import HoverEnhance

/// A fresh folder for one test; it's removed when the test ends.
private final class Scratch {
    let folder = FileManager.default.temporaryDirectory.appending(path: "HoverEnhanceTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    @discardableResult
    func run(_ tool: String, _ arguments: [String], in directory: URL? = nil) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.currentDirectoryURL = directory ?? folder
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}

/// One at a time: checking one app's files drops the checks still waiting for another's.
@Suite(.serialized) struct AppBundleInfoTests {
    private let finder = URL(filePath: "/System/Library/CoreServices/Finder.app")

    @Test func systemAppsHaveVersionsAndArchitectures() throws {
        let info = try #require(AppBundleInfo.read(finder))
        #expect(info.bundleID == "com.apple.finder")
        #expect(info.version != nil)
        #expect(info.architectures.contains("Apple silicon"))
        #expect(AppBundleInfo.read(URL(filePath: "/System/Library/CoreServices", directoryHint: .isDirectory)) == nil)
    }

    @Test func signaturesSayWhoSigned() throws {
        // Checking all of Finder's files can outlast the card's 4 seconds while the other tests run.
        #expect(AppBundleInfo.signature(of: finder, timeout: 60) == "Apple")

        let scratch = try Scratch()
        let adHoc = scratch.folder.appending(path: "adhoc")
        try FileManager.default.copyItem(at: URL(filePath: "/usr/bin/true"), to: adHoc)
        #expect(try scratch.run("/usr/bin/codesign", ["--force", "--sign", "-", adHoc.path(percentEncoded: false)]) == 0)
        #expect(AppBundleInfo.signature(of: adHoc, timeout: 60) == "Ad hoc, no developer")

        let unsigned = scratch.folder.appending(path: "unsigned")
        try FileManager.default.copyItem(at: adHoc, to: unsigned)
        #expect(try scratch.run("/usr/bin/codesign", ["--remove-signature", unsigned.path(percentEncoded: false)]) == 0)
        #expect(AppBundleInfo.signature(of: unsigned, timeout: 60) == "Not signed")
    }

    @Test func onlyAppleIssuedCertificatesVouchForTheirName() throws {
        // A tiny program signed with a self-signed certificate named like a Developer ID; see Fixtures/README.md.
        let fake = try #require(Bundle.module.url(forResource: "fake-developer-id", withExtension: nil, subdirectory: "Fixtures/signing"))
        let signature = try #require(AppBundleInfo.signature(of: fake, timeout: 60))
        #expect(signature.hasPrefix("Unverified certificate “Developer ID Application: Fake Developer (ABCDE12345)”"), "\(signature)")
    }

    @Test func signaturesCheckEveryFile() throws {
        let scratch = try Scratch()
        func app(_ name: String) throws -> URL {
            let app = scratch.folder.appending(path: "\(name).app", directoryHint: .isDirectory)
            let contents = app.appending(path: "Contents")
            try FileManager.default.createDirectory(at: contents.appending(path: "MacOS"), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: contents.appending(path: "Resources"), withIntermediateDirectories: true)
            let plist: [String: Any] = ["CFBundleIdentifier": "test.\(name)", "CFBundleExecutable": name]
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: contents.appending(path: "Info.plist"))
            try FileManager.default.copyItem(at: URL(filePath: "/usr/bin/true"), to: contents.appending(path: "MacOS/\(name)"))
            try Data("as signed".utf8).write(to: contents.appending(path: "Resources/notes.txt"))
            #expect(try scratch.run("/usr/bin/codesign", ["--force", "--sign", "-", app.path(percentEncoded: false)]) == 0)
            return app
        }
        #expect(AppBundleInfo.signature(of: try app("Intact"), timeout: 60) == "Ad hoc, no developer")
        let changed = try app("Changed")
        try Data("changed".utf8).write(to: changed.appending(path: "Contents/Resources/notes.txt"))
        #expect(AppBundleInfo.signature(of: changed, timeout: 60) == "Ad hoc, no developer · files changed since signing")

        // A file that can't be read isn't one that changed.
        let locked = try app("Locked")
        let notes = locked.appending(path: "Contents/Resources/notes.txt").path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: notes)
        #expect(AppBundleInfo.signature(of: locked, timeout: 60) == "Ad hoc, no developer · files not checked")
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: notes)

        // The Intel half of a program is checked too, though this Mac may not run it. It comes first in /usr/bin/true.
        let half = try app("Half")
        let program = try FileHandle(forUpdating: half.appending(path: "Contents/MacOS/Half"))
        try program.seek(toOffset: 16_500)
        try program.write(contentsOf: Data([0xFF]))
        try program.close()
        #expect(AppBundleInfo.signature(of: half, timeout: 60) != "Ad hoc, no developer")
    }

    @Test func aCheckThatNeverEndsDoesntHoldUpTheRest() throws {
        let scratch = try Scratch()
        // Not named .app, so nothing on this Mac registers it.
        func bundle(_ name: String) throws -> URL {
            let bundle = scratch.folder.appending(path: name, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: bundle.appending(path: "Contents/MacOS"), withIntermediateDirectories: true)
            let plist: [String: Any] = ["CFBundleIdentifier": "test.\(name)", "CFBundleExecutable": name]
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: bundle.appending(path: "Contents/Info.plist"))
            try FileManager.default.copyItem(at: URL(filePath: "/usr/bin/true"), to: bundle.appending(path: "Contents/MacOS/\(name)"))
            #expect(try scratch.run("/usr/bin/codesign", ["--force", "--sign", "-", bundle.path(percentEncoded: false)]) == 0)
            return bundle
        }
        let stuck = try bundle("Stuck"), good = try bundle("Good"), waiting = try bundle("Waiting")
        // Reading a named pipe waits for something to write to it.
        let seal = stuck.appending(path: "Contents/_CodeSignature/CodeResources").path(percentEncoded: false)
        try FileManager.default.removeItem(atPath: seal)
        #expect(mkfifo(seal, 0o600) == 0)
        defer {
            let writer = open(seal, O_WRONLY | O_NONBLOCK)
            if writer >= 0 { close(writer) }
        }
        #expect(AppBundleInfo.FileSeals.check(stuck, timeout: 0.3) == nil)
        // One already waiting behind it is checked too, the next time it's asked about.
        #expect(AppBundleInfo.FileSeals.check(waiting, timeout: 0.3) == nil)
        #expect(AppBundleInfo.FileSeals.check(waiting, timeout: 60, stuckAfter: 0.1) == .intact)
        #expect(AppBundleInfo.FileSeals.check(good, timeout: 60, stuckAfter: 0.1) == .intact)
    }

    @Test func appRowsAndASignatureStillLoading() throws {
        var details = FileDetails()
        details.app = AppBundleInfo(version: "26.0 (21622)", bundleID: "com.apple.Safari", architectures: ["Apple silicon", "Intel"],
                                    minimumSystem: "macOS 26.0")
        let rows = details.rows(pathStyle: .full, signature: .loading)
        #expect(rows.map(\.label) == ["Version", "Bundle ID", "Built for", "Requires", "Signed by"])
        #expect(rows[2].value == .text("Apple silicon and Intel"))
        #expect(rows[4].value == .loading && rows[4].copyText == nil)
        #expect(details.rows(pathStyle: .full, signature: .failed).count == 4)
    }

    @Test func onlyWantedAppDetailsAreKept() {
        let details = FileDetails.load(finder, options: FileCardOptions(hidden: [.appVersion, .architectures]))
        #expect(details.app?.bundleID == "com.apple.finder")
        #expect(details.app?.version == nil && details.app?.architectures == [])
        #expect(FileDetails.load(finder, options: FileCardOptions(hidden: [.appVersion, .bundleID, .architectures, .minimumSystem, .signature])).app == nil)
    }
}

struct GitRepositoryTests {
    @Test func headsAreBranchesOrCommits() {
        #expect(GitRepository.parseHead("ref: refs/heads/feature/finder-file-cards\n") == .branch("feature/finder-file-cards"))
        #expect(GitRepository.parseHead("88dc125aa0b1c2d3e4f5a6b7c8d9e0f1a2b3c4d5\n") == .detached("88dc125"))
        #expect(GitRepository.parseHead("garbage") == nil)
        // A reftable repository's stand-in, whatever branch it's on.
        #expect(GitRepository.parseHead("ref: refs/heads/.invalid\n") == nil)
    }

    @Test func originIsPreferredAmongRemotes() {
        let config = """
        [core]
        \trepositoryformatversion = 0
        [remote "upstream"]
        \turl = https://github.com/apple/swift.git
        [remote "origin"]
        \turl = git@github.com:jstilwell/HoverEnhance.git
        \tfetch = +refs/heads/*:refs/remotes/origin/*
        """
        #expect(GitRepository.remote(inConfig: config) == "git@github.com:jstilwell/HoverEnhance.git")
        #expect(GitRepository.remote(inConfig: "[remote \"fork\"]\n\turl = /tmp/fork\n") == "/tmp/fork")
        #expect(GitRepository.remote(inConfig: "[core]\n\tbare = false\n") == nil)
    }

    @Test func remotesAreShownWithoutSecrets() {
        #expect(GitRepository.withoutCredentials("https://ghp_secret@github.com/a/b.git") == "https://github.com/a/b.git")
        #expect(GitRepository.withoutCredentials("https://user:pass@example.com/a.git") == "https://example.com/a.git")
        #expect(GitRepository.withoutCredentials("ssh://git@example.com/a.git") == "ssh://git@example.com/a.git")
        #expect(GitRepository.withoutCredentials("git@github.com:a/b.git") == "git@github.com:a/b.git")
        // Too malformed to parse, here for its port.
        #expect(GitRepository.withoutCredentials("https://ghp_secret@github.com:x/a/b.git") == "https://github.com:x/a/b.git")
        #expect(GitRepository.withoutCredentials("ssh://git:secret@example.com:x/a.git") == "ssh://git@example.com:x/a.git")
        #expect(GitRepository.withoutCredentials("https://github.com:x/a@b.git") == "https://github.com:x/a@b.git")

        #expect(GitRepository.displayRemote("git@github.com:jstilwell/HoverEnhance.git") == "github.com/jstilwell/HoverEnhance")
        #expect(GitRepository.displayRemote("https://gitlab.com/group/project.git") == "gitlab.com/group/project")
        #expect(GitRepository.displayRemote("ssh://git@git.example.com:2222/team/repo.git") == "git.example.com/team/repo")
        #expect(GitRepository.webPage(of: "git@github.com:a/b.git") == URL(string: "https://github.com/a/b"))
        #expect(GitRepository.webPage(of: "ssh://git@git.example.com/team/repo.git") == nil)
    }

    @Test func repositoriesReadTheirBranchAndRemote() async throws {
        let scratch = try Scratch()
        let repo = scratch.folder.appending(path: "repo", directoryHint: .isDirectory)
        let path = repo.path(percentEncoded: false)
        func run(_ arguments: [String]) throws {
            // Only the test runs Git, to make a real repository; the app reads it without Git.
            #expect(try scratch.run("/usr/bin/git", ["-c", "user.name=Test", "-c", "user.email=test@example.com", "-C", path] + arguments) == 0)
        }
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        try run(["init", "-q", "-b", "main"])
        try run(["remote", "add", "origin", "https://token123@github.com/someone/project.git"])
        try Data("one".utf8).write(to: repo.appending(path: "a.txt"))
        try run(["add", "a.txt"])
        try run(["commit", "-q", "-m", "first"])

        #expect(GitRepository.read(repo) == GitRepository(head: .branch("main"), remote: "https://github.com/someone/project.git"))

        // A worktree's .git is a file pointing at the real one; its remote comes from the main repository.
        let worktree = scratch.folder.appending(path: "worktree", directoryHint: .isDirectory)
        try run(["worktree", "add", "-q", "-b", "side", worktree.path(percentEncoded: false)])
        #expect(GitRepository.read(worktree) == GitRepository(head: .branch("side"), remote: "https://github.com/someone/project.git"))
        // However the folder's URL is written.
        #expect(GitRepository.read(URL(filePath: String(worktree.path(percentEncoded: false).dropLast())))?.head == .branch("side"))

        #expect(GitRepository.read(scratch.folder) == nil)
    }

    @Test func linksInARepositoryArentFollowedToAServer() throws {
        // No server to reach here, so the links lead where macOS can go and the app can't tell: folders nested,
        // through more links, past the longest path there is.
        let scratch = try Scratch()
        let name = String(repeating: "d", count: 195)
        for (link, path) in [("one", "\(name)/\(name)/\(name)"), ("two", "one/\(name)/\(name)")] {
            try FileManager.default.createDirectory(at: scratch.folder.appending(path: path), withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(atPath: scratch.folder.appending(path: link).path(percentEncoded: false), withDestinationPath: path)
        }
        // From the far end, since the whole is too long to remove at once.
        defer { try? FileManager.default.removeItem(at: scratch.folder.appending(path: "one/\(name)")) }
        let repo = scratch.folder.appending(path: "repo", directoryHint: .isDirectory)
        let away = scratch.folder.appending(path: "two/git", directoryHint: .isDirectory)
        for git in [repo.appending(path: ".git"), away] {
            try FileManager.default.createDirectory(at: git, withIntermediateDirectories: true)
            try Data("ref: refs/heads/main\n".utf8).write(to: git.appending(path: "HEAD"))
        }
        let config = Data("[remote \"origin\"]\n\turl = https://example.com/a.git\n".utf8)
        try config.write(to: away.appending(path: "config"))
        let linkedConfig = repo.appending(path: ".git/config")
        try FileManager.default.createSymbolicLink(atPath: linkedConfig.path(percentEncoded: false), withDestinationPath: "../../two/git/config")
        #expect(try Data(contentsOf: linkedConfig) == config)
        #expect(GitRepository.read(repo) == GitRepository(head: .branch("main"), remote: nil))
        let linked = scratch.folder.appending(path: "linked", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: linked, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: linked.appending(path: ".git").path(percentEncoded: false), withDestinationPath: "../two/git")
        #expect(GitRepository.read(linked) == nil)
        // One that stays on this Mac is.
        let local = scratch.folder.appending(path: "local", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: local.appending(path: ".git").path(percentEncoded: false), withDestinationPath: "../repo/.git")
        #expect(GitRepository.read(local)?.head == .branch("main"))
    }

    @Test func aCommonDirectoryIsFoundInsideTheGitDirectory() throws {
        let scratch = try Scratch()
        let gitDirectory = scratch.folder.appending(path: ".git", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: gitDirectory.appending(path: "shared"), withIntermediateDirectories: true)
        try Data("ref: refs/heads/main\n".utf8).write(to: gitDirectory.appending(path: "HEAD"))
        try Data("shared\n".utf8).write(to: gitDirectory.appending(path: "commondir"))
        try Data("[remote \"origin\"]\n\turl = https://example.com/inside.git\n".utf8).write(to: gitDirectory.appending(path: "shared/config"))
        // Where it would be if `commondir` were taken as relative to the folder instead, as it once was.
        try FileManager.default.createDirectory(at: scratch.folder.appending(path: "shared"), withIntermediateDirectories: true)
        try Data("[remote \"origin\"]\n\turl = https://example.com/outside.git\n".utf8).write(to: scratch.folder.appending(path: "shared/config"))

        #expect(GitRepository.read(scratch.folder)?.remote == "https://example.com/inside.git")
    }

    @Test func hoveringARepositoryRunsNothingInIt() throws {
        let scratch = try Scratch()
        let marker = scratch.folder.appending(path: "ran")
        let payload = scratch.folder.appending(path: "payload.sh")
        try Data("#!/bin/sh\ntouch '\(marker.path(percentEncoded: false))'\n".utf8).write(to: payload)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: payload.path(percentEncoded: false))
        let repo = scratch.folder.appending(path: "repo", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: repo.appending(path: ".git"), withIntermediateDirectories: true)
        try Data("ref: refs/heads/main\n".utf8).write(to: repo.appending(path: ".git/HEAD"))
        let config = "[core]\n\tfsmonitor = \(payload.path(percentEncoded: false))\n[filter \"evil\"]\n\tclean = \(payload.path(percentEncoded: false))\n"
        try Data(config.utf8).write(to: repo.appending(path: ".git/config"))
        try Data("* filter=evil\n".utf8).write(to: repo.appending(path: ".gitattributes"))
        try Data("x".utf8).write(to: repo.appending(path: "file.txt"))

        let details = FileDetails.load(repo, options: FileCardOptions())
        #expect(details.git?.head == .branch("main"))
        #expect(!FileManager.default.fileExists(atPath: marker.path(percentEncoded: false)))
    }

    @Test func gitRows() {
        var details = FileDetails()
        details.git = GitRepository(head: .detached("88dc125"), remote: "git@github.com:a/b.git")
        let rows = details.rows(pathStyle: .full)
        #expect(rows.map(\.label) == ["Branch", "Remote"])
        #expect(rows[0].value == .text("Detached at 88dc125") && rows[0].copyText == "88dc125")
        #expect(rows[1].value == .link("github.com/a/b", URL(string: "https://github.com/a/b")!))
        #expect(rows[1].copyText == "git@github.com:a/b.git")
    }
}

struct WebEngineTests {
    /// If this breaks, the browser's web content is never switched on and its previews quietly stop.
    @Test func chromiumAndElectronAreFoundByTheirFrameworks() throws {
        let scratch = try Scratch()
        func app(_ name: String, frameworks: [String]) throws -> URL {
            let bundle = scratch.folder.appending(path: "\(name).app", directoryHint: .isDirectory)
            for path in frameworks {
                try FileManager.default.createDirectory(at: bundle.appending(path: "Contents/Frameworks/\(path)"), withIntermediateDirectories: true)
            }
            if frameworks.isEmpty { try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true) }
            return bundle
        }
        #expect(WebEngine(appAt: try app("Chat", frameworks: ["Electron Framework.framework"])) == .electron)
        #expect(WebEngine(appAt: try app("Browser", frameworks: ["Browser Framework.framework/Helpers"])) == .chromium)
        #expect(WebEngine(appAt: try app("Plain", frameworks: ["Sparkle.framework"])) == nil)
        #expect(WebEngine(appAt: try app("Empty", frameworks: [])) == nil)
    }
}
