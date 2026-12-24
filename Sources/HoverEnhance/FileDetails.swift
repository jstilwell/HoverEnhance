import CoreServices
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Facts about a file or folder for its card. What the file doesn't have, or the card doesn't show,
/// is nil.
struct FileDetails: Sendable, Equatable {
    /// A bundle whose program isn't a plain file, such as a named pipe. macOS waits on it forever when
    /// asked for the bundle's name or icon, so the card doesn't ask.
    var isUnreadableBundle = false

    struct Dimensions: Sendable, Equatable {
        let width: Int
        let height: Int
    }

    var kind: String?
    /// Bytes. Nil for folders and packages, whose size would take a walk through everything in them.
    var size: Int64?
    var created: Date?
    var modified: Date?
    /// When it was last opened, as Spotlight recorded it.
    var opened: Date?
    var dimensions: Dimensions?
    /// Seconds of audio or video.
    var duration: Double?
    var pages: Int?
    /// The page a download came from, or the download's own URL.
    var whereFrom: URL?
    var download: Download?
    var tags: [Tag] = []
    var cloud: CloudStatus?
    var linkTarget: LinkTarget?
    /// "Apple iPhone 15 Pro".
    var camera: String?
    var lens: String?
    var exposure: Exposure?
    /// "H.264", "AAC".
    var codecs: [String] = []
    /// Kilobits per second.
    var bitRate: Double?
    var artist: String?
    var album: String?
    var archive: ZipSummary?
    /// What an audio or video file's own tags and tracks say; see `addMedia(from:options:)`.
    var media: MediaMetadata?
    var contentType: UTType?
    var app: AppBundleInfo?
    var git: GitRepository?
    /// Its contents are only in the cloud, so none of it was read; see `isOnlyInTheCloud(_:)`.
    var isCloudOnly = false

    /// A detail looked up after the card appears.
    enum Lookup<Value: Sendable & Equatable>: Sendable, Equatable {
        case loading
        case found(Value)
        /// It couldn't be found out; the row is left out.
        case failed
    }

    struct Exposure: Sendable, Equatable {
        var fNumber: Double?
        var seconds: Double?
        var iso: Int?
        /// Millimeters.
        var focalLength: Double?

        var isEmpty: Bool { fNumber == nil && seconds == nil && iso == nil && focalLength == nil }
    }

