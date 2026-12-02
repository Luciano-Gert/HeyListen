import Testing
import SwiftUI
import AppKit
@testable import HeyListen

/// Generates the README screenshots from the real views with sample data (no TV, no network).
///
/// Run with:
///   TEST_RUNNER_HEYLISTEN_SCREENSHOTS=1 xcodebuild test -project HeyListen.xcodeproj -scheme HeyListen \
///     -destination 'platform=macOS' -only-testing:HeyListenTests/ScreenshotTests
/// PNGs are written to the test host's temporary directory under `screenshots/`
/// (~/Library/Containers/com.luciano.HeyListen/Data/tmp/screenshots) — copy them to docs/screenshots.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["HEYLISTEN_SCREENSHOTS"] != nil))
struct ScreenshotTests {

    // MARK: Sample data (all fictional)

    private struct Sample {
        let id: String, title: String, channel: String, duration: String, hue: Double
    }

    private let nowPlaying = Sample(id: "np0000000a1", title: "Midnight Drive — Synthwave Mix for Late Night Coding",
                                    channel: "Neon Atlas", duration: "58:12", hue: 0.78)

    private let results: [Sample] = [
        .init(id: "sr0000000b1", title: "Lo-fi Beats to Relax and Study To", channel: "Quiet Harbor", duration: "1:02:44", hue: 0.58),
        .init(id: "sr0000000b2", title: "Rainy Café Jazz — Smooth Piano for Focus", channel: "Velvet Room", duration: "47:05", hue: 0.08),
        .init(id: "sr0000000b3", title: "Deep Focus Ambient Mix (No Ads)", channel: "Northern Lights FM", duration: "2:11:30", hue: 0.47),
        .init(id: "sr0000000b4", title: "Chillhop Essentials — Autumn Edition", channel: "Maple Records", duration: "1:15:09", hue: 0.03),
        .init(id: "sr0000000b5", title: "Sunday Morning Acoustic Sessions", channel: "Porch Light", duration: "38:21", hue: 0.13),
    ]

    private let upNext: [Sample] = [
        .init(id: "un0000000c1", title: "City Pop Night Drive — 80s Japanese Mix", channel: "Tokyo Sunset", duration: "1:04:18", hue: 0.92),
        .init(id: "un0000000c2", title: "Synth Dreams Vol. 3", channel: "Neon Atlas", duration: "52:40", hue: 0.70),
    ]

    private let played: [Sample] = [
        .init(id: "np0000000a1", title: "Midnight Drive — Synthwave Mix for Late Night Coding", channel: "Neon Atlas", duration: "58:12", hue: 0.78),
        .init(id: "pl0000000d1", title: "Coffee Shop Bossa Nova", channel: "Velvet Room", duration: "44:52", hue: 0.10),
        .init(id: "pl0000000d2", title: "Ocean Waves & Soft Piano", channel: "Quiet Harbor", duration: "1:00:00", hue: 0.53),
    ]

    // MARK: Screenshots

    @Test func generateScreenshots() async throws {
        primeThumbnails()

        try await capture(name: "search-light", dark: false, showUpNext: false)
        try await capture(name: "upnext-dark", dark: true, showUpNext: true)
        try await capture(name: "search-dark", dark: true, showUpNext: false)
        try await capture(name: "upnext-light", dark: false, showUpNext: true)
    }

    private func makeScene(showUpNext: Bool) throws -> (PlayerState, QueueManager, SearchService) {
        let player = PlayerState()
        player.setMetadata(for: nowPlaying.id, title: nowPlaying.title, channelTitle: nowPlaying.channel)
        player.updateFromLoungeEvent(.nowPlaying(NowPlayingData(videoId: nowPlaying.id, currentTime: 1_284,
                                                                 duration: 3_492, state: .paused)))
        player.playbackState = .playing
        player.volume = 65
        player.screenName = "Living Room"
        player.updateFromLoungeEvent(.loungeStatus(screenOnline: true, screenName: "Living Room"))
        player.sponsorSegments = [
            SponsorSegment(start: 0, end: 95, category: "intro", actionType: "skip", uuid: "s1"),
            SponsorSegment(start: 1_840, end: 1_930, category: "sponsor", actionType: "skip", uuid: "s2"),
        ]

        let suite = "com.luciano.HeyListen.screenshots.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let history = played.map(queueItem)
        defaults.set(try JSONEncoder().encode(history), forKey: "playedHistory")
        let queue = QueueManager(loungeClient: LoungeClient.isolatedForTests(), isHistoryEnabled: { true }, historyDefaults: defaults)
        queue.queue = upNext.map(queueItem)

        let search = SearchService()
        search.setPreviewState(query: "focus music", results: results.map {
            SearchResult(videoId: $0.id, title: $0.title, channelTitle: $0.channel, durationText: $0.duration,
                         thumbnailURL: thumbURL($0.id))
        })
        return (player, queue, search)
    }

