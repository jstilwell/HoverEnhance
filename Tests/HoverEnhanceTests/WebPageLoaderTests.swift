import AppKit
import Testing
import WebKit
@testable import HoverEnhance

@MainActor
struct WebPageLoaderTests {
    /// Rules that don't compile would load pages with nothing blocked, silently.
    @Test func itsContentRulesCompile() async throws {
        let rules = try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "HoverEnhanceTests.textOnly", encodedContentRuleList: WebPageLoader.textOnly)
        #expect(rules != nil)
    }

    @Test func cookiesAreSharedOnlyFromTheSiteItself() {
        for domain in ["reddit.com", ".reddit.com", "www.reddit.com"] { #expect(WebPageLoader.isCookie(domain: domain, of: "reddit.com")) }
        #expect(!WebPageLoader.isCookie(domain: "notreddit.com", of: "reddit.com"))
        #expect(!WebPageLoader.isCookie(domain: ".reddit.com.example.com", of: "reddit.com"))
    }
}

struct EscapeKeyTests {
    @Test func onlyEscByItselfClosesAPreviewAlone() {
        #expect(PreviewController.isPlainEscape(keyCode: 53, modifiers: []))
        #expect(PreviewController.isPlainEscape(keyCode: 53, modifiers: [.capsLock, .function]))
        #expect(!PreviewController.isPlainEscape(keyCode: 53, modifiers: [.command, .option]))
        #expect(!PreviewController.isPlainEscape(keyCode: 36, modifiers: []))
    }
}
