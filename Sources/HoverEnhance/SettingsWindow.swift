import AppKit
import SwiftUI

/// The Settings window's tabs, in order.
enum SettingsTab: String, CaseIterable, Sendable {
    case general, previews, video, sites, finder, weather, macOS, accounts, advanced

    var title: String { self == .macOS ? "macOS" : rawValue.capitalized }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .previews: "photo.on.rectangle"
        case .video: "play.rectangle"
        case .sites: "globe"
        case .finder: "folder"
        case .weather: "cloud.sun"
        case .macOS: "menubar.rectangle"
        case .accounts: "person.crop.circle"
        case .advanced: "wrench.and.screwdriver"
        }
    }
}

/// The Settings window: a toolbar of tabs, each a SwiftUI form bound to `AppSettings`.
@MainActor
final class SettingsWindowController: NSWindowController {
    init(settings: AppSettings, access: AccessibilityWatcher) {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        func host<Content: View>(_ view: Content) -> NSViewController {
            let host = NSHostingController(rootView: view)
            host.sizingOptions = .preferredContentSize
            return host
        }
        for tab in SettingsTab.allCases {
            let host = switch tab {
            case .general: host(GeneralSettingsView(settings: settings))
            case .previews: host(PreviewsSettingsView(settings: settings))
            case .video: host(VideoSettingsView(settings: settings))
            case .sites: host(SitesSettingsView(settings: settings))
            case .finder: host(FinderSettingsView(settings: settings))
            case .weather: host(WeatherSettingsView(settings: settings))
            case .macOS: host(MacOSSettingsView(settings: settings))
            case .accounts: host(AccountsSettingsView(account: YouTubeAccount.shared))
            case .advanced: host(AdvancedSettingsView(settings: settings, access: access, updates: Updates.shared))
            }
            host.title = tab.title
            let item = NSTabViewItem(viewController: host)
            item.label = tab.title
            item.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: tab.title)
            item.identifier = tab.rawValue
            tabs.addTabViewItem(item)
        }

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Shows the window with `tab` selected, if given.
    func show(tab: SettingsTab?) {
        if let tab, let tabs = contentViewController as? NSTabViewController,
           let index = tabs.tabViewItems.firstIndex(where: { $0.identifier as? String == tab.rawValue }) {
            tabs.selectedTabViewItemIndex = index
        }
        show()
    }

    func show() {
        window?.showFromMenuBar()
    }
}

/// Housekeeping the Advanced tab offers.
enum Maintenance {
    static var imageCacheBytes: Int { ImageLoader.diskCache.currentDiskUsage }

    static func clearImageCache() {
        ImageLoader.diskCache.removeAllCachedResponses()
    }

    /// Cookies and storage from pages HoverEnhance loads, such as the cookie from Reddit's browser check, and
    /// the answers to site lookups that versions before 0.11.4 left in the shared cache.
    @MainActor
    static func clearWebsiteData() async {
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        URLCache.shared.removeAllCachedResponses()
        await WebPageLoader.clearWebsiteData()
    }
}

extension NSWindow {
    /// Brings the window to the front from the menu bar. Since macOS 14, activating the app is only a
    /// request, which the system can turn down or grant late while the status menu is still closing;
    /// the window then opened behind the frontmost app, so the first click seemed to do nothing.
    /// Ordering it front regardless brings it up either way, and it becomes key once the app
    /// activates or it's clicked.
    func showFromMenuBar() {
        NSApp.activate()
        if !isVisible { center() }
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }
}
