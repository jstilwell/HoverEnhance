import SwiftUI

/// A picture on a card, filling its frame. It loads as previews do, through `ImageLoader`: within the size
/// limit, and without cookies for hosts outside Settings → Sites, which `AsyncImage`'s shared session
/// would keep.
struct CardImage<Placeholder: View>: View {
    let url: URL?
    @ViewBuilder let placeholder: Placeholder
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                placeholder
            }
        }
        .task(id: url) {
            image = nil
            // Decoded as a preview of it would be, since the two share a cache.
            guard let url, LocalNetwork.isWeb(url), case .loaded(let loaded) = await ImageLoader.shared.load(
                [url], page: nil, maxPixelSize: PreviewController.maxPixelSize(), byteLimit: AppSettings.shared.largestImageBytes
            ) else { return }
            image = loaded.image
        }
    }
}

/// A person's or account's picture on a card: round, or a rounded square for an organization. The name
/// beside it says who, so it's hidden from VoiceOver.
struct Avatar: View {
    let url: URL?
    let size: CGFloat
    let placeholder: Color
    var square = false

    var body: some View {
        CardImage(url: url) {
            placeholder
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: square ? size / 5 : size / 2))
        .accessibilityHidden(true)
    }
}

extension Color {
    /// From hex RGB, as 0xF05138.
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension Date {
    /// How long ago, as "3 years ago", or "39 min. ago" in the short style. A date ahead of `now` is now.
    func age(relativeTo now: Date = .now, style: RelativeDateTimeFormatter.UnitsStyle = .full, locale: Locale = .current) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = style
        return formatter.localizedString(for: min(self, now), relativeTo: now)
    }
}
