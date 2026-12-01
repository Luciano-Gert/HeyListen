import SwiftUI

/// Seek bar with SponsorBlock markers. The time row can host a `center` view (e.g. transport controls)
/// between the elapsed and total time labels.
public struct SeekBarView<Center: View>: View {
    public let currentTime: Double
    public let duration: Double
    public let sponsorSegments: [SponsorSegment]
    public let onSeek: (Double) -> Void
    public let isEnabled: Bool
    private let center: Center

    @State private var isDragging: Bool = false
    @State private var dragPosition: Double = 0.0
    @State private var isHovering: Bool = false

    public init(
        currentTime: Double,
        duration: Double,
        sponsorSegments: [SponsorSegment],
        isEnabled: Bool = true,
        onSeek: @escaping (Double) -> Void,
        @ViewBuilder center: () -> Center
    ) {
        self.currentTime = currentTime
        self.duration = duration
        self.sponsorSegments = sponsorSegments
        self.isEnabled = isEnabled
        self.onSeek = onSeek
        self.center = center()
    }

    private var displayTime: Double {
        isDragging ? dragPosition : currentTime
    }

    private var knobSize: CGFloat {
        isDragging || isHovering ? 10 : 6
    }

    public var body: some View {
        VStack(spacing: 3) {
            GeometryReader { geo in
                let totalWidth = geo.size.width
                let progress = duration > 0 ? min(1.0, max(0.0, displayTime / duration)) : 0.0

                ZStack(alignment: .leading) {
                    // Track background
                    Capsule()
                        .fill(Color.secondary.opacity(0.25))
                        .frame(height: 4)

                    // SponsorBlock orange markers (behind progress)
                    if duration > 0 {
                        ForEach(sponsorSegments) { segment in
                            let segStart = min(1.0, max(0.0, segment.start / duration))
                            let segEnd = min(1.0, max(0.0, segment.end / duration))
                            let segWidth = max(2.0, (segEnd - segStart) * totalWidth)
                            let segOffset = segStart * totalWidth

                            Capsule()
                                .fill(Color.orange.opacity(0.7))
                                .frame(width: segWidth, height: 4)
                                .offset(x: segOffset)
                        }
                    }

                    // Progress fill — neutral, matching the monochrome transport/volume controls
                    Capsule()
                        .fill(Color.primary.opacity(0.82))
                        .frame(width: max(0, progress * totalWidth), height: 4)

                    // Scrubber knob — appears on hover/drag
                    Circle()
                        .fill(Color.white)
                        .frame(width: knobSize, height: knobSize)
                        .shadow(color: .black.opacity(0.2), radius: 1, x: 0, y: 1)
                        .offset(x: max(0, progress * totalWidth - knobSize / 2))
                        .animation(.easeInOut(duration: 0.1), value: knobSize)
                }
                .frame(height: 12)
                .contentShape(Rectangle())
                .onHover { h in isHovering = h }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            isDragging = true
                            let ratio = min(1.0, max(0.0, value.location.x / totalWidth))
                            dragPosition = ratio * duration
                        }
                        .onEnded { value in
                            let ratio = min(1.0, max(0.0, value.location.x / totalWidth))
                            let target = ratio * duration
                            isDragging = false
                            onSeek(target)
                        }
                )
            }
            .frame(height: 12)
            .disabled(!isEnabled)
            .opacity(isEnabled ? 1 : 0.4)

            // Time stamps, with optional centered content between them
            ZStack {
                HStack {
                    Text(formatTime(displayTime))
                    Spacer()
                    Text(formatTime(duration))
                }
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.secondary)
                .opacity(isEnabled ? 1 : 0.4)

                center
            }
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        guard !seconds.isNaN && !seconds.isInfinite && seconds >= 0 else {
            return "0:00"
        }
        let total = Int(seconds)
        let s = total % 60
        let m = (total / 60) % 60
        let h = total / 3600
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        } else {
            return String(format: "%d:%02d", m, s)
        }
    }
}

extension SeekBarView where Center == EmptyView {
    public init(
        currentTime: Double,
        duration: Double,
        sponsorSegments: [SponsorSegment],
        isEnabled: Bool = true,
        onSeek: @escaping (Double) -> Void
    ) {
        self.init(currentTime: currentTime, duration: duration, sponsorSegments: sponsorSegments,
                  isEnabled: isEnabled, onSeek: onSeek) { EmptyView() }
    }
}