    private func capture(name: String, dark: Bool, showUpNext: Bool) async throws {
        let (player, queue, search) = try makeScene(showUpNext: showUpNext)
        var reportedSize = CGSize(width: MainView.popoverWidth, height: 500)

        let root = MainView(previewPlayer: player, previewQueue: queue, previewSearch: search,
                            showUpNext: showUpNext, onContentSizeChange: { reportedSize = $0 })
        // cacheDisplay starts from a white canvas; draw the popover background explicitly so the
        // dark appearance renders correctly.
        let hosting = NSHostingView(rootView: root.background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: MainView.popoverWidth, height: 500),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.backgroundColor = dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.97, alpha: 1)
        window.contentView = hosting
        window.orderFrontRegardless()

        // Let SwiftUI lay out, report its natural height, and load the (pre-cached) thumbnails.
        try await Task.sleep(nanoseconds: 600_000_000)
        window.setContentSize(NSSize(width: MainView.popoverWidth, height: ceil(reportedSize.height)))
        try await Task.sleep(nanoseconds: 600_000_000)
        hosting.layoutSubtreeIfNeeded()

        let rep = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        window.orderOut(nil)

        let framed = framePopover(rep, dark: dark)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("screenshots", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try #require(framed.representation(using: .png, properties: [:]))
            .write(to: dir.appendingPathComponent("\(name).png"))
    }

    // MARK: Helpers

    private func queueItem(_ s: Sample) -> QueueItem {
        QueueItem(videoId: s.id, title: s.title, channelTitle: s.channel, durationText: s.duration,
                  thumbnailURL: thumbURL(s.id))
    }

    private func thumbURL(_ id: String) -> URL { URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")! }

    private func primeThumbnails() {
        for s in [nowPlaying] + results + upNext + played {
            NetworkGateway.shared.primeImageCache(artwork(hue: s.hue, seed: s.id.hashValue), for: thumbURL(s.id))
        }
    }

    /// Abstract gradient "album art" so no real thumbnails end up in the repo.
    private func artwork(hue: Double, seed: Int) -> NSImage {
        let size = NSSize(width: 320, height: 180)
        return NSImage(size: size, flipped: false) { rect in
            let top = NSColor(hue: hue, saturation: 0.55, brightness: 0.95, alpha: 1)
            let bottom = NSColor(hue: (hue + 0.08).truncatingRemainder(dividingBy: 1), saturation: 0.75, brightness: 0.55, alpha: 1)
            NSGradient(starting: top, ending: bottom)?.draw(in: rect, angle: -60)
            let r = CGFloat(abs(seed % 40) + 50)
            NSColor.white.withAlphaComponent(0.18).setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.midX + 40 - r, y: rect.midY - r, width: r * 2, height: r * 2)).fill()
            NSColor.white.withAlphaComponent(0.10).setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.minX + 30, y: rect.minY - 40, width: 140, height: 140)).fill()
            return true
        }
    }

    /// Wraps the captured view in a macOS-popover-like frame: rounded corners, arrow and soft shadow.
    private func framePopover(_ content: NSBitmapImageRep, dark: Bool) -> NSBitmapImageRep {
        let scale = CGFloat(content.pixelsWide) / content.size.width
        let margin: CGFloat = 36, arrow: CGFloat = 10, radius: CGFloat = 12
        let size = NSSize(width: content.size.width + margin * 2, height: content.size.height + margin * 2 + arrow)
        let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        out.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)

        let body = NSRect(x: margin, y: margin, width: content.size.width, height: content.size.height)
        let shape = NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius)
        let tip = NSBezierPath()
        tip.move(to: NSPoint(x: body.midX - arrow, y: body.maxY - 1))
        tip.line(to: NSPoint(x: body.midX, y: body.maxY + arrow))
        tip.line(to: NSPoint(x: body.midX + arrow, y: body.maxY - 1))
        tip.close()
        shape.append(tip)

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(dark ? 0.55 : 0.22)
        shadow.shadowBlurRadius = 22
        shadow.shadowOffset = NSSize(width: 0, height: -8)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.97, alpha: 1)).setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        content.draw(in: body)
        NSGraphicsContext.restoreGraphicsState()

        (dark ? NSColor.white.withAlphaComponent(0.12) : NSColor.black.withAlphaComponent(0.10)).setStroke()
        shape.lineWidth = 1
        shape.stroke()

        NSGraphicsContext.restoreGraphicsState()
        return out
    }
}
