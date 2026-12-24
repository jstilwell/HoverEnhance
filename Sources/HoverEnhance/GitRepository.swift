import Foundation

/// A Git repository's branch and remote, read from its files. Git itself is never run: a repository's
/// settings can have it run commands, and a hovered folder may have come from anywhere.
struct GitRepository: Sendable, Equatable {
    enum Head: Sendable, Equatable {
        case branch(String)
        /// A commit checked out directly, by its short hash.
        case detached(String)
    }

    var head: Head?
    /// The origin remote's URL, or the first remote's, with any credentials taken out.
    var remote: String?

    /// Nil unless `folder` is the top of a repository. Reads `.git` directly rather than running Git.
    static func read(_ folder: URL) -> GitRepository? {
        guard let gitDirectory = gitDirectory(of: folder) else { return nil }
        let common = commonDirectory(of: gitDirectory)
        let head = text(at: gitDirectory.appending(path: "HEAD")).flatMap(parseHead)
        let config = text(at: common.appending(path: "config"))
        return GitRepository(head: head, remote: config.flatMap(remote(inConfig:)).map(withoutCredentials))
    }

    /// Worktrees keep their own HEAD but share the main repository's config.
    private static func commonDirectory(of gitDirectory: URL) -> URL {
        guard let text = text(at: gitDirectory.appending(path: "commondir")) else { return gitDirectory }
        let common = URL(filePath: text.trimmingCharacters(in: .whitespacesAndNewlines), directoryHint: .isDirectory, relativeTo: gitDirectory).standardized
        return mayFollow(common, from: gitDirectory) ? common : gitDirectory
    }

    /// Whether a path named by a file in `folder` may be read. A downloaded folder can name any path, so one
    /// on this Mac can't send HoverEnhance to a server: a network volume, or a folder that mounts one when
    /// it's opened.
    static func mayFollow(_ url: URL, from folder: URL) -> Bool {
        isOnThisMac(url) || !isOnThisMac(folder)
    }

    private static func isOnThisMac(_ url: URL) -> Bool {
        var parts = url.standardizedFileURL.pathComponents.map { $0.lowercased() }
        if parts.starts(with: ["/", "system", "volumes", "data"]) { parts.removeSubrange(1 ... 3) }
        // Told by name alone: even asking about something in these can mount the server it names.
        if parts.count > 1, ["net", "home", "network"].contains(parts[1]) { return false }
        return (try? url.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal ?? true
    }

    /// `.git` is a folder, or for worktrees and submodules a file naming the real one. Either way the Git
    /// directory comes back as a directory URL, since paths in it (`commondir`) are relative to it.
    private static func gitDirectory(of folder: URL) -> URL? {
        let folder = URL(filePath: folder.path(percentEncoded: false), directoryHint: .isDirectory)
        let dotGit = folder.appending(path: ".git")
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dotGit.path(percentEncoded: false), isDirectory: &isFolder) else { return nil }
        if isFolder.boolValue { return folder.appending(path: ".git", directoryHint: .isDirectory) }
        guard let text = text(at: dotGit), text.hasPrefix("gitdir:") else { return nil }
        let path = text.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespacesAndNewlines)
        let directory = URL(filePath: path, directoryHint: .isDirectory, relativeTo: folder).standardized
        return mayFollow(directory, from: folder) ? directory : nil
    }

    /// The start of a small file. A repository can come from anywhere, and these files are never large in
    /// a real one, so a huge one isn't read whole.
    private static func text(at url: URL, upTo limit: Int = 1 << 20) -> String? {
        guard FileDetails.isRegularFile(url), let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: limit)).map { String(decoding: $0, as: UTF8.self) }
    }

    static func parseHead(_ text: String) -> Head? {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.hasPrefix("ref: refs/heads/") {
            let branch = String(line.dropFirst("ref: refs/heads/".count))
            // shortcut: a reftable repository's HEAD always names ".invalid", and its real branch, in
            // .git/reftable, isn't read; read it if Git makes reftable its default.
            return branch == ".invalid" ? nil : .branch(branch)
        }
        if line.count >= 7, line.allSatisfy(\.isHexDigit) { return .detached(String(line.prefix(7))) }
        return nil
    }

    /// The `url` of `[remote "origin"]`, or of the first remote listed.
    static func remote(inConfig config: String) -> String? {
        var remotes: [(name: String, url: String)] = []
        var section: String?
        for rawLine in config.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                // [remote "origin"]
                let parts = line.dropFirst().dropLast().split(separator: "\"")
                section = parts.count >= 2 && parts[0].trimmingCharacters(in: .whitespaces) == "remote" ? String(parts[1]) : nil
            } else if let name = section, let equals = line.firstIndex(of: "="),
                      line[..<equals].trimmingCharacters(in: .whitespaces) == "url" {
                remotes.append((name, line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)))
            }
        }
        return (remotes.first { $0.name == "origin" } ?? remotes.first)?.url
    }

    /// An https remote can carry a token as its user or password ("https://token@host/…"); it
    /// shouldn't be shown or copied. An ssh remote's user ("ssh://git@host/…") is needed and kept.
    static func withoutCredentials(_ remote: String) -> String {
        guard var components = URLComponents(string: remote) else { return strippingCredentials(fromUnparsed: remote) }
        guard let scheme = components.scheme?.lowercased(), components.user != nil || components.password != nil else { return remote }
        components.password = nil
        if scheme == "http" || scheme == "https" { components.user = nil }
        return components.string ?? remote
    }

    /// The same for a remote too malformed to parse ("https://token@host:port/…" with a port that isn't a
    /// number): everything before the authority's last "@", or for other schemes all but the user.
    private static func strippingCredentials(fromUnparsed remote: String) -> String {
        guard let schemeEnd = remote.range(of: "://") else { return remote }
        let authorityEnd = remote[schemeEnd.upperBound...].firstIndex(of: "/") ?? remote.endIndex
        guard let at = remote[schemeEnd.upperBound ..< authorityEnd].lastIndex(of: "@") else { return remote }
        let scheme = remote[..<schemeEnd.lowerBound].lowercased()
        let userInfo = remote[schemeEnd.upperBound ..< at]
        let kept = scheme == "http" || scheme == "https" ? "" : userInfo.prefix { $0 != ":" } + "@"
        return remote[..<schemeEnd.upperBound] + kept + remote[remote.index(after: at)...]
    }

    /// "github.com/jstilwell/HoverEnhance", from the https or scp-style ("git@host:path") URL.
    static func displayRemote(_ remote: String) -> String {
        var text = remote
        if let components = URLComponents(string: remote), let host = components.host {
            text = host + components.path
        } else if let at = remote.firstIndex(of: "@"), let colon = remote[at...].firstIndex(of: ":") {
            text = remote[remote.index(after: at)..<colon] + "/" + remote[remote.index(after: colon)...]
        }
        if text.hasSuffix(".git") { text.removeLast(4) }
        return text
    }

    /// The remote's web page, for hosts known to have one at the same path.
    static func webPage(of remote: String) -> URL? {
        let page = displayRemote(remote)
        let hosts = ["github.com", "gitlab.com", "bitbucket.org", "codeberg.org"]
        guard hosts.contains(where: { page.hasPrefix($0 + "/") }) else { return nil }
        return URL(string: "https://" + page)
    }
}
