import AVFoundation

/// What an audio or video file says about itself in its own tags (ID3, iTunes, QuickTime), which
/// Spotlight may not have indexed, and what its tracks are. Read with AVFoundation; nothing plays.
struct MediaMetadata: Sendable, Equatable {
    var title: String?
    var artist: String?
    var album: String?
    var albumArtist: String?
    var composer: String?
    var genre: String?
    var year: String?
    /// "3 of 12", or "3" without a total.
    var track: String?
    var disc: String?
    /// The cover, as image data.
    var artwork: Data?
    /// When a video was recorded.
    var recorded: Date?
    /// What it was recorded with, such as "Apple iPhone 15 Pro".
    var device: String?
    var frameRate: Double?
    var isHDR = false
    /// "48 kHz stereo".
    var audio: String?
    /// Whether there's a picture: a video, as opposed to audio.
    var hasVideo = false
    /// The video's size as shown, after any rotation.
    var pixelSize: CGSize?
    /// Seconds.
    var duration: Double?

    var isEmpty: Bool { self == MediaMetadata() }

    /// The size an MP3's ID3 tag gives in the ten bytes that start it, seven bits to a byte.
    static func id3Size(_ header: Data) -> Int? {
        let bytes = [UInt8](header.prefix(10))
        guard bytes.count == 10, bytes.starts(with: Array("ID3".utf8)) else { return nil }
        return bytes[6...].reduce(0) { $0 << 7 | Int($1 & 0x7F) }
    }

    /// The largest ID3 tag read. AVFoundation holds about three times a tag's size while reading it, and
    /// one can claim 256 MB, mostly as private data no card shows.
    static let largestID3Tag = 16 << 20

    /// The most ID3 frames read: AVFoundation's time grows with about the cube of how many there are, and it
    /// can't be stopped. A thousand take a third of a second, ten thousand many minutes, and a song has dozens.
    static let mostID3Frames = 500