    /// Reads what `options` asks for. This touches the disk and Spotlight, so call it off the main thread.
    ///
    /// Spotlight comes first because it already knows dimensions, lengths, and where downloads came from
    /// without opening the file, which in Desktop, Documents, and Downloads would need the user's
    /// permission. Files it hasn't indexed are read directly.
    static func load(_ url: URL, options: FileCardOptions) -> FileDetails {
        var details = FileDetails()
        let values = try? url.resourceValues(forKeys: [
            .localizedTypeDescriptionKey, .contentTypeKey, .isDirectoryKey, .isPackageKey, .fileSizeKey, .creationDateKey,
            .contentModificationDateKey,
        ])
        details.contentType = values?.contentType
        details.isCloudOnly = FileDetails.isOnlyInTheCloud(url)
        if options.shows(.kind) { details.kind = values?.localizedTypeDescription }
        if options.shows(.size), values?.isDirectory != true { details.size = values?.fileSize.map(Int64.init) }
        if options.shows(.created) { details.created = values?.creationDate }
        if options.shows(.modified) { details.modified = values?.contentModificationDate }
        if options.shows(.linkTarget) { details.linkTarget = linkTarget(of: url) }
        if options.shows(.downloadedBy) { details.download = download(of: url) }
        if options.shows(.tags) { details.tags = tags(of: url) ?? [] }
        if options.shows(.cloud) { details.cloud = cloudStatus(of: url) }

        if options.shows(.archive), !details.isCloudOnly, url.pathExtension.lowercased() == "zip" {
            details.archive = ZipSummary.read(url)
        }
        if values?.isPackage == true, !details.isCloudOnly, !hasReadableProgram(url) { details.isUnreadableBundle = true }
        if values?.isPackage == true, !details.isCloudOnly, !details.isUnreadableBundle, [.appVersion, .bundleID, .architectures, .minimumSystem, .signature].contains(where: options.shows),
           var app = AppBundleInfo.read(url) {
            if !options.shows(.appVersion) { app.version = nil }
            if !options.shows(.bundleID) { app.bundleID = nil }
            if !options.shows(.architectures) { app.architectures = [] }
            if !options.shows(.minimumSystem) { app.minimumSystem = nil }
            details.app = app
        }
        if values?.isDirectory == true, values?.isPackage != true, !details.isCloudOnly, options.shows(.gitBranch) {
            details.git = GitRepository.read(url)
        }

        let spotlightFields: [FileCardField] = [.opened, .dimensions, .duration, .pages, .whereFrom, .camera, .exposure, .codecs, .music]
        guard spotlightFields.contains(where: options.shows) else { return details }
        let spotlight = MDItemCreateWithURL(nil, url as CFURL)
        func attribute<Value>(_ name: CFString) -> Value? {
            spotlight.flatMap { MDItemCopyAttribute($0, name) as? Value }
        }
        if options.shows(.opened), let opened: Date = attribute(kMDItemLastUsedDate) {
            // Spotlight counts making a file as opening it; only a later open says something new.
            let latest = [values?.creationDate, values?.contentModificationDate].compactMap { $0 }.max() ?? .distantPast
            if opened.timeIntervalSince(latest) > 60 { details.opened = opened }
        }
        var indexedDimensions: Dimensions?
        if let width: Int = attribute(kMDItemPixelWidth), let height: Int = attribute(kMDItemPixelHeight), width > 0, height > 0 {
            indexedDimensions = Dimensions(width: width, height: height)
        }
        if options.shows(.dimensions) { details.dimensions = indexedDimensions }
        if options.shows(.camera) {
            details.camera = cameraName(make: attribute(kMDItemAcquisitionMake), model: attribute(kMDItemAcquisitionModel))
            details.lens = attribute("kMDItemLensModel" as CFString)
        }
        if options.shows(.exposure) {
            let exposure = Exposure(fNumber: attribute(kMDItemFNumber), seconds: attribute(kMDItemExposureTimeSeconds),
                                    iso: attribute(kMDItemISOSpeed), focalLength: attribute(kMDItemFocalLength))
            details.exposure = exposure.isEmpty ? nil : exposure
        }
        // An image Spotlight hasn't indexed: read its header once for all three. Indexed images always
        // have dimensions, so screenshots, which have no camera, aren't opened for nothing.
        if indexedDimensions == nil, values?.contentType?.conforms(to: .image) == true,
           [.dimensions, .camera, .exposure].contains(where: options.shows), isRegularFile(url) {
            details.fillIn(fromImageAt: url, options: options)
        }
        if options.shows(.codecs) {
            details.codecs = attribute(kMDItemCodecs) ?? []
            let total: Double? = attribute(kMDItemTotalBitRate)
            let parts = [attribute(kMDItemVideoBitRate), attribute(kMDItemAudioBitRate)].compactMap { $0 as Double? }
            details.bitRate = bitRate(indexed: total ?? parts.reduce(0, +), isAudio: values?.contentType?.conforms(to: .audio) == true)
        }
        if options.shows(.music), values?.contentType?.conforms(to: .audio) == true {
            details.artist = (attribute(kMDItemAuthors) as [String]?).map { $0.joined(separator: ", ") }
            details.album = attribute(kMDItemAlbum)
        }
        if options.shows(.duration) {
            details.duration = attribute(kMDItemDurationSeconds).flatMap { (seconds: Double) in seconds > 0 && seconds < 1e9 ? seconds : nil }
        }
        if options.shows(.pages) { details.pages = attribute(kMDItemNumberOfPages) }
        if options.shows(.whereFrom) {
            details.whereFrom = source(fromWhereFroms: attribute(kMDItemWhereFroms) ?? whereFroms(attributeOf: url) ?? [])
        }
        return details
    }

