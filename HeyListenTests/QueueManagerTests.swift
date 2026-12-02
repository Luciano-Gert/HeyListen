import Testing
import Foundation
@testable import HeyListen

@MainActor
struct QueueManagerTests {
    @Test func testQueuePlayNextOrdering() {
        let client = LoungeClient.isolatedForTests()
        let manager = QueueManager(loungeClient: client)

        let item1 = QueueItem(videoId: "vid1", title: "Video 1", channelTitle: "Channel 1")
        let item2 = QueueItem(videoId: "vid2", title: "Video 2", channelTitle: "Channel 2")
        let playNextItem = QueueItem(videoId: "vidNext", title: "Video Next", channelTitle: "Channel Next")

        // Add 1 and 2 to queue (playback currently active)
        manager.addToQueue(item: item1, isCurrentlyPlaying: true)
        manager.addToQueue(item: item2, isCurrentlyPlaying: true)
        #expect(manager.queue.map(\.videoId) == ["vid1", "vid2"])

        // User clicks "Play Next" on playNextItem
        manager.playNext(item: playNextItem, isCurrentlyPlaying: true)

        // playNextItem MUST be inserted at index 0 (front of upcoming queue)
        #expect(manager.queue.map(\.videoId) == ["vidNext", "vid1", "vid2"])
    }

    @Test func testAddToQueueWhenIdlePlaysImmediately() {
        let client = LoungeClient.isolatedForTests()
        let manager = QueueManager(loungeClient: client)
        var playedVideoId: String?

        manager.onPlayVideo = { item in
            playedVideoId = item.videoId
        }

        let item = QueueItem(videoId: "vidIdle", title: "Idle Video", channelTitle: "Channel")
        // Not currently playing
        manager.addToQueue(item: item, isCurrentlyPlaying: false)

        #expect(playedVideoId == "vidIdle")
        #expect(manager.queue.isEmpty)
    }

    @Test func testRemoveItemFromQueue() {
        let client = LoungeClient.isolatedForTests()
        let manager = QueueManager(loungeClient: client)

        let item1 = QueueItem(videoId: "vid1", title: "1", channelTitle: "")
        let item2 = QueueItem(videoId: "vid2", title: "2", channelTitle: "")
        let item3 = QueueItem(videoId: "vid3", title: "3", channelTitle: "")

        manager.addToQueue(item: item1, isCurrentlyPlaying: true)
        manager.addToQueue(item: item2, isCurrentlyPlaying: true)
        manager.addToQueue(item: item3, isCurrentlyPlaying: true)

        // Remove item 2
        manager.removeItem(id: item2.id)
        #expect(manager.queue.map(\.videoId) == ["vid1", "vid3"])
    }

    @Test func testHandleVideoPlaybackEndedAdvancesQueue() {
        let client = LoungeClient.isolatedForTests()
        let manager = QueueManager(loungeClient: client)
        var playedVideoId: String?

        manager.onPlayVideo = { item in
            playedVideoId = item.videoId
        }

        let item1 = QueueItem(videoId: "vid1", title: "1", channelTitle: "")
        let item2 = QueueItem(videoId: "vid2", title: "2", channelTitle: "")

        manager.addToQueue(item: item1, isCurrentlyPlaying: true)
        manager.addToQueue(item: item2, isCurrentlyPlaying: true)

        // Video ends -> should play item1 and leave item2 in queue
        manager.handleVideoPlaybackEnded()
        #expect(playedVideoId == "vid1")
        #expect(manager.queue.map(\.videoId) == ["vid2"])
    }
}

@MainActor
struct QueueManagerAutoplayOverrideTests {
    private func makeManager() -> (QueueManager, () -> [String]) {
        let manager = QueueManager(loungeClient: LoungeClient.isolatedForTests())
        var played: [String] = []
        manager.onPlayVideo = { played.append($0.videoId) }
        return (manager, { played })
    }

    @Test func overridesTVAutoplayPickWithQueueHead() {
        let (manager, played) = makeManager()
        manager.addToQueue(item: QueueItem(videoId: "q1", title: "", channelTitle: ""), isCurrentlyPlaying: true)
        manager.handleAutoplayUpNext(videoId: "auto")

        manager.handleNowPlaying(videoId: "auto", previousVideoId: "current",
                                 previousTime: 30, previousDuration: 300)

        #expect(played() == ["q1"])
        #expect(manager.queue.isEmpty)
    }

