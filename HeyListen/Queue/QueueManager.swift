import Foundation

@Observable
@MainActor
public final class QueueManager {
    public var queue: [QueueItem] = []
    /// Videos played through HeyListen, most recent first (when history is enabled).
    public private(set) var history: [QueueItem] = []

    private let loungeClient: LoungeClient
    private let isHistoryEnabled: () -> Bool
    private let historyDefaults: UserDefaults?
    private static let historyKey = "playedHistory"
    private static let historyLimit = 50
    private static let logCategory = "QueueManager"

    public var onPlayVideo: ((QueueItem) -> Void)?

    /// Video we most recently asked the TV to play, and when. Used to tell our own
    /// `setPlaylist` transitions apart from the TV's native autoplay.
    private var requestedVideoId: String?
    private var lastPlayCommandAt: Date?
    /// Most recent `autoplayUpNext` suggestion reported by the TV.
    private var autoplayUpNextId: String?
    /// Window after our own play command during which TV-side transitions are ignored.
    private static let commandGracePeriod: TimeInterval = 6
    /// How close to the end of the previous video a transition must happen to count as "video finished".
    private static let nearEndThreshold: Double = 20

    /// - Parameter historyDefaults: where history is persisted; `nil` keeps it in memory only.
    public init(
        loungeClient: LoungeClient,
        isHistoryEnabled: @escaping () -> Bool = { AppPreferences.shared.keepPlayedHistory },
        historyDefaults: UserDefaults? = nil
    ) {
        self.loungeClient = loungeClient
        self.isHistoryEnabled = isHistoryEnabled
        self.historyDefaults = historyDefaults
        if let data = historyDefaults?.data(forKey: Self.historyKey),
           let saved = try? JSONDecoder().decode([QueueItem].self, from: data) {
            self.history = saved
        }
    }

    // MARK: - History

    private func recordPlayed(_ item: QueueItem) {
        guard isHistoryEnabled() else { return }
        history.removeAll { $0.videoId == item.videoId }
        history.insert(QueueItem(videoId: item.videoId, title: item.title, channelTitle: item.channelTitle,
                                 durationText: item.durationText, thumbnailURL: item.thumbnailURL), at: 0)
        if history.count > Self.historyLimit { history.removeLast(history.count - Self.historyLimit) }
        saveHistory()
    }

    public func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    public func removeFromHistory(id: UUID) {
        history.removeAll { $0.id == id }
        saveHistory()
    }

    private func saveHistory() {
        guard let historyDefaults else { return }
        if history.isEmpty {
            historyDefaults.removeObject(forKey: Self.historyKey)
        } else if let data = try? JSONEncoder().encode(history) {
            historyDefaults.set(data, forKey: Self.historyKey)
        }
    }

    public func playNow(item: QueueItem) {
        AppLog.info(Self.logCategory, "Play now triggered for videoId=\(item.videoId) title=\(item.title)")
        onPlayVideo?(item)
        recordPlayed(item)
        requestedVideoId = item.videoId
        lastPlayCommandAt = Date()
        Task {
            do {
                try await loungeClient.setPlaylist(videoId: item.videoId)
            } catch {
                AppLog.error(Self.logCategory, "playNow failed for videoId=\(item.videoId): \(error.localizedDescription)")
            }
        }
    }

    public func addToQueue(item: QueueItem, isCurrentlyPlaying: Bool) {
        if !isCurrentlyPlaying {
            playNow(item: item)
            return
        }

        // YouTube TV Lounge receivers implement setPlaylist / updatePlaylist (with listId + videoIds),
        // not a standalone addVideo command; append to the authoritative local queue.
        AppLog.info(Self.logCategory, "Appended video to local queue (count=\(queue.count + 1)): videoId=\(item.videoId)")
        queue.append(item)
    }

    public func playNext(item: QueueItem, isCurrentlyPlaying: Bool) {
        if !isCurrentlyPlaying {
            playNow(item: item)
            return
        }

        AppLog.info(Self.logCategory, "Inserted video at front of upcoming queue: videoId=\(item.videoId)")
        queue.insert(item, at: 0)
    }

    public func removeItem(id: UUID) {
        queue.removeAll(where: { $0.id == id })
    }

    public func next() {
        if !queue.isEmpty {
            let nextItem = queue.removeFirst()
            AppLog.info(Self.logCategory, "Advancing to next local queued video: videoId=\(nextItem.videoId)")
            playNow(item: nextItem)
        } else {
            AppLog.info(Self.logCategory, "Local queue empty; sending native Lounge next command")
            Task {
                do {
                    try await loungeClient.next()
                } catch {
                    AppLog.error(Self.logCategory, "next() command failed: \(error.localizedDescription)")
                }
            }
        }
    }

    public func clearQueue() {
        AppLog.info(Self.logCategory, "Cleared queue (removed \(queue.count) items)")
        queue.removeAll()
    }

    public func handleAutoplayUpNext(videoId: String) {
        autoplayUpNextId = videoId.isEmpty ? nil : videoId
    }

    /// Called when the TV reports a `nowPlaying` video, with the player state from *before* the event.
    ///
    /// Apple TV's YouTube app autoplays its own suggestion when a video finishes and usually never
    /// reports `.ended`, so the local queue would never advance. When the TV switches on its own to its
    /// autoplay pick (or switches right at the end of the previous video), replace it with the head of
    /// the local queue.
    public func handleNowPlaying(
        videoId newVideoId: String,
        previousVideoId: String,
        previousTime: Double,
        previousDuration: Double,
        now: Date = Date()
    ) {
        guard !newVideoId.isEmpty, newVideoId != previousVideoId, !previousVideoId.isEmpty else { return }

        // The TV itself started the head of our queue (e.g. it honoured a playlist) — just consume it.
        if queue.first?.videoId == newVideoId {
            let item = queue.removeFirst()
            AppLog.info(Self.logCategory, "TV started queued videoId=\(item.videoId); removed from queue")
            onPlayVideo?(item)
            recordPlayed(item)
            requestedVideoId = item.videoId
            return
        }

        let isAutoplayPick = newVideoId == autoplayUpNextId
        let previousWasNearEnd = previousDuration > 0 && previousTime >= previousDuration - Self.nearEndThreshold
        let sinceCommand = lastPlayCommandAt.map { now.timeIntervalSince($0) } ?? .infinity
        AppLog.info(Self.logCategory, "TV switched \(previousVideoId) -> \(newVideoId) (queue=\(queue.count), autoplayPick=\(isAutoplayPick), nearEnd=\(previousWasNearEnd), requested=\(requestedVideoId ?? "nil"), sinceCommand=\(String(format: "%.1f", sinceCommand))s)")

        guard newVideoId != requestedVideoId else { return }
        guard sinceCommand >= Self.commandGracePeriod else { return }
        guard !queue.isEmpty else { return }
        guard isAutoplayPick || previousWasNearEnd else { return }

        let nextItem = queue.removeFirst()
        AppLog.info(Self.logCategory, "TV autoplayed videoId=\(newVideoId); overriding with queued videoId=\(nextItem.videoId)")
        playNow(item: nextItem)
    }

    public func handleVideoPlaybackEnded() {
        guard !queue.isEmpty else { return }
        if let last = lastPlayCommandAt, Date().timeIntervalSince(last) < Self.commandGracePeriod { return }
        let nextItem = queue.removeFirst()
        AppLog.info(Self.logCategory, "Current video ended; auto-playing queued videoId=\(nextItem.videoId)")
        playNow(item: nextItem)
    }
}
