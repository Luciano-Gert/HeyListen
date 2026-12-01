import Foundation

/// Routes Lounge events to the player state, queue, ad handler and SponsorBlock prefetching.
///
/// Lives as a reference type (rather than as a method on the SwiftUI view) so the event handler
/// registered on `LoungeClient` always talks to the same `PlayerState` / `QueueManager` instances
/// the UI shows.
@MainActor
final class LoungeEventRouter {
    let playerState: PlayerState
    let queueManager: QueueManager
    private let adHandler: AdHandler
    private let sponsorBlockService: SponsorBlockService
    private let preferences: AppPreferences
    private let metadataLookup: (String) async -> SearchResult?
    private var metadataLookupInFlight: String?

    init(
        playerState: PlayerState,
        queueManager: QueueManager,
        adHandler: AdHandler,
        sponsorBlockService: SponsorBlockService,
        preferences: AppPreferences,
        metadataLookup: @escaping (String) async -> SearchResult?
    ) {
        self.metadataLookup = metadataLookup
        self.playerState = playerState
        self.queueManager = queueManager
        self.adHandler = adHandler
        self.sponsorBlockService = sponsorBlockService
        self.preferences = preferences
    }

    func handle(_ event: LoungeEvent) {
        let previousVideoId = playerState.videoId
        let previousTime = playerState.currentTime
        let previousDuration = playerState.duration

        playerState.updateFromLoungeEvent(event)

        switch event {
        case .nowPlaying(let np):
            defer { fetchMetadataIfNeeded() }
            queueManager.handleNowPlaying(
                videoId: np.videoId,
                previousVideoId: previousVideoId,
                previousTime: previousTime,
                previousDuration: previousDuration
            )
        case .volumeChanged(let v):
            Task { await adHandler.handleVolumeChange(volume: v.volume, muted: v.muted) }
        case .adStateChange(let ad):
            Task {
                await adHandler.handleAdStateChange(
                    adState: ad.adState,
                    currentTime: ad.currentTime,
                    isSkipEnabled: ad.isSkipEnabled
                )
            }
        case .adPlaying(let ad):
            if let nextVid = ad.contentVideoId, !nextVid.isEmpty {
                prefetchSegments(for: nextVid)
            }
            Task {
                await adHandler.handleAdPlaying(
                    contentVideoId: ad.contentVideoId,
                    isSkipEnabled: ad.isSkipEnabled
                )
            }
        case .autoplayUpNext(let nextVid):
            queueManager.handleAutoplayUpNext(videoId: nextVid)
            if !nextVid.isEmpty { prefetchSegments(for: nextVid) }
        default:
            break
        }
    }

    /// The TV only reports a videoId; fetch title/channel when we don't already know them.
    private func fetchMetadataIfNeeded() {
        let videoId = playerState.videoId
        guard !videoId.isEmpty,
              playerState.metadataVideoId != videoId,
              metadataLookupInFlight != videoId else { return }
        metadataLookupInFlight = videoId
        Task {
            let result = await metadataLookup(videoId)
            if metadataLookupInFlight == videoId { metadataLookupInFlight = nil }
            guard let result, playerState.metadataVideoId != videoId else { return }
            playerState.setMetadata(for: videoId, title: result.title, channelTitle: result.channelTitle)
        }
    }

    private func prefetchSegments(for videoId: String) {
        guard preferences.isSponsorBlockEnabled else { return }
        let service = sponsorBlockService
        let categories = preferences.skipCategories
        let minLength = preferences.minimumSkipLength
        Task {
            _ = await service.getSegments(for: videoId, categories: categories, minimumSkipLength: minLength)
        }
    }
}
