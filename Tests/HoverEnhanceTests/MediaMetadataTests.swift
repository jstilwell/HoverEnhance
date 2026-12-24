import AppKit
import AVFoundation
import Foundation
import Testing
@testable import HoverEnhance

struct MediaMetadataTests {
    private func fixture(_ name: String) throws -> URL {
        let parts = name.split(separator: ".")
        return try #require(Bundle.module.url(forResource: String(parts[0]), withExtension: String(parts[1]), subdirectory: "Fixtures"))
    }

    @Test(arguments: ["tagged.mp3", "tagged.m4a"])
    func songTagsAreRead(_ name: String) async throws {
        let metadata = try #require(await MediaMetadata.read(try fixture(name)))
        #expect(metadata.title == "Example Song")
        #expect(metadata.artist == "Example Artist")
        #expect(metadata.album == "Example Album")
        #expect(metadata.albumArtist == "Example Album Artist")
        #expect(metadata.composer == "Example Composer")
        #expect(metadata.genre == "Ambient")
        #expect(metadata.year == "2024")
        #expect(metadata.track == "3 of 12")
        #expect(metadata.disc == "1 of 2")
        #expect(metadata.audio == "22.05 kHz mono")
        let artwork = try #require(metadata.artwork)
        #expect(NSImage(data: artwork)?.size == CGSize(width: 48, height: 48))
        // A large preview decodes it at the size it's shown, as images from the web are.
        let shown = try #require(ImageDecoder.decode(artwork, from: URL(filePath: "/tmp/tagged.mp3"), maxPixelSize: 24))
        #expect(shown.image.size == CGSize(width: 24, height: 24) && shown.pixelSize == CGSize(width: 48, height: 48))
    }

    @Test func id3TagsAreSizedFromTheirHeader() throws {
        let small = try #require(MediaMetadata.id3Size(try Data(contentsOf: try fixture("tagged.mp3"))))
        #expect(small <= MediaMetadata.largestID3Tag)
        // The largest a tag can claim, seven bits to each size byte.
        #expect(MediaMetadata.id3Size(Data([0x49, 0x44, 0x33, 4, 0, 0, 0x7F, 0x7F, 0x7F, 0x7F])) == 268_435_455)
        #expect(MediaMetadata.id3Size(Data("not a tag!".utf8)) == nil)
    }

