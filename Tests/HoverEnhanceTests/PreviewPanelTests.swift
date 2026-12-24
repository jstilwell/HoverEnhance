import AppKit
import SwiftUI
import Testing
@testable import HoverEnhance

/// In a window far off every screen.
@MainActor
struct CardScalingTests {
    private final class Clicks { var count = 0 }

    private struct Card: View {
        let clicks: Clicks
        var body: some View {
            VStack(spacing: 0) {
                Color.red.frame(width: 300, height: 360)
                Button("Quit") { clicks.count += 1 }.frame(width: 300, height: 40)
            }
        }
    }

    /// Clicks at `point` in the window, counted from its bottom left.
    private func click(_ point: CGPoint, in window: NSWindow) throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
    }

    @Test(arguments: [1, 0.5]) func aCardWithoutRoomIsDrawnSmallerAndStillTakesClicks(scale: CGFloat) throws {
        let clicks = Clicks()
        let card = CardHostingView(Card(clicks: clicks))
        let natural = card.fittingSize
        #expect(natural == CGSize(width: 300, height: 400))
        let size = CGSize(width: natural.width * scale, height: natural.height * scale)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let container = NSView(frame: CGRect(origin: .zero, size: size))
        window.contentView = container
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        container.addSubview(card)
        card.frame = container.bounds
        PreviewPanel.fit(card, natural: natural)
        // SwiftUI takes up the new scale on the run loop's next turn.
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        // The button is the bottom tenth, whatever the size.
        try click(CGPoint(x: size.width / 2, y: size.height * 0.05), in: window)
        #expect(clicks.count == 1)
        try click(CGPoint(x: size.width / 2, y: size.height * 0.5), in: window)
        #expect(clicks.count == 1)
        // What it asks for stays its own size, or refitting it would shrink it again each time.
        #expect(card.fittingSize == natural)

        // With room again, as when a list in it empties, it's back to full size.
        card.frame = CGRect(origin: .zero, size: natural)
        PreviewPanel.fit(card, natural: natural)
        #expect(card.scaling.scale == 1)
    }
}

@MainActor
struct LoadingIndicatorTests {
    private final class Shown { var count = 0 }

    @Test func aLoadThatFindsNothingLeavesNoSpinner() async throws {
        let shown = Shown()
        #expect(await PreviewController.withIndicator(after: .milliseconds(20), show: { shown.count += 1 }) { false } == false)
        try await Task.sleep(for: .milliseconds(80))
        #expect(shown.count == 0)
        // One that takes a while does get one.
        #expect(await PreviewController.withIndicator(after: .milliseconds(20), show: { shown.count += 1 }) {
            try? await Task.sleep(for: .milliseconds(200))
            return true
        })
        #expect(shown.count == 1)
    }

    @Test func aHoverThatEndedGetsNoSpinnerThoughItsLoadGoesOn() async throws {
        let shown = Shown()
        let load = Task {
            await PreviewController.withIndicator(after: .milliseconds(50), show: { shown.count += 1 }) {
                // Finishes its slow part regardless of being cancelled.
                await Task.detached { try? await Task.sleep(for: .milliseconds(200)) }.value
                return false
            }
        }
        try await Task.sleep(for: .milliseconds(10))
        load.cancel()
        _ = await load.value
        #expect(shown.count == 0)
    }
}
