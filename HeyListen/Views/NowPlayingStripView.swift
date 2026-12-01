import SwiftUI
import AppKit

public struct NowPlayingStripView: View {
    public let playerState: PlayerState
    public let queueCount: Int
    public let onPlayPause: () -> Void
    public let onPrevious: () -> Void
    public let onNext: () -> Void
    public let onSeek: (Double) -> Void
    public let onVolumeChange: (Int) -> Void
    public let onToggleMute: () -> Void

    @State private var localVolume: Double = 100
    @State private var volumeDebounceTask: Task<Void, Never>?
    @State private var lastVolumeSentAt: Date = .distantPast
    private static let volumeSendInterval: TimeInterval = 0.15
    @State private var thumbnailImage: NSImage?

    public init(
        playerState: PlayerState,
        queueCount: Int = 0,
        onPlayPause: @escaping () -> Void,
        onPrevious: @escaping () -> Void,
        onNext: @escaping () -> Void,
        onSeek: @escaping (Double) -> Void,
        onVolumeChange: @escaping (Int) -> Void,
        onToggleMute: @escaping () -> Void
    ) {
        self.playerState = playerState
        self.queueCount = queueCount
        self.onPlayPause = onPlayPause
        self.onPrevious = onPrevious
        self.onNext = onNext
        self.onSeek = onSeek
        self.onVolumeChange = onVolumeChange
        self.onToggleMute = onToggleMute
    }

    private var isNothingPlaying: Bool {
        playerState.videoId.isEmpty && !playerState.isAdPlaying
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // ── Left column: artwork + title, seek bar, transport ────────
            VStack(spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    thumbnailView
                    VStack(alignment: .leading, spacing: 3) {
                        if playerState.isAdPlaying {
                            Label("Advertisement", systemImage: "megaphone.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.orange)
                        } else if !playerState.title.isEmpty {
                            Text(playerState.title)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .foregroundColor(.primary)
                        } else if !playerState.videoId.isEmpty {
                            // Title is being looked up (video started from the TV) — show a placeholder, never the raw ID.
                            Text("Loading video title…")
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                                .redacted(reason: .placeholder)
                            Text("Channel name")
                                .font(.system(size: 11))
                                .redacted(reason: .placeholder)
                        } else {
                            Text("Nothing playing")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.secondary)
                            Text("Search below to start a video on your TV")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary.opacity(0.8))
                        }

                        if !playerState.channelTitle.isEmpty && !playerState.isAdPlaying {
                            Text(playerState.channelTitle)
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // Seek bar; transport sits on the time row, centered between elapsed and total time.
                SeekBarView(
                    currentTime: playerState.currentTime,
                    duration: playerState.duration,
                    sponsorSegments: playerState.sponsorSegments,
                    isEnabled: !isNothingPlaying,
                    onSeek: onSeek
                ) {
                    HStack(spacing: 26) {
                        transportButton("backward.end.fill", help: "Previous video", action: onPrevious)

                        Button(action: onPlayPause) {
                            Image(systemName: playerState.playbackState == .playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundColor(Color(NSColor.windowBackgroundColor))
                                .offset(x: playerState.playbackState == .playing ? 0 : 1.5)
                                .frame(width: 46, height: 46)
                                .background(Circle().fill(Color.primary.opacity(isNothingPlaying ? 0.25 : 0.9)))
                                .contentShape(Circle())
                        }
                        .buttonStyle(PressableButtonStyle())
                        .disabled(isNothingPlaying)
                        .help(playerState.playbackState == .playing ? "Pause" : "Play")
                        .keyboardShortcut(.space, modifiers: [])

                        transportButton("forward.end.fill",
                                        help: queueCount > 0 ? "Play next in queue (\(queueCount) queued)" : "Next video",
                                        action: onNext)
                    }
                }
            }

            // ── Right: vertical volume pill (Control Center style) ───────
            VerticalVolumePill(
                value: $localVolume,
                isMuted: playerState.isMuted,
                symbol: volumeSymbol,
                onToggleMute: onToggleMute
            )
            .frame(width: 34)
            .frame(maxHeight: .infinity)
            .help(playerState.isMuted ? "Muted — click the speaker to unmute" : "Volume \(Int(localVolume.rounded()))%")
        }
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: localVolume) { _, newValue in
            let rounded = Int(newValue.rounded())
            guard rounded != playerState.volume else { return }
            scheduleVolumeCommand(rounded)
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .onChange(of: playerState.volume) { _, newRemoteVolume in
            if Int(localVolume.rounded()) != newRemoteVolume {
                localVolume = Double(newRemoteVolume)
            }
        }
        .task(id: playerState.videoId) {
            await loadCurrentThumbnail(for: playerState.videoId)
        }
        .onAppear {
            localVolume = Double(playerState.volume)
        }
    }

    private var volumeSymbol: String {
        if playerState.isMuted || localVolume < 1 { return "speaker.slash.fill" }
        if localVolume < 34 { return "speaker.wave.1.fill" }
        if localVolume < 67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private func transportButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 40, height: 40)
                .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle(hoverBackground: true))
        .foregroundColor(isNothingPlaying ? .secondary.opacity(0.4) : .primary.opacity(0.85))
        .disabled(isNothingPlaying)
        .help(help)
    }

    @ViewBuilder
    private var thumbnailView: some View {
        Group {
            if let image = thumbnailImage, !playerState.videoId.isEmpty {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(16 / 9, contentMode: .fill)
            } else {
                Rectangle()
                    .fill(Color.secondary.opacity(0.12))
                    .overlay {
                        Image(systemName: playerState.isAdPlaying ? "megaphone.fill" : "tv")
                            .font(.system(size: 18))
                            .foregroundColor(.secondary.opacity(0.6))
                    }
            }
        }
        .frame(width: 96, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func loadCurrentThumbnail(for videoId: String) async {
        guard !videoId.isEmpty,
              let url = URL(string: "https://i.ytimg.com/vi/\(videoId)/mqdefault.jpg") else {
            thumbnailImage = nil
            return
        }
        thumbnailImage = await NetworkGateway.shared.loadImage(from: url)
    }

    /// Throttle (not debounce): the first change is sent immediately, then at most every 150 ms while
    /// dragging, and the final value is always sent.
    private func scheduleVolumeCommand(_ volume: Int) {
        volumeDebounceTask?.cancel()
        let elapsed = Date().timeIntervalSince(lastVolumeSentAt)
        if elapsed >= Self.volumeSendInterval {
            lastVolumeSentAt = Date()
            onVolumeChange(volume)
            return
        }
        let wait = Self.volumeSendInterval - elapsed
        volumeDebounceTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled else { return }
            lastVolumeSentAt = Date()
            onVolumeChange(volume)
        }
    }
}