    @Test func overridesAnyTransitionNearEndOfVideo() {
        let (manager, played) = makeManager()
        manager.addToQueue(item: QueueItem(videoId: "q1", title: "", channelTitle: ""), isCurrentlyPlaying: true)

        manager.handleNowPlaying(videoId: "other", previousVideoId: "current",
                                 previousTime: 295, previousDuration: 300)

        #expect(played() == ["q1"])
    }

    @Test func ignoresManualMidVideoSwitchToNonAutoplayVideo() {
        let (manager, played) = makeManager()
        manager.addToQueue(item: QueueItem(videoId: "q1", title: "", channelTitle: ""), isCurrentlyPlaying: true)
        manager.handleAutoplayUpNext(videoId: "auto")

        manager.handleNowPlaying(videoId: "userPicked", previousVideoId: "current",
                                 previousTime: 30, previousDuration: 300)

        #expect(played().isEmpty)
        #expect(manager.queue.count == 1)
    }

    @Test func ignoresTransitionsRightAfterOwnPlayCommand() {
        let (manager, played) = makeManager()
        manager.playNow(item: QueueItem(videoId: "mine", title: "", channelTitle: ""))
        manager.addToQueue(item: QueueItem(videoId: "q1", title: "", channelTitle: ""), isCurrentlyPlaying: true)
        manager.handleAutoplayUpNext(videoId: "auto")

        manager.handleNowPlaying(videoId: "auto", previousVideoId: "current",
                                 previousTime: 299, previousDuration: 300)

        #expect(played() == ["mine"])
        #expect(manager.queue.count == 1)
    }

    @Test func consumesQueueHeadWhenTVStartsItItself() {
        let (manager, played) = makeManager()
        manager.addToQueue(item: QueueItem(videoId: "q1", title: "", channelTitle: ""), isCurrentlyPlaying: true)
        manager.addToQueue(item: QueueItem(videoId: "q2", title: "", channelTitle: ""), isCurrentlyPlaying: true)

        manager.handleNowPlaying(videoId: "q1", previousVideoId: "current",
                                 previousTime: 30, previousDuration: 300)

        #expect(played() == ["q1"])
        #expect(manager.queue.map(\.videoId) == ["q2"])
    }
}

@MainActor
struct QueueHistoryTests {
    @Test func playedVideosAreKeptMostRecentFirstWithoutDuplicates() {
        let manager = QueueManager(loungeClient: LoungeClient.isolatedForTests(), isHistoryEnabled: { true })
        manager.playNow(item: QueueItem(videoId: "a", title: "A", channelTitle: ""))
        manager.playNow(item: QueueItem(videoId: "b", title: "B", channelTitle: ""))
        manager.playNow(item: QueueItem(videoId: "a", title: "A", channelTitle: ""))
        #expect(manager.history.map(\.videoId) == ["a", "b"])
    }

    @Test func historyDisabledRecordsNothing() {
        let manager = QueueManager(loungeClient: LoungeClient.isolatedForTests(), isHistoryEnabled: { false })
        manager.playNow(item: QueueItem(videoId: "a", title: "A", channelTitle: ""))
        #expect(manager.history.isEmpty)
    }

    @Test func historyPersistsAcrossInstances() throws {
        let suite = "com.luciano.HeyListen.historyTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = QueueManager(loungeClient: LoungeClient.isolatedForTests(), isHistoryEnabled: { true }, historyDefaults: defaults)
        first.playNow(item: QueueItem(videoId: "a", title: "A", channelTitle: "C"))

        let second = QueueManager(loungeClient: LoungeClient.isolatedForTests(), isHistoryEnabled: { true }, historyDefaults: defaults)
        #expect(second.history.map(\.videoId) == ["a"])
        second.clearHistory()
        let third = QueueManager(loungeClient: LoungeClient.isolatedForTests(), isHistoryEnabled: { true }, historyDefaults: defaults)
        #expect(third.history.isEmpty)
    }
}
