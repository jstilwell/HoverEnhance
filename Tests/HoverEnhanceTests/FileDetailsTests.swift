import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import HoverEnhance

struct FileDetailsTests {
    /// A fresh folder for one test; it's removed when the test ends.
    private final class Scratch {
        let folder = FileManager.default.temporaryDirectory.appending(path: "HoverEnhanceTests-\(UUID().uuidString)", directoryHint: .isDirectory)

        init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        deinit { try? FileManager.default.removeItem(at: folder) }

        func file(_ name: String, contents: String = "hello") throws -> URL {
            let url = folder.appending(path: name)
            try Data(contents.utf8).write(to: url)
            return url
        }
    }

    /// Runs `body` with a named pipe at `name` in `folder`, then opens and closes the pipe for writing, so
    /// a read `body` started anyway ends rather than holding up the tests.
    private func withNamedPipe(_ name: String, in folder: URL, _ body: @escaping @Sendable (URL) -> Void) throws {
        let pipe = folder.appending(path: name)
        #expect(mkfifo(pipe.path(percentEncoded: false), 0o600) == 0)
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async { body(pipe); done.signal() }
        // A read that waits does so for good; a busy machine only takes a while.
        let finished = done.wait(timeout: .now() + 30) == .success
        let writer = open(pipe.path(percentEncoded: false), O_WRONLY | O_NONBLOCK)
        if writer >= 0 { close(writer) }
        #expect(finished, "reading \(name) waited for a writer")
        if !finished { done.wait() }
    }

