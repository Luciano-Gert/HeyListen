import Testing
import Foundation
@testable import HeyListen

@MainActor
struct PlayerStateAdTests {
    /// Replays the sequence from a real Apple TV log: video at 45s (673s long), a 23s mid-roll ad
    /// reported only via onStateChange, then the video resumes at 58.7s.
    @Test func midRollAdDetectedFromTimelineMismatch() {
        let state = PlayerState()
        state.updateFromLoungeEvent(.nowPlaying(NowPlayingData(videoId: "XL8BtBxD1IQ", currentTime: 45.3, duration: 673, state: .playing)))
        #expect(!state.isAdPlaying)

        state.updateFromLoungeEvent(.stateChange(currentTime: 23, duration: 23, state: .playing))
        #expect(state.isAdPlaying)
        #expect(state.duration == 673)          // seek bar keeps the video's timeline
        #expect(state.currentTime == 45.3)      // not the ad's position
        #expect(state.playbackState == .advertisement)

        state.updateFromLoungeEvent(.stateChange(currentTime: 58.7, duration: 673, state: .buffering))
        #expect(!state.isAdPlaying)
        #expect(state.currentTime == 58.7)
    }

    @Test func unknownVideoLengthNeverFlagsAnAd() {
        let state = PlayerState()
        state.updateFromLoungeEvent(.nowPlaying(NowPlayingData(videoId: "v", currentTime: 0, duration: 0, state: .buffering)))
        state.updateFromLoungeEvent(.stateChange(currentTime: 5, duration: 200, state: .playing))
        #expect(!state.isAdPlaying)
        #expect(state.duration == 200)
    }
}

@MainActor
struct PlayerStateAdSourceTests {
    private func playing(_ state: PlayerState, duration: Double = 673) {
        state.updateFromLoungeEvent(.nowPlaying(NowPlayingData(videoId: "v1", currentTime: 45, duration: duration, state: .playing)))
    }

    /// Ads the TV reports with ad events are handled by AdHandler from those events. They must not
    /// raise `isTimelineAd`, which is what drives the separate mute-and-skip path in MainView.
    @Test func tvReportedAdsNeverRaiseTimelineAd() {
        let state = PlayerState()
        playing(state)
        state.updateFromLoungeEvent(.adStateChange(AdStateData(adState: "1081", currentTime: 0, isSkipEnabled: true)))
        state.updateFromLoungeEvent(.adPlaying(AdPlayingData(contentVideoId: "v1", isSkipEnabled: true)))
        #expect(state.isAdPlaying)
        #expect(!state.isTimelineAd)
    }

    /// Before the fix, a buffering update on the video's own timeline cleared the ad flag mid-ad.
    @Test func videoTimelineUpdateDoesNotEndTvReportedAd() {
        let state = PlayerState()
        playing(state)
        state.updateFromLoungeEvent(.adPlaying(AdPlayingData(contentVideoId: "v1", isSkipEnabled: false)))
        state.updateFromLoungeEvent(.stateChange(currentTime: 45, duration: 673, state: .buffering))
        #expect(state.isAdPlaying)
        #expect(!state.isTimelineAd)
    }

    @Test func timelineAdSetsAndClearsItsOwnFlag() {
        let state = PlayerState()
        playing(state)
        state.updateFromLoungeEvent(.stateChange(currentTime: 23, duration: 23, state: .playing))
        #expect(state.isTimelineAd)
        state.updateFromLoungeEvent(.stateChange(currentTime: 58.7, duration: 673, state: .buffering))
        #expect(!state.isTimelineAd)
        #expect(!state.isAdPlaying)
    }

    /// Live streams can report a duration that keeps growing; a longer timeline is never an ad.
    @Test func growingDurationIsNotAnAd() {
        let state = PlayerState()
        playing(state, duration: 3600)
        state.updateFromLoungeEvent(.stateChange(currentTime: 3605, duration: 3610, state: .playing))
        #expect(!state.isTimelineAd)
        #expect(!state.isAdPlaying)
        #expect(state.duration == 3610)
    }

    /// Switching videos: the new video's first update can arrive before its nowPlaying.
    @Test func requestedVideoDoesNotInheritOldLength() {
        let state = PlayerState()
        playing(state)
        state.noteVideoRequested("v2")
        state.updateFromLoungeEvent(.stateChange(currentTime: 0, duration: 212, state: .buffering))
        #expect(!state.isTimelineAd)
        #expect(!state.isAdPlaying)
    }

    /// The review's case: ad events first, then an update on the ad's own (short) timeline.
    @Test func shortTimelineAfterTvAdEventsIsNotATimelineAd() {
        let state = PlayerState()
        playing(state)
        state.updateFromLoungeEvent(.adPlaying(AdPlayingData(contentVideoId: "v1", isSkipEnabled: true)))
        state.updateFromLoungeEvent(.stateChange(currentTime: 23, duration: 23, state: .playing))
        #expect(!state.isTimelineAd)
        #expect(state.isAdPlaying)
        #expect(state.currentTime == 45)   // seek bar stays on the video
    }

    @Test func shortTimelineMarkedAsAdvertisementIsNotATimelineAd() {
        let state = PlayerState()
        playing(state)
        state.updateFromLoungeEvent(.stateChange(currentTime: 5, duration: 30, state: .advertisement))
        #expect(!state.isTimelineAd)
        #expect(state.isAdPlaying)
    }

    /// After a TV-reported ad ends, a later timeline-only ad is still detected.
    @Test func timelineAdDetectedAfterTvReportedAdEnds() {
        let state = PlayerState()
        playing(state)
        state.updateFromLoungeEvent(.adStateChange(AdStateData(adState: "1081", currentTime: 0, isSkipEnabled: false)))
        state.updateFromLoungeEvent(.adStateChange(AdStateData(adState: "0", currentTime: 60, isSkipEnabled: false)))
        state.updateFromLoungeEvent(.stateChange(currentTime: 23, duration: 23, state: .playing))
        #expect(state.isTimelineAd)
    }

    /// TV autoplay: the previous video ends, then the next (shorter) video's first update arrives
    /// before its nowPlaying.
    @Test func videoEndThenShorterNextVideoIsNotAnAd() {
        let state = PlayerState()
        playing(state)
        state.updateFromLoungeEvent(.stateChange(currentTime: 673, duration: 673, state: .ended))
        state.updateFromLoungeEvent(.stateChange(currentTime: 0, duration: 212, state: .buffering))
        #expect(!state.isTimelineAd)
        #expect(!state.isAdPlaying)
    }

    /// Order seen in a real log: an empty nowPlaying between videos, then the new video.
    @Test func emptyNowPlayingBetweenVideosForgetsOldLength() {
        let state = PlayerState()
        playing(state)
        state.updateFromLoungeEvent(.nowPlaying(NowPlayingData(videoId: "", state: .unstarted)))
        state.updateFromLoungeEvent(.stateChange(currentTime: 0, duration: 212, state: .buffering))
        #expect(!state.isTimelineAd)
    }
}