    @Test func tagsThatWouldTakeTooLongArentRead() throws {
        // AVFoundation's time grows with about the cube of how many frames a tag has: 122 KB of them took minutes.
        func syncsafe(_ n: Int) -> Data { Data([21, 14, 7, 0].map { UInt8(n >> $0 & 0x7F) }) }
        func bigEndian(_ n: Int, _ count: Int = 4) -> Data { Data((0..<count).reversed().map { UInt8(n >> ($0 * 8) & 0xFF) }) }
        func tag(_ frames: Int, version: UInt8 = 4, flags: UInt8 = 0, extra: Data = Data()) -> Data {
            let text = Data([0]) + Data(repeating: 0x41, count: 199)
            let frame = switch version {
            case 2: Data("TT2".utf8) + bigEndian(text.count, 3) + text
            case 3: Data("TIT2".utf8) + bigEndian(text.count) + Data([0, 0]) + text
            default: Data("TIT2".utf8) + syncsafe(text.count) + Data([0, 0]) + text
            }
            let body = extra + (0..<frames).reduce(into: Data()) { data, _ in data += frame } + Data(count: 64)
            return Data("ID3".utf8) + Data([version, 0, flags]) + syncsafe(body.count) + body
        }
        for version: UInt8 in [2, 3, 4] {
            #expect(MediaMetadata.id3Frames(tag(40, version: version)) == 40, "\(version)")
            #expect(MediaMetadata.id3Frames(tag(2_000, version: version)) > MediaMetadata.mostID3Frames, "\(version)")
        }
        // Behind an extended header, whose size counts itself in version 4 and not in 3.
        #expect(MediaMetadata.id3Frames(tag(2_000, version: 4, flags: 0x40, extra: syncsafe(6) + Data([1, 0]))) > MediaMetadata.mostID3Frames)
        #expect(MediaMetadata.id3Frames(tag(2_000, version: 3, flags: 0x40, extra: bigEndian(6) + Data(count: 6))) > MediaMetadata.mostID3Frames)

        // One zero comes out after each 0xFF, and a tag that's little else is still read within its end.
        for body in [Data(repeating: 0, count: 30), Data([0xFF] + Array(repeating: 0, count: 29)), Data((0..<15).flatMap { _ in [0xFF, 0] as [UInt8] })] {
            for flags: UInt8 in [0x80, 0xC0] {
                #expect(MediaMetadata.id3Frames(Data("ID3".utf8) + Data([4, 0, flags]) + syncsafe(body.count) + body) <= 3)
            }
        }
        let padded = (0..<2_000).reduce(into: Data()) { data, _ in data += Data("PRIV".utf8) + syncsafe(3) + Data([0, 0, 0xFF, 0, 0, 1]) }
        #expect(MediaMetadata.id3Frames(Data("ID3".utf8) + Data([4, 0, 0x80]) + syncsafe(padded.count) + padded) > MediaMetadata.mostID3Frames)

        let folder = FileManager.default.temporaryDirectory.appending(path: "HoverEnhanceTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func readsTags(_ contents: Data, extension: String = "mp3") throws -> Bool {
            let file = folder.appending(path: "\(UUID().uuidString).\(`extension`)")
            try contents.write(to: file)
            return MediaMetadata.readsTags(of: file)
        }
        #expect(try readsTags(tag(40)))
        #expect(try !readsTags(tag(2_000)))
        let huge = Data("ID3".utf8) + Data([4, 0, 0, 0x7F, 0x7F, 0x7F, 0x7F])
        #expect(try !readsTags(huge))
        #expect(try readsTags(Data("not media".utf8)))
        // macOS also finds one a little way in, and uses the first there is.
        let sound = Data(repeating: 0x55, count: 60_000)
        #expect(try readsTags(sound + tag(40)))
        #expect(try !readsTags(sound + tag(2_000)))
        #expect(try readsTags(tag(40) + tag(2_000)))
        // Not in a container with tags of its own, where those letters are only chance.
        #expect(try readsTags(Data([0, 0, 0, 24]) + Data("ftypM4A ".utf8) + sound + huge))
        // An older movie doesn't start with its type, and only an MP3 or AAC file's name gets such a tag read.
        let old = Data([0, 0, 0, 8]) + Data("wide".utf8) + sound + huge
        #expect(try readsTags(old, extension: "MOV"))
        #expect(try !readsTags(old))
        // The large kinds of WAV keep their sizes elsewhere, so they aren't read.
        for form in ["RF64", "BW64"] { #expect(try !readsTags(Data(form.utf8) + sound), "\(form)") }
        // In an AIFF or WAV the tag is in a chunk of its own, after others.
        for (form, kind, name) in [("FORM", "AIFF", "ID3 "), ("RIFF", "WAVE", "id3 ")] {
            func chunk(_ id: String, _ data: Data) -> Data {
                Data(id.utf8) + (form == "FORM" ? bigEndian(data.count) : Data(bigEndian(data.count).reversed())) + data + Data(count: data.count % 2)
            }
            func file(_ tag: Data) -> Data { chunk(form, Data(kind.utf8) + chunk("COMM", Data(count: 17)) + chunk(name, tag)) }
            #expect(try readsTags(file(tag(40))), "\(kind)")
            #expect(try !readsTags(file(tag(2_000))), "\(kind)")
            #expect(try !readsTags(file(huge)), "\(kind)")
            // One that isn't a tag, or is an empty one, is passed over for the next.
            for first in [Data("not a tag".utf8), Data(), tag(0)] {
                #expect(try !readsTags(chunk(form, Data(kind.utf8) + chunk("ID3 ", first) + chunk(name, tag(2_000)))), "\(kind)")
            }
            // Behind more chunks than any real file has, it isn't looked for, and so not read.
            let many = (0..<1_100).reduce(into: Data()) { data, _ in data += chunk("JUNK", Data()) }
            #expect(try !readsTags(chunk(form, Data(kind.utf8) + many + chunk(name, tag(2_000)))), "\(kind)")
        }
    }

    @Test func untaggedAudioStillHasItsFormat() async throws {
        let metadata = try #require(await MediaMetadata.read(try fixture("untagged.mp3")))
        #expect(metadata.title == nil && metadata.artist == nil && metadata.artwork == nil)
        #expect(metadata.audio == "22.05 kHz mono")
        #expect(abs((metadata.duration ?? 0) - 1) < 0.2)
    }

    @Test func videosSayWhenAndWithWhatTheyWereRecorded() async throws {
        let metadata = try #require(await MediaMetadata.read(try fixture("clip.mov")))
        #expect(metadata.title == "Example Clip")
        #expect(metadata.recorded == Date(timeIntervalSince1970: 1_714_979_289))
        #expect(metadata.device == "ExampleCam Model 1")
        #expect(metadata.frameRate == 24)
        #expect(!metadata.isHDR)
        #expect(metadata.hasVideo && metadata.pixelSize == CGSize(width: 64, height: 36))
        #expect(metadata.audio == "48 kHz stereo")
    }

    @Test func filesThatArentMediaGiveNothing() async throws {
        let text = FileManager.default.temporaryDirectory.appending(path: "HoverEnhanceTests-\(UUID().uuidString).txt")
        try Data("not media".utf8).write(to: text)
        defer { try? FileManager.default.removeItem(at: text) }
        #expect(await MediaMetadata.read(text) == nil)
    }

    @Test func positionsAndGenres() {
        #expect(MediaMetadata.position("3/12") == "3 of 12")
        #expect(MediaMetadata.position("7") == "7")
        #expect(MediaMetadata.position("0/12") == nil)
        #expect(MediaMetadata.position(Data([0, 0, 0, 3, 0, 12, 0, 0])) == "3 of 12")
        #expect(MediaMetadata.position(Data([0, 0, 0, 5, 0, 0])) == "5")
        #expect(MediaMetadata.genre("(13)") == nil)
        #expect(MediaMetadata.genre("(13)Pop") == "Pop")
        #expect(MediaMetadata.genre("Jazz") == "Jazz")
        #expect(MediaMetadata.audioDescription(sampleRate: 44100, channels: 6) == "44.1 kHz, 6 channels")
        #expect(MediaMetadata.audioDescription(sampleRate: .infinity, channels: 2) == nil)
        #expect(MediaMetadata.audioDescription(sampleRate: 1e300, channels: 2) == nil)
        #expect(MediaMetadata.audioDescription(sampleRate: .nan, channels: 2) == nil)
    }
}

struct MediaDetailsRowsTests {
    private func fixture(_ name: String, _ ext: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures"))
    }