    @Test func namedPipesArentRead() throws {
        let scratch = try Scratch()
        try withNamedPipe("trap.zip", in: scratch.folder) { pipe in
            #expect(!FileDetails.isRegularFile(pipe))
            #expect(ZipSummary.read(pipe) == nil)
            _ = FileDetails.load(pipe, options: FileCardOptions())
        }
        try withNamedPipe("trap.png", in: scratch.folder) { pipe in
            #expect(LocalImage.load(pipe, maxPixelSize: 100) == nil && LocalImage.pixelSize(of: pipe) == nil)
        }
        let git = scratch.folder.appending(path: "repo/.git", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: git, withIntermediateDirectories: true)
        try withNamedPipe("HEAD", in: git) { _ in
            #expect(GitRepository.read(git.deletingLastPathComponent()) == GitRepository(head: nil, remote: nil))
        }
        // A bundle whose program is a pipe. Not named .app, so nothing on this Mac registers it.
        let bundle = scratch.folder.appending(path: "Bad", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: bundle.appending(path: "Contents/MacOS"), withIntermediateDirectories: true)
        try Data(#"<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>a.b</string><key>CFBundleExecutable</key><string>Bad</string></dict></plist>"#.utf8)
            .write(to: bundle.appending(path: "Contents/Info.plist"))
        #expect(FileDetails.hasReadableProgram(bundle))
        try withNamedPipe("Bad", in: bundle.appending(path: "Contents/MacOS")) { _ in
            #expect(!FileDetails.hasReadableProgram(bundle))
        }
        // macOS falls back to an older key, and to the bundle's own name, in these places.
        func info(_ keys: String) throws {
            try Data(#"<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>a.b</string>\#(keys)</dict></plist>"#.utf8)
                .write(to: bundle.appending(path: "Contents/Info.plist"))
        }
        try FileManager.default.removeItem(at: bundle.appending(path: "Contents/MacOS/Bad"))
        try info("")
        #expect(FileDetails.hasReadableProgram(bundle))
        try FileManager.default.createDirectory(at: bundle.appending(path: "Versions/Current"), withIntermediateDirectories: true)
        for place in ["Contents/MacOS", "Versions/Current", ""] {
            try withNamedPipe("Bad", in: bundle.appending(path: place)) { _ in
                #expect(!FileDetails.hasReadableProgram(bundle), "\(place)")
            }
            try FileManager.default.removeItem(at: bundle.appending(path: place).appending(path: "Bad"))
        }
        try info("<key>NSExecutable</key><string>Old</string>")
        try withNamedPipe("Old", in: bundle.appending(path: "Contents/MacOS")) { _ in
            #expect(!FileDetails.hasReadableProgram(bundle))
        }
        try FileManager.default.removeItem(at: bundle.appending(path: "Contents/MacOS/Old"))
        #expect(FileDetails.hasReadableProgram(bundle))
        // A program named outside the bundle, or linked to a server.
        try info("<key>CFBundleExecutable</key><string>../../../net/server/program</string>")
        #expect(!FileDetails.hasReadableProgram(bundle))
        try info("<key>CFBundleExecutable</key><string>Linked</string>")
        try FileManager.default.createSymbolicLink(atPath: bundle.appending(path: "Contents/MacOS/Linked").path(percentEncoded: false), withDestinationPath: "/net/server/program")
        #expect(!FileDetails.hasReadableProgram(bundle))
        try FileManager.default.removeItem(at: bundle.appending(path: "Contents/MacOS/Linked"))
        #expect(FileDetails.hasReadableProgram(bundle))
        // Nor is what names it, wherever macOS looks for that.
        let plist = bundle.appending(path: "Contents/Info.plist")
        try FileManager.default.removeItem(at: plist)
        try FileManager.default.createSymbolicLink(atPath: plist.path(percentEncoded: false), withDestinationPath: "/net/server/Info.plist")
        #expect(!FileDetails.hasReadableProgram(bundle))
        try FileManager.default.removeItem(at: plist)
        try FileManager.default.createDirectory(at: bundle.appending(path: "Resources"), withIntermediateDirectories: true)
        for place in ["Contents", "Resources", ""] {
            try withNamedPipe("Info.plist", in: bundle.appending(path: place)) { _ in
                #expect(!FileDetails.hasReadableProgram(bundle), "\(place)")
            }
            try FileManager.default.removeItem(at: bundle.appending(path: place).appending(path: "Info.plist"))
        }
        #expect(FileDetails.hasReadableProgram(bundle))
        // Nor are the files of a signature, or anything in a folder that can't be looked through.
        for place in ["Contents/_CodeSignature", "_CodeSignature", "Versions/Current/_CodeSignature"] {
            let folder = bundle.appending(path: place)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try withNamedPipe("CodeSignature", in: folder) { _ in
                #expect(!FileDetails.hasReadableProgram(bundle), "\(place)")
            }
            try FileManager.default.removeItem(at: folder)
        }
        #expect(FileDetails.hasReadableProgram(bundle))
        let programs = bundle.appending(path: "Contents/MacOS").path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o300], ofItemAtPath: programs)
        #expect(!FileDetails.hasReadableProgram(bundle))
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: programs)
        // An iPhone app on a Mac is a link to the real one, which is what's read.
        let phone = scratch.folder.appending(path: "Phone", directoryHint: .isDirectory)
        let inner = phone.appending(path: "Wrapper/Inner")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: phone.appending(path: "WrappedBundle").path(percentEncoded: false), withDestinationPath: "Wrapper/Inner")
        #expect(FileDetails.hasReadableProgram(phone))
        try withNamedPipe("Inner", in: inner) { _ in
            #expect(!FileDetails.hasReadableProgram(phone))
        }
        // A link to a file is read as the file.
        let file = try scratch.file("real.txt")
        let link = scratch.folder.appending(path: "link.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(FileDetails.isRegularFile(file) && FileDetails.isRegularFile(link) && !FileDetails.isRegularFile(scratch.folder))
    }

    @Test func linksCantLeadToAServer() throws {
        let scratch = try Scratch()
        let folder = scratch.folder
        func link(_ name: String, to path: String) throws -> URL {
            let link = folder.appending(path: name)
            try FileManager.default.createSymbolicLink(atPath: link.path(percentEncoded: false), withDestinationPath: path)
            return link
        }
        #expect(!FileDetails.mayFollow(URL(filePath: "/net/server/share/.git"), from: folder))
        #expect(!FileDetails.mayFollow(URL(filePath: "/System/Volumes/Data/home/someone/.git"), from: folder))
        // Letters the disk takes for the same ones.
        #expect(!FileDetails.mayFollow(URL(filePath: "/\u{17F}ystem/Volumes/Data/home/someone/.git"), from: folder))
        // Prefixes macOS takes off a path before following it.
        #expect(!FileDetails.mayFollow(URL(filePath: "/.nofollow/net/server/share"), from: folder))
        #expect(!FileDetails.mayFollow(URL(filePath: "/.resolve/1/net/server/share"), from: folder))
        #expect(FileDetails.mayFollow(folder.appending(path: "elsewhere"), from: folder))
        // Through links, one leading to another, or to a folder above.
        let outside = try link("outside", to: "/net/server")
        #expect(!FileDetails.mayFollow(outside, from: folder))
        #expect(!FileDetails.mayFollow(outside.appending(path: "share/HEAD"), from: folder))
        #expect(!FileDetails.mayFollow(try link("twice", to: "outside"), from: folder))
        #expect(!FileDetails.mayFollow(try link("up", to: String(repeating: "../", count: 20) + "net/server"), from: folder))
        #expect(FileDetails.mayFollow(try link("inside", to: "elsewhere"), from: folder))
        let loop = try link("loop", to: "loop")
        #expect(!FileDetails.mayFollow(loop, from: folder))
    }

    @Test func bitRatesAreInKilobits() {
        // Spotlight's audio importer records bits per second, and its video importer kilobits.
        #expect(FileDetails.bitRate(indexed: 192_000, isAudio: true) == 192)
        #expect(FileDetails.bitRate(indexed: 1_365, isAudio: false) == 1_365)
        // Any file can carry a value of its own, and one like these would crash the app when it's shown.
        for value in [Double.infinity, -.infinity, .nan, -1e300, 1e300, 0] {
            #expect(FileDetails.bitRate(indexed: value, isAudio: false) == nil, "\(value)")
        }
    }

    @Test func filesHaveKindSizeAndDates() throws {
        let scratch = try Scratch()
        let url = try scratch.file("notes.txt", contents: "twelve bytes")
        let details = FileDetails.load(url, options: FileCardOptions())
        #expect(details.kind != nil)
        #expect(details.size == 12)
        #expect(details.created != nil)
        #expect(details.modified != nil)
        // Spotlight calls a new file opened when it was made, which isn't worth a line.
        #expect(details.opened == nil)
        #expect(details.dimensions == nil && details.duration == nil && details.whereFrom == nil)
    }

    @Test func foldersHaveNoSize() throws {
        let scratch = try Scratch()
        let details = FileDetails.load(scratch.folder, options: FileCardOptions())
        #expect(details.kind != nil)
        #expect(details.size == nil)
    }

    @Test func imagesHaveDimensions() throws {
        let scratch = try Scratch()
        let url = scratch.folder.appending(path: "dot.png")
        let context = try #require(CGContext(data: nil, width: 37, height: 21, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))

        #expect(FileDetails.load(url, options: FileCardOptions()).dimensions == FileDetails.Dimensions(width: 37, height: 21))
    }

    @Test func downloadsKnowWhereTheyCameFrom() throws {
        let scratch = try Scratch()
        let url = try scratch.file("report.zip")
        let list = try PropertyListSerialization.data(fromPropertyList: ["https://cdn.example.com/f/report.zip", "https://www.example.com/reports"],
                                                      format: .binary, options: 0)
        let written = list.withUnsafeBytes { setxattr(url.path(percentEncoded: false), "com.apple.metadata:kMDItemWhereFroms", $0.baseAddress, list.count, 0, 0) }
        #expect(written == 0)

        let details = FileDetails.load(url, options: FileCardOptions())
        #expect(details.whereFrom == URL(string: "https://www.example.com/reports"))
        #expect(FileDetails.load(url, options: FileCardOptions(hidden: [.whereFrom])).whereFrom == nil)
        #expect(details.rows(pathStyle: .full).last == DetailRow(
            field: .whereFrom, label: "From", value: .link("example.com/reports", URL(string: "https://www.example.com/reports")!),
            copyText: "https://www.example.com/reports"))
    }

    @Test func turnedOffDetailsAreLeftOut() throws {
        let scratch = try Scratch()
        let url = try scratch.file("notes.txt")
        let details = FileDetails.load(url, options: FileCardOptions(hidden: Set(FileCardField.allCases)))
        // Only the file's type is read regardless, since it decides how the file is previewed.
        var expected = FileDetails()
        expected.contentType = details.contentType
        #expect(details == expected)
        #expect(details.rows(pathStyle: .full).isEmpty)

        let datesOnly = FileDetails.load(url, options: FileCardOptions(hidden: [.kind, .size]))
        #expect(datesOnly.kind == nil && datesOnly.size == nil && datesOnly.created != nil)
    }

    @Test func sourcesPreferThePageAndSkipMail() {
        #expect(FileDetails.source(fromWhereFroms: ["https://cdn.example.com/a.zip", "https://example.com/page"]) == URL(string: "https://example.com/page"))
        #expect(FileDetails.source(fromWhereFroms: ["https://example.com/a.zip"]) == URL(string: "https://example.com/a.zip"))
        #expect(FileDetails.source(fromWhereFroms: ["Jane <jane@example.com>", "Re: lunch", "message:%3C123@example.com%3E"]) == nil)
        #expect(FileDetails.source(fromWhereFroms: []) == nil)
    }

    @Test func rowsFollowTheFieldOrderAndCopyDatesInFull() {
        let created = Date(timeIntervalSince1970: 1_760_000_000)
        let details = FileDetails(created: created, dimensions: .init(width: 1920, height: 1080), pages: 12)
        let rows = details.rows(pathStyle: .full)
        #expect(rows.map(\.label) == ["Created", "Dimensions", "Pages"])
        #expect(rows[0].copyText == FileDetails.formatFullDate(created))
        // The row shows a short date; copying gives it in full, with seconds.
        #expect(rows[0].value == .text(FileDetails.formatDate(created)))
        #expect(rows[0].value != .text(FileDetails.formatFullDate(created)))
        #expect(rows[1].value == .text("1920 × 1080"))
    }

    @Test func formatting() {
        #expect(FileDetails.formatDuration(42) == "0:42")
        #expect(FileDetails.formatDuration(151.4) == "2:31")
        #expect(FileDetails.formatDuration(59.6) == "1:00")
        #expect(FileDetails.formatDuration(3723) == "1:02:03")
        #expect(FileDetails.formatSource(URL(string: "https://www.example.com/reports/2025")!) == "example.com/reports/2025")
        #expect(FileDetails.formatSource(URL(string: "https://example.com/")!) == "example.com")
    }
}
