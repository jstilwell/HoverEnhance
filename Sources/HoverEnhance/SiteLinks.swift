import Foundation

/// Links to posts and videos whose media needs a lookup or plays as video.
enum SiteLinks {
    static let videoExtensions: Set<String> = ["mp4", "m4v", "mov", "m3u8"]

    private static let xHosts: Set<String> = [
        "x.com", "www.x.com", "mobile.x.com", "twitter.com", "www.twitter.com", "mobile.twitter.com",
        "fxtwitter.com", "vxtwitter.com", "fixupx.com",
    ]

    static func source(forLink url: URL) -> MediaSource? {
        guard ImageRules.isFetchable(url), let host = url.host()?.lowercased() else { return nil }
        if videoExtensions.contains(url.pathExtension.lowercased()) {
            return .video(url)
        }
        if let id = RedditGallery.id(fromLink: url) {
            return .redditGallery(id: id)
        }

        let parts = url.pathComponents
        switch host {
        case "v.redd.it":
            // v.redd.it/<id> is a Reddit-hosted video, served as HLS.
            guard parts.count >= 2, isAlphanumeric(parts[1]) else { return nil }
            return URL(string: "https://v.redd.it/\(parts[1])/HLSPlaylist.m3u8").map(MediaSource.video)

        case "streamable.com", "www.streamable.com":
            // streamable.com/<id>, or /e/<id> and /o/<id> for embeds.
            let id = parts.count == 2 ? parts[1] : (parts.count == 3 && ["e", "o", "s"].contains(parts[1]) ? parts[2] : nil)
            guard let id, isAlphanumeric(id) else { return nil }
            return .streamable(id: id)

        case _ where xHosts.contains(host):
            // <user>/status/<id>, optionally followed by /photo/1 or /video/1.
            guard parts.count >= 4, parts[2] == "status", isNumericID(parts[3]) else { return nil }
            return .tweet(id: parts[3])

        case "bsky.app":
            // profile/<handle or DID>/post/<rkey>
            guard parts.count >= 5, parts[1] == "profile", parts[3] == "post" else { return nil }
            return .blueskyPost(actor: parts[2], rkey: parts[4])

        case "instagram.com", "www.instagram.com":
            // p/<code>, reel/<code>, reels/<code>, tv/<code>; share links may put <user>/ first. A post's
            // song links to reels/audio/<id>, which isn't a post.
            let start = parts.count > 2 && ["p", "reel", "reels", "tv"].contains(parts[2]) ? 2 : 1
            guard parts.count > start + 1, ["p", "reel", "reels", "tv"].contains(parts[start]), parts[start + 1] != "audio",
                  SiteLinks.isToken(parts[start + 1], also: ["-", "_"]) else { return nil }
            return .instagram(code: parts[start + 1])

        case "redgifs.com", "www.redgifs.com", "v3.redgifs.com", "i.redgifs.com":
            // watch/<id>, ifr/<id> for embeds, and i/<id>[.jpg] for images. Ids are words run together,
            // written in lowercase by the API and capitalized in media file names.
            guard parts.count == 3, ["watch", "ifr", "i"].contains(parts[1]) else { return nil }
            let id = (parts[1] == "i" ? url.deletingPathExtension().lastPathComponent : parts[2]).lowercased()
            return isAlphanumeric(id) ? .redgifs(id: id) : nil

        case "erome.com", "www.erome.com":
            // a/<id>
            guard parts.count == 3, parts[1] == "a", isAlphanumeric(parts[2]) else { return nil }
            return .erome(album: parts[2])

        case "i.imgur.com":
            // .gifv is a web page around an MP4 of the same name.
            guard url.pathExtension.lowercased() == "gifv" else { return nil }
            return URL(string: "https://i.imgur.com/\(url.deletingPathExtension().lastPathComponent).mp4").map(MediaSource.video)

        default:
            return nil
        }
    }

    /// Up to 20 ASCII digits, as post and video ids are: a 64-bit number at most.
    /// Whether every character of `string` is an ASCII letter or digit, or one of `extra`: what may go into
    /// an address built from a link's parts.
    static func isToken(_ string: some StringProtocol, also extra: Set<Character> = []) -> Bool {
        string.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || extra.contains($0)) }
    }

    static func isNumericID(_ string: String) -> Bool {
        (1...20).contains(string.count) && string.allSatisfy { $0.isASCII && $0.isNumber }
    }

    private static func isAlphanumeric(_ string: String) -> Bool {
        !string.isEmpty && isToken(string)
    }
}