    /// Adds what an audio or video file's own tags and tracks say, for the details that are on. Reads
    /// the file, so call it after `load`, off the main thread.
    /// `forPreview` reads it even with those details off, since a large preview needs the tracks and artwork.
    mutating func addMedia(from url: URL, options: FileCardOptions, forPreview: Bool = false) async {
        let fields: [FileCardField] = [.music, .recording, .mediaFormat, .dimensions, .duration, .thumbnail]
        guard !isCloudOnly, contentType?.conforms(to: .audiovisualContent) == true, forPreview || fields.contains(where: options.shows),
              Self.isRegularFile(url), var media = await MediaMetadata.read(url) else { return }
        if !options.shows(.music) {
            if !media.hasVideo { media.title = nil }
            (media.artist, media.album, media.albumArtist, media.composer, media.genre, media.year, media.track, media.disc) =
                (nil, nil, nil, nil, nil, nil, nil, nil)
        }
        if !options.shows(.recording) {
            if media.hasVideo { media.title = nil }
            (media.recorded, media.device) = (nil, nil)
        }
        if !options.shows(.mediaFormat) { (media.frameRate, media.isHDR, media.audio) = (nil, false, nil) }
        if !options.shows(.thumbnail), !forPreview { media.artwork = nil }
        if !options.shows(.dimensions) { media.pixelSize = nil }
        if !options.shows(.duration) { media.duration = nil }
        self.media = media
    }

    /// The card's lines for these details, in the order of `FileCardField`. Kind, size, and path are
    /// shown elsewhere on the card; `signature` is looked up after it appears.
    func rows(pathStyle: PathStyle, signature: Lookup<String>? = nil) -> [DetailRow] {
        var rows: [DetailRow] = []
        func add(_ field: FileCardField, _ label: String, _ text: String?, copy: String? = nil) {
            guard let text, !text.isEmpty else { return }
            rows.append(DetailRow(field: field, label: label, value: .text(text), copyText: copy ?? text))
        }
        add(.created, "Created", created.map(Self.formatDate), copy: created.map(Self.formatFullDate))
        add(.modified, "Modified", modified.map(Self.formatDate), copy: modified.map(Self.formatFullDate))
        add(.opened, "Opened", opened.map(Self.formatDate), copy: opened.map(Self.formatFullDate))
        if let whereFrom {
            rows.append(DetailRow(field: .whereFrom, label: "From", value: .link(Self.formatSource(whereFrom), whereFrom),
                                  copyText: whereFrom.absoluteString))
        }
        if let download {
            add(.downloadedBy, "Downloaded", [download.agent, download.date.map(Self.formatDate)].compactMap { $0 }.joined(separator: " · "),
                copy: [download.agent, download.date.map(Self.formatFullDate)].compactMap { $0 }.joined(separator: ", "))
        }
        if !tags.isEmpty {
            rows.append(DetailRow(field: .tags, label: "Tags", value: .tags(tags), copyText: tags.map(\.name).joined(separator: ", ")))
        }
        add(.cloud, "iCloud", cloud?.label)
        let isVideo = media?.hasVideo == true
        // What a song or video is comes first: the file's own tags, then Spotlight's artist and album.
        add(.music, "Title", isVideo ? nil : media?.title)
        add(.music, "Artist", media?.artist ?? artist)
        add(.music, "Album", media?.album ?? album)
        add(.music, "Album artist", media?.albumArtist)
        add(.music, "Composer", media?.composer)
        add(.music, "Genre", media?.genre)
        add(.music, "Year", media?.year)
        add(.music, "Track", media?.track)
        add(.music, "Disc", media?.disc)
        add(.recording, "Title", isVideo ? media?.title : nil)
        add(.recording, "Recorded", media?.recorded.map(Self.formatDate), copy: media?.recorded.map(Self.formatFullDate))
        add(.recording, "Recorded with", media?.device)
        // Spotlight's dimensions and length when it has them, the file's own otherwise.
        let size = dimensions ?? media?.pixelSize.map { Dimensions(width: Int($0.width), height: Int($0.height)) }
        add(.dimensions, "Dimensions", size.map { "\($0.width) × \($0.height)" })
        add(.duration, "Length", (duration ?? media?.duration).map(Self.formatDuration))
        add(.pages, "Pages", pages.map(String.init))
        add(.camera, "Camera", camera)
        add(.camera, "Lens", lens)
        add(.exposure, "Exposure", exposure.map(Self.formatExposure))
        let encoding = [codecs.isEmpty ? nil : codecs.joined(separator: ", "), bitRate.map(Self.formatBitRate)].compactMap { $0 }
        add(.codecs, "Codecs", encoding.isEmpty ? nil : encoding.joined(separator: " · "))
        let frameRate = media?.frameRate.map { Self.formatFrameRate($0) + (media?.isHDR == true ? " · HDR" : "") }
        add(.mediaFormat, "Frame rate", frameRate)
        add(.mediaFormat, "Audio", media?.audio)
        add(.archive, "Contents", archive?.label)
        func addLookup<Value>(_ field: FileCardField, _ label: String, _ lookup: Lookup<Value>?, _ text: (Value) -> String) {
            switch lookup {
            case .loading?: rows.append(DetailRow(field: field, label: label, value: .loading, copyText: nil))
            case .found(let value)?: add(field, label, text(value))
            case .failed?, nil: break
            }
        }
        if let app {
            add(.appVersion, "Version", app.version)
            add(.bundleID, "Bundle ID", app.bundleID)
            add(.architectures, "Built for", app.architectures.isEmpty ? nil : app.architectures.joined(separator: " and "))
            add(.minimumSystem, "Requires", app.minimumSystem)
        }
        addLookup(.signature, "Signed by", signature) { $0 }
        if let git {
            switch git.head {
            case .branch(let name)?: add(.gitBranch, "Branch", name)
            case .detached(let commit)?: add(.gitBranch, "Branch", "Detached at \(commit)", copy: commit)
            case nil: break
            }
            if let remote = git.remote {
                let shown = GitRepository.displayRemote(remote)
                let value: DetailRow.Value = GitRepository.webPage(of: remote).map { .link(shown, $0) } ?? .text(shown)
                rows.append(DetailRow(field: .gitBranch, label: "Remote", value: value, copyText: remote))
            }
        }
        return rows
    }

