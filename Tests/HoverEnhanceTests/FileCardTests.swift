import Foundation
import Testing
@testable import HoverEnhance

struct PathStyleTests {
    private let home = "/Users/me"

    @Test func fullPathsStayAsTheyAre() {
        #expect(PathStyle.full.format("/Users/me/Downloads/a b.png", home: home) == "/Users/me/Downloads/a b.png")
    }

    @Test func tildeReplacesOnlyTheHomeFolder() {
        #expect(PathStyle.tilde.format("/Users/me/Downloads/a.png", home: home) == "~/Downloads/a.png")
        #expect(PathStyle.tilde.format("/Users/me", home: home) == "~")
        #expect(PathStyle.tilde.format("/Users/me2/a.png", home: home) == "/Users/me2/a.png")
        #expect(PathStyle.tilde.format("/Applications/Safari.app", home: home) == "/Applications/Safari.app")
    }

    @Test func quotingOnlyWhenTheShellNeedsIt() {
        #expect(PathStyle.quoted.format("/usr/local/bin/swift-format", home: home) == "/usr/local/bin/swift-format")
        #expect(PathStyle.quoted.format("/Users/me/My Files/a.txt", home: home) == "'/Users/me/My Files/a.txt'")
        #expect(PathStyle.quoted.format("/tmp/it's here", home: home) == #"'/tmp/it'\''s here'"#)
        #expect(PathStyle.quoted.format("/tmp/$HOME*", home: home) == "'/tmp/$HOME*'")
    }

    @Test func foldersLoseTheirTrailingSlash() {
        #expect(FileCard.path(of: URL(filePath: "/Users/me/Downloads/", directoryHint: .isDirectory)) == "/Users/me/Downloads")
        #expect(FileCard.path(of: URL(filePath: "/", directoryHint: .isDirectory)) == "/")
        #expect(FileCard.path(of: URL(filePath: "/tmp/é ñ.txt")) == "/tmp/é ñ.txt")
    }
}

struct FileSourceTests {
    @Test func finderItemsGetFileCards() {
        var info = HoverInfo(pid: 1, appName: "Finder", bundleID: FinderItem.bundleID)
        info.fileURL = URL(filePath: "/Applications/Safari.app")
        #expect(MediaResolver.source(for: info) == .file(URL(filePath: "/Applications/Safari.app"), onDesktop: false))
        info.fileIsOnDesktop = true
        #expect(MediaResolver.source(for: info) == .file(URL(filePath: "/Applications/Safari.app"), onDesktop: true))
        #expect(MediaSource.file(URL(filePath: "/a"), onDesktop: false).site == nil)
    }

    @Test func fileCardsCanBeTurnedOff() {
        #expect(PreviewFilter().allows(.file(URL(filePath: "/a"), onDesktop: false)))
        #expect(!PreviewFilter(files: false).allows(.file(URL(filePath: "/a"), onDesktop: false)))
        #expect(PreviewFilter(files: false).apply(to: Media(items: [.file(URL(filePath: "/a"))])) == nil)
    }

    @Test func desktopAndFoldersCanBeLeftOut() {
        let file = URL(filePath: "/Users/me/Desktop/notes.txt")
        // Finder's folder URLs end in a slash; packages such as apps don't.
        let folder = URL(filePath: "/Users/me/Desktop/Projects/", directoryHint: .isDirectory)
        let app = URL(string: "file:///Applications/Safari.app")!

        let noDesktop = PreviewFilter(filesOnDesktop: false)
        #expect(!noDesktop.allows(.file(file, onDesktop: true)))
        #expect(noDesktop.allows(.file(file, onDesktop: false)))

        let noFolders = PreviewFilter(folders: false)
        #expect(!noFolders.allows(.file(folder, onDesktop: false)))
        #expect(noFolders.allows(.file(file, onDesktop: false)))
        #expect(noFolders.allows(.file(app, onDesktop: false)))
    }
}

struct HiddenCharacterTests {
    @Test func overridesAndControlsAreShownAsCodes() {
        #expect("invoice\u{202E}fdp.app".showingHiddenCharacters == "invoice<U+202E>fdp.app")
        #expect("two\nlines\u{1B}[0m".showingHiddenCharacters == "two<U+000A>lines<U+001B>[0m")
        #expect("café 写真 שלום.txt".showingHiddenCharacters == "café 写真 שלום.txt")
        // Line breaks that push the rest of a name out of sight, and characters that take no room.
        #expect("a.pdf\u{2028}\u{2029}.app".showingHiddenCharacters == "a.pdf<U+2028><U+2029>.app")
        #expect("a\u{200B}b\u{200F}c\u{061C}d\u{2060}e\u{AD}f\u{E0041}".showingHiddenCharacters
            == "a<U+200B>b<U+200F>c<U+061C>d<U+2060>e<U+00AD>f<U+E0041>")
        // Joiners and variation selectors, which Persian, Hindi, and emoji need, and a flag spelled with tags.
        for name in ["می\u{200C}خواهم", "क्\u{200D}ष", "👩\u{200D}🚀 ❤\u{FE0F}", "🏴\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}.txt"] {
            #expect(name.showingHiddenCharacters == name)
        }
    }
}
