import SwiftUI
import AppKit

public struct QueueView: View {
    public let queue: [QueueItem]
    public let history: [QueueItem]
    public let currentVideoId: String
    public let onRemoveItem: (UUID) -> Void
    public let onPlayItem: (QueueItem) -> Void
    public let onClearQueue: () -> Void
    public let onReplay: (QueueItem) -> Void
    public let onRequeue: (QueueItem) -> Void
    public let onRemoveHistoryItem: (UUID) -> Void
    public let onClearHistory: () -> Void

    static let rowHeight: CGFloat = 56
    static let headerHeight: CGFloat = 30
    static let visibleRows = 4

    public init(
        queue: [QueueItem],
        history: [QueueItem] = [],
        currentVideoId: String = "",
        onRemoveItem: @escaping (UUID) -> Void,
        onPlayItem: @escaping (QueueItem) -> Void,
        onClearQueue: @escaping () -> Void = {},
        onReplay: @escaping (QueueItem) -> Void = { _ in },
        onRequeue: @escaping (QueueItem) -> Void = { _ in },
        onRemoveHistoryItem: @escaping (UUID) -> Void = { _ in },
        onClearHistory: @escaping () -> Void = {}
    ) {
        self.queue = queue
        self.history = history
        self.currentVideoId = currentVideoId
        self.onRemoveItem = onRemoveItem
        self.onPlayItem = onPlayItem
        self.onClearQueue = onClearQueue
        self.onReplay = onReplay
        self.onRequeue = onRequeue
        self.onRemoveHistoryItem = onRemoveHistoryItem
        self.onClearHistory = onClearHistory
    }

    /// Height of all content, capped so roughly 4 rows are visible before scrolling.
    private var listHeight: CGFloat {
        let headers = CGFloat((queue.isEmpty ? 0 : 1) + (history.isEmpty ? 0 : 1)) * Self.headerHeight
        let rows = CGFloat(queue.count + history.count) * Self.rowHeight
        let cap = CGFloat(Self.visibleRows) * Self.rowHeight + Self.headerHeight * 2
        return min(headers + rows, cap)
    }

    public var body: some View {
        if queue.isEmpty && history.isEmpty {
            VStack(spacing: 4) {
                Text("Nothing queued")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                Text("Use Play Next or Add to Queue on a search result.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary.opacity(0.8))
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
        } else {
            VStack(spacing: 0) {
                Divider()
                ScrollView {
                    VStack(spacing: 0) {
                        if !queue.isEmpty {
                            sectionHeader(queue.count == 1 ? "Up Next · 1" : "Up Next · \(queue.count)",
                                          action: "Clear", perform: onClearQueue)
                            ForEach(Array(queue.enumerated()), id: \.element.id) { index, item in
                                QueueRowView(
                                    leading: .number(index + 1),
                                    item: item,
                                    dimmed: false,
                                    buttons: [
                                        .init(symbol: "play.fill", help: "Play now") { onPlayItem(item) },
                                        .init(symbol: "xmark", help: "Remove from queue") { onRemoveItem(item.id) }
                                    ]
                                )
                                .frame(height: Self.rowHeight)
                            }
                        }

                        if !history.isEmpty {
                            sectionHeader("Recently Played", action: "Clear", perform: onClearHistory)
                            ForEach(history) { item in
                                let isCurrent = item.videoId == currentVideoId
                                QueueRowView(
                                    leading: isCurrent ? .nowPlaying : .symbol("clock.arrow.circlepath"),
                                    item: item,
                                    dimmed: !isCurrent,
                                    buttons: [
                                        .init(symbol: "arrow.counterclockwise", help: "Play again") { onReplay(item) },
                                        .init(symbol: "text.badge.plus", help: "Add to queue") { onRequeue(item) },
                                        .init(symbol: "xmark", help: "Remove from history") { onRemoveHistoryItem(item.id) }
                                    ]
                                )
                                .frame(height: Self.rowHeight)
                            }
                        }
                    }
                }
                .scrollIndicators(.visible)
                .frame(height: listHeight)
            }
        }
    }

    private func sectionHeader(_ title: String, action: String, perform: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.secondary)
            Spacer()
            Button(action, action: perform)
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.accentColor)
        }
        .padding(.horizontal, 14)
        .frame(height: Self.headerHeight)
    }
}

private struct RowButton {
    let symbol: String
    let help: String
    let action: () -> Void
}

private enum RowLeading {
    case number(Int)
    case symbol(String)
    case nowPlaying
}

private struct QueueRowView: View {
    let leading: RowLeading
    let item: QueueItem
    let dimmed: Bool
    let buttons: [RowButton]

    @State private var isHovering = false
    @State private var thumbnailImage: NSImage?

    var body: some View {
        HStack(spacing: 10) {
            leadingView
                .frame(width: 14)

            Group {
                if let image = thumbnailImage {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(16 / 9, contentMode: .fill)
                } else {
                    Rectangle().fill(Color.secondary.opacity(0.12))
                }
            }
            .frame(width: 64, height: 36)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .opacity(dimmed ? 0.6 : 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .foregroundColor(dimmed ? .secondary : .primary)
                HStack(spacing: 4) {
                    if !item.channelTitle.isEmpty {
                        Text(item.channelTitle).lineLimit(1)
                    }
                    if !item.durationText.isEmpty {
                        Text("· \(item.durationText)")
                    }
                }
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 2) {
                ForEach(buttons.indices, id: \.self) { i in
                    RowIconButton(symbol: buttons[i].symbol, help: buttons[i].help, action: buttons[i].action)
                }
            }
            .opacity(isHovering ? 1 : 0.55)
        }
        .padding(.horizontal, 12)
        .background(isHovering ? Color.secondary.opacity(0.06) : Color.clear)
        .contentShape(Rectangle())
        .onHover { h in
            withAnimation(.easeInOut(duration: 0.1)) { isHovering = h }
        }
        .task {
            let url = item.thumbnailURL ?? URL(string: "https://i.ytimg.com/vi/\(item.videoId)/mqdefault.jpg")
            if let url {
                thumbnailImage = await NetworkGateway.shared.loadImage(from: url)
            }
        }
    }

    @ViewBuilder
    private var leadingView: some View {
        switch leading {
        case .number(let n):
            Text("\(n)")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundColor(.secondary)
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: 10))
                .foregroundColor(.secondary.opacity(0.7))
        case .nowPlaying:
            Image(systemName: "speaker.wave.2.fill")
                .font(.system(size: 10))
                .foregroundColor(.accentColor)
                .help("Now playing")
        }
    }
}
