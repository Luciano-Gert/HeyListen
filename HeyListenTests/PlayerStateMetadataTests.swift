import Testing
import Foundation
@testable import HeyListen

@MainActor
struct PlayerStateMetadataTests {
    private func nowPlaying(_ id: String) -> LoungeEvent {
        .nowPlaying(NowPlayingData(videoId: id, currentTime: 0, duration: 200, state: .playing))
    }

    @Test func pendingMetadataAppliesWhenTVStartsThatVideo() {
        let state = PlayerState()
        state.setMetadata(for: "a", title: "Song A", channelTitle: "Artist")
        #expect(state.title.isEmpty)

        state.updateFromLoungeEvent(nowPlaying("a"))
        #expect(state.title == "Song A")
        #expect(state.metadataVideoId == "a")
    }

    @Test func tvStartedVideoClearsPreviousTitle() {
        let state = PlayerState()
        state.setMetadata(for: "a", title: "Song A", channelTitle: "Artist")
        state.updateFromLoungeEvent(nowPlaying("a"))

        state.updateFromLoungeEvent(nowPlaying("autoplayed"))
        #expect(state.title.isEmpty)
        #expect(state.metadataVideoId == "a")   // still unknown for the new video → lookup needed
    }
}