    /// Whether a file's tags are quick to read, and small enough to: those in every place macOS may find them.
    /// shortcut: only ID3 tags are checked; an MP4's are read whatever their size.
    static func readsTags(of url: URL) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: url) else { return true }
        defer { try? file.close() }
        func read(_ count: Int, at offset: UInt64) -> Data {
            guard (try? file.seek(toOffset: offset)) != nil else { return Data() }
            return (try? file.read(upToCount: count)) ?? Data()
        }
        // Shared by all of a file's tags, so many can't add up to a long read.
        var left = largestID3Tag
        func isQuick(at start: UInt64) -> Bool {
            guard let size = id3Size(read(10, at: start)) else { return true }
            left -= size
            return left >= 0 && id3Frames(read(10 + size, at: start)) <= mostID3Frames
        }
        // macOS looks through the first 64 KB of an MP3 or AAC file.
        let opening = read(1 << 17, at: 0)
        let form = String(decoding: opening.prefix(4), as: UTF8.self)
        switch form {
        case "RF64", "BW64":
            // shortcut: WAVs over 4 GB show no tags, until their other way of writing sizes is read here.
            return false
        case "FORM", "RIFF":
            // An AIFF or WAV has its tag in a chunk of its own: the first that macOS takes for one.
            var start: UInt64 = 12
            for _ in 0 ..< 1000 {
                let header = [UInt8](read(8, at: start))
                guard header.count == 8 else { return true }
                start += 8
                if String(decoding: header[..<4], as: UTF8.self).uppercased() == "ID3 ", !isQuick(at: start) { return false }
                let size = (form == "FORM" ? Array(header[4...]) : header[4...].reversed()).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
                start += size + size % 2
            }
            // More than any real file has: a tag hidden behind them isn't worth looking for, or reading.
            return false
        case "fLaC", "OggS", "caff":
            return true
        default:
            // A movie has tags of its own, and those letters in it are only chance. Older ones don't start with
            // their type, but macOS looks for an MP3's tag only in a file not named as a movie.
            guard opening.dropFirst(4).prefix(4) != Data("ftyp".utf8), !["mov", "qt", "mp4", "m4v"].contains(url.pathExtension.lowercased())
            else { return true }
            var from = 0
            while let found = opening.range(of: Data("ID3".utf8), in: from ..< opening.count) {
                // Version 1 went by "TAG"; anything later is read as a tag, and only the first is.
                if found.upperBound < opening.count, opening[found.upperBound] >= 2 { return isQuick(at: UInt64(found.lowerBound)) }
                from = found.upperBound
            }
            return true
        }
    }

    /// How many frames an ID3 tag holds. Taggers disagree about how sizes are written and where frames start,
    /// so it's the most that any reading of it gives, up to just past `mostID3Frames`.
    static func id3Frames(_ tag: Data) -> Int {
        let raw = [UInt8](tag)
        guard raw.count > 20 else { return 0 }
        let isOld = raw[3] <= 2
        let (idLength, sizeLength, headerLength) = isOld ? (3, 3, 6) : (4, 4, 10)
        func frames(_ bytes: [UInt8], from start: Int, sizeBits: Int) -> Int {
            var offset = start, count = 0
            while offset + headerLength <= bytes.count, bytes[offset] != 0, count <= mostID3Frames {
                let size = bytes[(offset + idLength) ..< (offset + idLength + sizeLength)].reduce(0) { $0 << sizeBits | Int($1) }
                offset += headerLength + size
                count += 1
            }
            return count
        }
        // "Unsynchronized" tags have a zero put after each 0xFF.
        var plain = raw
        if raw[5] & 0x80 != 0 {
            plain = []
            plain.reserveCapacity(raw.count)
            for (index, byte) in raw.enumerated() where index <= 10 || byte != 0 || raw[index - 1] != 0xFF { plain.append(byte) }
        }
        return [raw, plain].flatMap { bytes -> [Int] in
            var starts = [10]
            if raw[5] & 0x40 != 0, !isOld, bytes.count >= 14 {
                // An extended header comes first, whose size counts itself in version 4 and not in 3.
                let sizes = [7, 8].map { bits in bytes[10 ..< 14].reduce(0) { $0 << bits | Int($1) } }
                starts += sizes.flatMap { [10 + $0, 14 + $0] }
            }
            return starts.flatMap { start in [7, 8].map { frames(bytes, from: start, sizeBits: $0) } }
        }.max() ?? 0
    }

    /// Nil for files AVFoundation can't open, or that have nothing to say.
    static func read(_ url: URL) async -> MediaMetadata? {
        let asset = AVURLAsset(url: url)
        let loaded = readsTags(of: url)
            ? try? await asset.load(.metadata, .tracks, .duration)
            : (try? await asset.load(.tracks, .duration)).map { ([AVMetadataItem](), $0, $1) }
        guard let (items, tracks, duration) = loaded else { return nil }
        var tags: [AVMetadataIdentifier: Tag] = [:]
        for item in items {
            guard let identifier = item.identifier, tags[identifier] == nil else { continue }
            tags[identifier] = Tag(string: try? await item.load(.stringValue), data: try? await item.load(.dataValue),
                                   date: try? await item.load(.dateValue))
        }
        var metadata = MediaMetadata(tags: tags)
        for track in tracks {
            switch track.mediaType {
            case .video:
                metadata.hasVideo = true
                guard metadata.pixelSize == nil,
                      let (rate, size, transform, traits) = try? await track.load(.nominalFrameRate, .naturalSize, .preferredTransform, .mediaCharacteristics)
                else { continue }
                let shown = size.applying(transform)
                metadata.pixelSize = CGSize(width: abs(shown.width), height: abs(shown.height))
                // Files can hold anything, and a huge value would crash the rounding that shows it.
                metadata.frameRate = rate > 0 && rate < 1e4 ? Double(rate) : nil
                metadata.isHDR = traits.contains(.containsHDRVideo)
            case .audio:
                guard metadata.audio == nil, let formats = try? await track.load(.formatDescriptions),
                      let format = formats.first.flatMap({ CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee }) else { continue }
                metadata.audio = audioDescription(sampleRate: format.mSampleRate, channels: Int(format.mChannelsPerFrame))
            default:
                continue
            }
        }
        metadata.duration = duration.seconds > 0 && duration.seconds < 1e9 ? duration.seconds : nil
        return metadata.isEmpty ? nil : metadata
    }

    /// One tag's value, in whichever forms it has.
    struct Tag: Sendable, Equatable {
        var string: String?
        var data: Data?
        var date: Date?
    }

    /// The first tag found for each detail, across the tag formats that hold it.
    init(tags: [AVMetadataIdentifier: Tag] = [:]) {
        func string(_ identifiers: AVMetadataIdentifier...) -> String? {
            identifiers.lazy.compactMap { tags[$0]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
        }
        func data(_ identifiers: AVMetadataIdentifier...) -> Data? {
            identifiers.lazy.compactMap { tags[$0]?.data }.first { !$0.isEmpty }
        }
        title = string(.id3MetadataTitleDescription, .iTunesMetadataSongName, .quickTimeMetadataTitle, .commonIdentifierTitle)
        artist = string(.id3MetadataLeadPerformer, .iTunesMetadataArtist, .quickTimeMetadataArtist, .commonIdentifierArtist)
        album = string(.id3MetadataAlbumTitle, .iTunesMetadataAlbum, .quickTimeMetadataAlbum, .commonIdentifierAlbumName)
        albumArtist = string(.id3MetadataBand, .iTunesMetadataAlbumArtist)
        composer = string(.id3MetadataComposer, .iTunesMetadataComposer, .quickTimeMetadataComposer)
        genre = string(.id3MetadataContentType, .iTunesMetadataUserGenre, .quickTimeMetadataGenre).flatMap(Self.genre)
        year = string(.id3MetadataYear, .id3MetadataRecordingTime, .iTunesMetadataReleaseDate, .quickTimeMetadataYear)
            .flatMap { $0.firstMatch(of: /\d{4}/).map { String($0.output) } }
        track = string(.id3MetadataTrackNumber).flatMap(Self.position) ?? data(.iTunesMetadataTrackNumber).flatMap(Self.position)
        disc = string(.id3MetadataPartOfASet).flatMap(Self.position) ?? data(.iTunesMetadataDiscNumber).flatMap(Self.position)
        artwork = data(.id3MetadataAttachedPicture, .iTunesMetadataCoverArt, .quickTimeMetadataArtwork, .commonIdentifierArtwork)
        recorded = [AVMetadataIdentifier.quickTimeMetadataCreationDate, .commonIdentifierCreationDate].lazy.compactMap { identifier in
            tags[identifier].flatMap { $0.date ?? $0.string.flatMap(Self.date) }
        }.first
        device = FileDetails.cameraName(make: string(.quickTimeMetadataMake, .commonIdentifierMake),
                                        model: string(.quickTimeMetadataModel, .commonIdentifierModel))
    }

    /// ID3's "3/12" as "3 of 12", and "3" as it is.
    static func position(_ text: String) -> String? {
        let parts = text.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let number = parts.first.flatMap({ Int($0) }), number > 0 else { return nil }
        guard parts.count > 1, let total = Int(parts[1]), total > 0 else { return String(number) }
        return "\(number) of \(total)"
    }

    /// iTunes's track and disc atoms: two reserved bytes, then the number and the total, big-endian.
    static func position(_ data: Data) -> String? {
        let bytes = [UInt8](data)
        guard bytes.count >= 6 else { return nil }
        let number = Int(bytes[2]) << 8 | Int(bytes[3]), total = Int(bytes[4]) << 8 | Int(bytes[5])
        guard number > 0 else { return nil }
        return total > 0 ? "\(number) of \(total)" : String(number)
    }

    /// ID3v1 genres appear as "(13)", sometimes followed by the name; only a name is worth showing.
    static func genre(_ text: String) -> String? {
        guard let match = text.firstMatch(of: /^\(\d+\)(.*)$/) else { return text }
        let rest = match.1.trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? nil : rest
    }

    /// QuickTime's creation date, written as ISO 8601 text.
    static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: .iso8601)) ?? ISO8601DateFormatter().date(from: text)
    }

    /// "48 kHz stereo", "22.05 kHz mono", "48 kHz, 6 channels".
    static func audioDescription(sampleRate: Double, channels: Int) -> String? {
        // A file can claim any rate, even an infinite one, which Int can't hold; real ones end well under this.
        guard sampleRate > 0, sampleRate < 100_000_000 else { return nil }
        let kilohertz = sampleRate / 1000
        let rate = (kilohertz.rounded() == kilohertz ? String(Int(kilohertz)) : String(format: "%g", kilohertz)) + " kHz"
        return switch channels {
        case 1: rate + " mono"
        case 2: rate + " stereo"
        case let count where count > 2: "\(rate), \(count) channels"
        default: rate
        }
    }
}