/// Control Center–style vertical volume pill: fills from the bottom, speaker icon inside.
/// Drag anywhere to set the volume; click the speaker icon to toggle mute.
private struct VerticalVolumePill: View {
    @Binding var value: Double
    let isMuted: Bool
    let symbol: String
    let onToggleMute: () -> Void

    @State private var isHovering = false
    @State private var isDragging = false
    private static let iconZone: CGFloat = 30

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height
            let level = isMuted ? 0 : min(1, max(0, value / 100))
            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

            ZStack(alignment: .bottom) {
                shape.fill(Color.secondary.opacity(isHovering || isDragging ? 0.2 : 0.14))

                Rectangle()
                    .fill(Color.primary.opacity(0.82))
                    .frame(height: level * height)

                // Icon drawn twice: secondary over the empty track, inverted over the filled part.
                icon.foregroundColor(.secondary)
                icon.foregroundColor(Color(NSColor.windowBackgroundColor))
                    .mask(alignment: .bottom) {
                        Rectangle().frame(height: level * height)
                    }
            }
            .clipShape(shape)
            .contentShape(shape)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let moved = abs(g.translation.height) > 2
                        let startedOnIcon = g.startLocation.y > height - Self.iconZone
                        guard moved || !startedOnIcon else { return }
                        isDragging = true
                        value = ((1 - min(1, max(0, g.location.y / height))) * 100).rounded()
                    }
                    .onEnded { g in
                        let wasTapOnIcon = abs(g.translation.height) <= 2 && g.startLocation.y > height - Self.iconZone
                        isDragging = false
                        if wasTapOnIcon { onToggleMute() }
                    }
            )
            .animation(.easeOut(duration: isDragging ? 0 : 0.15), value: level)
        }
        .onHover { h in withAnimation(.easeInOut(duration: 0.12)) { isHovering = h } }
    }

    private var icon: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .semibold))
            .frame(height: Self.iconZone)
    }
}

/// Subtle press feedback (and optional hover circle) for plain transport buttons.
private struct PressableButtonStyle: ButtonStyle {
    var hoverBackground = false
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Circle().fill(Color.secondary.opacity(hoverBackground && isHovering ? 0.12 : 0))
            )
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onHover { isHovering = $0 }
    }
}
