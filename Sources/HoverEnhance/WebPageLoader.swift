import WebKit

/// Loads pages in an offscreen WebKit view, for sites that only serve content to a real browser
/// engine (Reddit answers scripted requests with a JavaScript check). Cookies the page sets are
/// shared with URLSession, so later plain requests to that site get through.
@MainActor
final class WebPageLoader {
    static let shared = WebPageLoader()

    /// Bumped per load; an older load still polling gives up when it sees a newer one.
    private var generation = 0

    /// Only the page's text is wanted, so its pictures, video, and fonts aren't fetched: the page arrives
    /// sooner, and the servers behind its ads' images never hear of it. The checks these loads are for are
    /// scripts, so the sites' own stay, and those of the services that run the checks (`scriptHosts`); other
    /// scripts, for ads and tracking, don't load.
    static let textOnly: String = {
        let anyone = #"{"trigger": {"url-filter": ".*", "resource-type": ["script"], "load-type": ["third-party"]}, "action": {"type": "block"}}"#
        let needed = scriptHosts.map { host in
            let pattern = #"^https://([^/:]+\\.)?"# + host.replacingOccurrences(of: ".", with: #"\\."#) + "/"
            return #"{"trigger": {"url-filter": "\#(pattern)", "resource-type": ["script"]}, "action": {"type": "ignore-previous-rules"}}"#
        }
        let heavy = #"{"trigger": {"url-filter": ".*", "resource-type": ["image", "media", "font"]}, "action": {"type": "block"}}"#
        return "[" + ([anyone] + needed + [heavy]).joined(separator: ", ") + "]"
    }()

    /// Reddit's and Letterboxd's own script servers, and the bot checks' (Cloudflare's, and Google's reCAPTCHA).
    private static let scriptHosts = ["reddit.com", "redditstatic.com", "letterboxd.com", "ltrbxd.com", "challenges.cloudflare.com",
                                      "google.com", "gstatic.com", "recaptcha.net"]
    private var rules: WKContentRuleList?
    private var compiling: Task<Void, Never>?

    /// Compiled once; a load that starts while it's compiling waits for it.
    private func textOnlyRules() async -> WKContentRuleList? {
        if compiling == nil {
            compiling = Task {
                rules = try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "HoverEnhance.textOnly", encodedContentRuleList: Self.textOnly)
            }
        }
        await compiling?.value
        return rules
    }

    /// The outer HTML of the first element matching `selector` once the page has one, or nil if it
    /// doesn't appear within `timeout`.
    func html(at url: URL, selector: String, timeout: Duration = .seconds(10)) async -> String? {
        await evaluate("document.querySelector(\(Self.javaScriptString(selector)))?.outerHTML ?? null", at: url, timeout: timeout)?.result
    }

    /// The whole page once it's all been read and has an element matching `selector`, and where it ended
    /// up after any redirects, or nil if that doesn't happen within `timeout`.
    func page(at url: URL, once selector: String, timeout: Duration = .seconds(10)) async -> (html: String, url: URL?)? {
        let script = "document.readyState !== 'loading' && document.querySelector(\(Self.javaScriptString(selector))) ? document.documentElement.outerHTML : null"
        return await evaluate(script, at: url, timeout: timeout).map { ($0.result, $0.url) }
    }

    /// Loads `url` and runs `script` until it gives a string.
    private func evaluate(_ script: String, at url: URL, timeout: Duration) async -> (result: String, url: URL?)? {
        generation += 1
        let mine = generation
        // A view per load: a reused one would run `script` in the last page until the new one arrives.
        // Its cookies outlive it, in the shared website data store.
        let configuration = WKWebViewConfiguration()
        // Neither is any use here, and both reach into the local network; see `EmbedPlayer`.
        configuration.allowsAirPlayForMediaPlayback = false
        configuration.userContentController.addUserScript(EmbedPlayer.disableWebRTC)
        if let rules = await textOnlyRules() { configuration.userContentController.add(rules) }
        guard !Task.isCancelled, generation == mine else { return nil }
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1280, height: 900), configuration: configuration)
        webView.load(URLRequest(url: url))
        defer { webView.stopLoading() }

        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, generation == mine else { return nil }
            if let result = try? await webView.evaluateJavaScript(script) as? String {
                await shareCookies(for: webView.url ?? url, from: webView)
                return (result, webView.url)
            }
        }
        return nil
    }

    /// Cookies and storage the offscreen view and the embedded players have collected.
    static func clearWebsiteData() async {
        let store = WKWebsiteDataStore.default()
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    private func shareCookies(for url: URL, from webView: WKWebView) async {
        guard let host = url.host() else { return }
        let domain = host.split(separator: ".").suffix(2).joined(separator: ".")
        for cookie in await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        where Self.isCookie(domain: cookie.domain, of: domain) {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
    }

    /// Whether a cookie for `cookieDomain` (".reddit.com", "www.reddit.com") is `site`'s, not that of one
    /// whose name only ends the same.
    nonisolated static func isCookie(domain cookieDomain: String, of site: String) -> Bool {
        cookieDomain == site || cookieDomain.hasSuffix("." + site)
    }

    private static func javaScriptString(_ string: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: [string])
        return data.flatMap { String(data: $0, encoding: .utf8) }.map { String($0.dropFirst().dropLast()) } ?? "''"
    }
}