    private func details(_ url: URL, hiding hidden: Set<FileCardField> = []) async -> FileDetails {
        let options = FileCardOptions(hidden: hidden)
        var details = FileDetails.load(url, options: options)
        await details.addMedia(from: url, options: options)
        return details
    }

    private func values(_ details: FileDetails) -> [String: String] {
        Dictionary(details.rows(pathStyle: .full).compactMap { row in
            if case .text(let text) = row.value { (row.label, text) } else { nil }
        }, uniquingKeysWith: { first, _ in first })
    }

    @Test func songsShowTheirTags() async throws {
        let rows = values(await details(try fixture("tagged", "mp3")))
        #expect(rows["Title"] == "Example Song")
        #expect(rows["Artist"] == "Example Artist")
        #expect(rows["Album artist"] == "Example Album Artist")
        #expect(rows["Genre"] == "Ambient")
        #expect(rows["Track"] == "3 of 12")
        #expect(rows["Disc"] == "1 of 2")
        #expect(rows["Audio"] == "22.05 kHz mono")
        #expect(rows["Recorded"] == nil)
    }

    @Test func videosShowHowTheyWereRecorded() async throws {
        let rows = values(await details(try fixture("clip", "mov")))
        #expect(rows["Title"] == "Example Clip")
        #expect(rows["Recorded with"] == "ExampleCam Model 1")
        #expect(rows["Recorded"] != nil)
        #expect(rows["Frame rate"] == "24 fps")
        #expect(rows["Audio"] == "48 kHz stereo")
        #expect(rows["Dimensions"] == "64 × 36")
        #expect(rows["Album"] == nil)
    }

