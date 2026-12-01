import SwiftUI
import AppKit

public struct ResultRowView: View {
    public let result: SearchResult
    public let onPlayNow: () -> Void
    public let onPlayNext: () -> Void
    public let onAddToQueue: () -> Void

    @State private var thumbnailImage: NSImage?
    @State private var isHovering: Bool = false
    @State private var confirmedAction: ConfirmedAction?
    @State private var confirmTask: Task<Void, Never>?

    private enum ConfirmedAction { case playNext, addToQueue }

    public init(
        result: SearchResult,
        onPlayNow: @escaping () -> Void,
        onPlayNext: @escaping () -> Void,
        onAddToQueue: @escaping () -> Void
    ) {
        self.result = result
        self.onPlayNow = onPlayNow
        self.onPlayNext = onPlayNext
        self.onAddToQueue = onAddToQueue
    }

    public var body: some View {
        HStack(spacing: 10) {
            thumbnail

            VStack(alignment: .leading, spacing: 2) {
                Text(result.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(2)
                    .foregroundColor(.primary)
                    .help(result.title)
                Text(result.channelTitle)
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Same round icon buttons as the Up Next rows.
            HStack(spacing: 4) {
                RowIconButton(symbol: "play.fill", help: "Play now on the TV", action: onPlayNow)
                RowIconButton(
                    symbol: confirmedAction == .playNext ? "checkmark" : "arrow.turn.down.right",
                    help: "Play next — right after the current video",
                    tint: confirmedAction == .playNext ? .green : nil,
                    action: { onPlayNext(); confirm(.playNext) }
                )
                RowIconButton(
                    symbol: confirmedAction == .addToQueue ? "checkmark" : "plus",
                    help: "Add to the end of Up Next",
                    tint: confirmedAction == .addToQueue ? .green : nil,
                    action: { onAddToQueue(); confirm(.addToQueue) }
                )
            }
            .opacity(isHovering || confirmedAction != nil ? 1 : 0.55)
        }
        .padding(.horizontal, 12)
        .background(isHovering ? Color.secondary.opacity(0.06) : Color.clear)
        .contentShape(Rectangle())
        .onHover { h in
            withAnimation(.easeInOut(duration: 0.1)) { isHovering = h }
        }
        .task {
            if let url = result.thumbnailURL {
                thumbnailImage = await NetworkGateway.shared.loadImage(from: url)
            }
        }
    }

    private var thumbnail: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let image = thumbnailImage {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(16 / 9, contentMode: .fill)
                } else {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.12))
                        .overlay {
                            Image(systemName: "play.rectangle")
                                .foregroundColor(.secondary.opacity(0.5))
                                .font(.system(size: 14))
                        }
                }
            }
            .frame(width: 80, height: 45)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

            if !result.durationText.isEmpty {
                Text(result.durationText)
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.black.opacity(0.78))
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                    .padding(4)
            }
        }
    }

    private func confirm(_ action: ConfirmedAction) {
        confirmTask?.cancel()
        withAnimation(.easeInOut(duration: 0.15)) { confirmedAction = action }
        confirmTask = Task {
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.15)) { confirmedAction = nil }
        }
    }
}
