import Testing
import Foundation
@testable import HeyListen

@MainActor
struct PlayerStateVolumeTests {
    @Test func delayedEchoBurstDoesNotRewindSlider() {
        let state = PlayerState()
        let t0 = Date()
        state.noteLocalVolume(82, now: t0)
        state.noteLocalVolume(41, now: t0.addingTimeInterval(0.2))
        state.noteLocalVolume(65, now: t0.addingTimeInterval(0.4))

        // TV confirms all three ~5s later, in a burst.
        for v in [82, 41, 65] {
            state.applyRemoteVolume(v, muted: false, now: t0.addingTimeInterval(5))
        }
        #expect(state.volume == 65)
    }

    @Test func externalVolumeChangeIsApplied() {
        let state = PlayerState()
        let t0 = Date()
        state.noteLocalVolume(50, now: t0)
        // Someone used the TV remote: a value we never sent, after the user stopped adjusting.
        state.applyRemoteVolume(20, muted: false, now: t0.addingTimeInterval(3))
        #expect(state.volume == 20)
    }

    @Test func remoteMuteAppliesUnlessUserJustToggled() {
        let state = PlayerState()
        let t0 = Date()
        state.applyRemoteVolume(50, muted: true, now: t0)
        #expect(state.isMuted)

        state.noteLocalMute(false, now: t0.addingTimeInterval(1))
        state.applyRemoteVolume(50, muted: true, now: t0.addingTimeInterval(1.5))   // stale echo
        #expect(!state.isMuted)
    }
}