    @Test func detailsThatAreOffAreLeftOut() async throws {
        let song = values(await details(try fixture("tagged", "mp3"), hiding: [.music, .mediaFormat]))
        #expect(song["Title"] == nil && song["Artist"] == nil && song["Audio"] == nil)
        let clip = values(await details(try fixture("clip", "mov"), hiding: [.recording, .dimensions]))
        #expect(clip["Title"] == nil && clip["Recorded with"] == nil)
        #expect(clip["Dimensions"] == nil)
        #expect(clip["Frame rate"] == "24 fps")
    }
}

struct FileMediaKindTests {
    private func kind(_ url: URL) async -> FileMediaKind? {
        let options = FileCardOptions()
        var details = FileDetails.load(url, options: options)
        await details.addMedia(from: url, options: options, forPreview: true)
        return FileMediaKind(details: details)
    }

    private func fixture(_ name: String, _ ext: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures"))
    }

    @Test func audioAndVideoAreToldApartByTheirTracks() async throws {
        #expect(await kind(try fixture("tagged", "mp3")) == .audio)
        #expect(await kind(try fixture("tagged", "m4a")) == .audio)
        #expect(await kind(try fixture("clip", "mov")) == .video)
    }

    @Test func filesOnlyInTheCloudArentReadOrShownLarge() async throws {
        let url = try fixture("tagged", "mp3")
        #expect(!FileDetails.isOnlyInTheCloud(url))
        var details = FileDetails.load(url, options: FileCardOptions())
        details.isCloudOnly = true
        await details.addMedia(from: url, options: FileCardOptions(), forPreview: true)
        #expect(details.media == nil && FileMediaKind(details: details) == nil)

        FileDetails.neverDownloadOnRead()
        #expect(getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS) == IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
    }

    @Test func imagesAreImagesAndOtherFilesArentMedia() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "HoverEnhanceTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let image = folder.appending(path: "photo.png")
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 300, pixelsHigh: 200, bitsPerSample: 8,
                                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                   bytesPerRow: 0, bitsPerPixel: 0))
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: image)
        let text = folder.appending(path: "notes.txt")
        try Data("notes".utf8).write(to: text)

        #expect(await kind(image) == .image)
        #expect(await kind(text) == nil)
        #expect(LocalImage.pixelSize(of: image) == CGSize(width: 300, height: 200))
        let decoded = try #require(LocalImage.load(image, maxPixelSize: 150))
        #expect(decoded.size == CGSize(width: 150, height: 100))
    }
}

@MainActor
struct FinderMediaSettingsTests {
    @Test func largePreviewsAreOnAndAudioWaitsForItsButton() {
        let name = "HoverEnhanceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        #expect(settings.finderMediaPreviews)
        #expect(!settings.finderAutoplayAudio)
        settings.finderMediaPreviews = false
        settings.finderAutoplayAudio = true
        let reloaded = AppSettings(defaults: defaults)
        #expect(!reloaded.finderMediaPreviews && reloaded.finderAutoplayAudio)
        reloaded.restoreFinderDefaults()
        #expect(reloaded.finderMediaPreviews && !reloaded.finderAutoplayAudio)
    }
}