    /// Browsers record a download's own URL, then the page it was downloaded from; the page says more.
    /// Mail and Messages record addresses and subjects, which aren't web pages and are skipped.
    static func source(fromWhereFroms whereFroms: [String]) -> URL? {
        whereFroms.compactMap(URL.init(string:)).last { ["http", "https"].contains($0.scheme?.lowercased()) }
    }

    /// The list browsers write to a download, read from the file itself for when Spotlight hasn't indexed it.
    static func whereFroms(attributeOf url: URL) -> [String]? {
        attribute("com.apple.metadata:kMDItemWhereFroms", of: url)
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String] }
    }

    /// Whether reading `url` gives its contents and ends: a file, or a link to one. Opening a named pipe
    /// waits for something to write to it, forever if nothing does, and a device may never end. Anyone can
    /// name one "x.zip" or "x.png", or put one in an archive as a folder's `.git/HEAD`.
    static func isRegularFile(_ url: URL) -> Bool {
        var info = stat()
        return stat(url.path(percentEncoded: false), &info) == 0 && info.st_mode & S_IFMT == S_IFREG
    }

    /// Whether what something in `folder` names or links to may be read. A downloaded folder can lead
    /// anywhere, so one on this Mac can't send HoverEnhance to a server: a network volume, or a folder that
    /// mounts one when it's opened. Links are followed here a step at a time, since asking macOS about what's
    /// behind one already goes there.
    static func mayFollow(_ url: URL, from folder: URL) -> Bool {
        isOnThisMac(url) || !isOnThisMac(folder)
    }

    private static func isOnThisMac(_ url: URL) -> Bool {
        var path = ""
        var steps = Array(url.absoluteURL.path(percentEncoded: false).split(separator: "/").reversed())
        var links = 0
        while let step = steps.popLast() {
            if step == "." { continue }
            if step == ".." {
                path = String(path[..<(path.lastIndex(of: "/") ?? path.startIndex)])
                continue
            }
            let next = "\(path)/\(step)"
            guard isNamedOnThisMac(next) else { return false }
            var info = stat()
            // Nothing there, or nothing this app may see: there's nothing to read either. Any other failure,
            // such as a path too long to ask about, may still be one macOS can follow.
            guard lstat(next, &info) == 0 else { return [ENOENT, ENOTDIR, EACCES, EPERM].contains(errno) }
            if info.st_mode & S_IFMT == S_IFLNK {
                links += 1
                guard links <= 32, let target = try? FileManager.default.destinationOfSymbolicLink(atPath: next) else { return false }
                if target.hasPrefix("/") { path = "" }
                steps += target.split(separator: "/").reversed()
            } else {
                path = next
            }
        }
        return (try? URL(filePath: path.isEmpty ? "/" : path).resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal ?? false
    }

    /// Told by name alone: even asking about something in these can mount the server it names. macOS also
    /// takes a prefix like "/.nofollow" off a path, whatever comes after it.
    private static func isNamedOnThisMac(_ path: String) -> Bool {
        // Uppercase first, which also turns letters such as "ſ" into the ones the disk takes them for.
        var parts = path.uppercased().lowercased().split(separator: "/")
        if parts.starts(with: ["system", "volumes", "data"]) { parts.removeFirst(3) }
        guard let first = parts.first else { return true }
        return !["net", "home", "network"].contains(first) && !first.hasPrefix(".")
    }

    /// Whether everything macOS may read to describe a bundle is a plain file on this Mac: its Info.plist,
    /// program, and signature, in each folder it looks for them in.
    static func hasReadableProgram(_ bundle: URL, isWrapped: Bool = false) -> Bool {
        let manager = FileManager.default
        let homes = [".", "Contents", "Versions/Current", "Versions/Current/Resources"]
        for place in homes + homes.map({ $0 + "/_CodeSignature" }) + ["Contents/MacOS", "Resources", "Support Files"] {
            let folder = bundle.appending(path: place)
            guard mayFollow(folder, from: bundle) else { return false }
            guard manager.fileExists(atPath: folder.path(percentEncoded: false)) else { continue }
            let items: [URL]
            do {
                items = try manager.contentsOfDirectory(at: folder.resolvingSymlinksInPath(), includingPropertiesForKeys: [.fileResourceTypeKey])
            } catch {
                // macOS keeping a folder such as Downloads from this app keeps everything in it too. One whose
                // own permissions hide its list may still have files that open.
                guard ((error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError)?.code == Int(EPERM) else { return false }
                continue
            }
            for item in items {
                switch (try? item.resourceValues(forKeys: [.fileResourceTypeKey]))?.fileResourceType {
                case .regular, .directory: continue
                case .symbolicLink:
                    guard mayFollow(item, from: bundle) else { return false }
                    var isFolder: ObjCBool = false
                    let leadsSomewhere = manager.fileExists(atPath: item.path(percentEncoded: false), isDirectory: &isFolder)
                    guard !leadsSomewhere || isFolder.boolValue || isRegularFile(item) else { return false }
                default: return false
                }
            }
        }
        // An iPhone app on a Mac is a link to the real one, which is read in its place.
        let wrapped = bundle.appending(path: "WrappedBundle")
        if manager.fileExists(atPath: wrapped.path(percentEncoded: false)) {
            guard !isWrapped, hasReadableProgram(wrapped.resolvingSymlinksInPath(), isWrapped: true) else { return false }
        }
        // A program is named, not placed, or it could be anywhere. macOS falls back to an older key for it.
        let info = CFBundleCopyInfoDictionaryInDirectory(bundle as CFURL) as? [String: Any] ?? [:]
        return [kCFBundleExecutableKey as String, "NSExecutable"].allSatisfy { !(info[$0] as? String ?? "").contains("/") }
    }

    /// Dimensions, camera, and exposure from the image's header, for what Spotlight didn't have.
    mutating func fillIn(fromImageAt url: URL, options: FileCardOptions) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return }
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        if options.shows(.dimensions), dimensions == nil,
           let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int {
            dimensions = Dimensions(width: width, height: height)
        }
        if options.shows(.camera) {
            camera = camera ?? Self.cameraName(make: tiff[kCGImagePropertyTIFFMake] as? String, model: tiff[kCGImagePropertyTIFFModel] as? String)
            lens = lens ?? exif[kCGImagePropertyExifLensModel] as? String
        }
        if options.shows(.exposure), exposure == nil {
            let read = Exposure(fNumber: exif[kCGImagePropertyExifFNumber] as? Double, seconds: exif[kCGImagePropertyExifExposureTime] as? Double,
                                iso: (exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first,
                                focalLength: exif[kCGImagePropertyExifFocalLength] as? Double)
            exposure = read.isEmpty ? nil : read
        }
    }

    /// Cameras often repeat their maker in the model ("Canon" and "Canon EOS R5"); say it once.
    static func cameraName(make: String?, model: String?) -> String? {
        let make = make?.trimmingCharacters(in: .whitespaces), model = model?.trimmingCharacters(in: .whitespaces)
        guard let model, !model.isEmpty else { return make?.isEmpty == false ? make : nil }
        guard let make, !make.isEmpty,
              let brand = make.split(separator: " ").first, !model.lowercased().hasPrefix(brand.lowercased()) else { return model }
        return make + " " + model
    }

    // MARK: - Formatting

    /// "Today at 5:05 PM", "Oct 8, 2026 at 1:54 PM".
    static func formatDate(_ date: Date) -> String { relativeDateFormatter.string(from: date) }

    /// What a copied date says: the day in full, to the second, with no "Today".
    static func formatFullDate(_ date: Date) -> String {
        date.formatted(date: .long, time: .standard)
    }

    private static let relativeDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    /// "0:42", "2:31", "1:02:03".
    static func formatDuration(_ seconds: Double) -> String {
        let whole = Int(seconds.rounded())
        let (hours, minutes, rest) = (whole / 3600, whole / 60 % 60, whole % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
    }

    /// "ƒ/1.8 · 1/120 s · ISO 50 · 26 mm", as photographers write it.
    static func formatExposure(_ exposure: Exposure) -> String {
        func number(_ value: Double) -> String {
            value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
        }
        // Files can hold anything: zero, infinity, and numbers too big for Int would crash the rounding below.
        func real(_ value: Double?) -> Double? { value.flatMap { $0 > 1e-6 && $0 < 1e6 ? $0 : nil } }
        let shutter = real(exposure.seconds).map { $0 < 1 ? "1/\(Int((1 / $0).rounded())) s" : "\(number($0)) s" }
        return [real(exposure.fNumber).map { "ƒ/" + number($0) }, shutter, exposure.iso.map { "ISO \($0)" },
                real(exposure.focalLength).map { "\(Int($0.rounded())) mm" }].compactMap { $0 }.joined(separator: " · ")
    }

    /// "24 fps", "29.97 fps".
    static func formatFrameRate(_ rate: Double) -> String {
        (rate.rounded() == rate ? String(Int(rate)) : String(format: "%.2f", rate)) + " fps"
    }

    /// Kilobits per second from what Spotlight has: its audio importer records bits, and its video importer
    /// kilobits. Nil for none, and for what no media has: any file can carry a value of its own.
    static func bitRate(indexed value: Double, isAudio: Bool) -> Double? {
        let kilobits = isAudio ? value / 1000 : value
        return kilobits > 0 && kilobits < 1e9 ? kilobits : nil
    }

    /// "658 kbps", "4.2 Mbps".
    static func formatBitRate(_ kilobits: Double) -> String {
        kilobits < 1000 ? "\(Int(kilobits.rounded())) kbps" : String(format: "%.1f Mbps", kilobits / 1000)
    }

    /// "example.com/reports/2025", without the scheme or a leading "www.".
    static func formatSource(_ url: URL) -> String {
        var host = url.host() ?? url.absoluteString
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let path = url.path(percentEncoded: false)
        return path.isEmpty || path == "/" ? host : host + path
    }
}

/// One line of a file card's details.
struct DetailRow: Sendable, Equatable, Identifiable {
    enum Value: Sendable, Equatable {
        case text(String)
        /// Text with an arrow that opens the URL.
        case link(String, URL)
        case tags([FileDetails.Tag])
        /// Still being looked up.
        case loading
    }

    let field: FileCardField
    let label: String
    let value: Value
    /// What clicking the row copies.
    let copyText: String?

    var id: String { label }
}
