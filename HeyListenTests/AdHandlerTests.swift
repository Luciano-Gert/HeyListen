import Testing
import Foundation
@testable import HeyListen

/// Commands go to an unpaired client, so they fail: that also covers "skipAd failed".
struct AdHandlerTests {
    private func makeHandler() -> AdHandler {
        AdHandler(loungeClient: .isolatedForTests(), preferences: .shared)
    }

    /// Unskippable ad gets muted, then becomes skippable: sending skipAd must not bring the
    /// sound back before the TV confirms the ad is over (the skip may fail, as it does here).
    @Test func skipDoesNotUnmuteBeforeAdEndIsConfirmed() async {
        guard AppPreferences.shared.muteAds, AppPreferences.shared.skipAds else { return }
        let handler = makeHandler()
        await handler.handleAdPlaying(AdPlayingData(contentVideoId: "v", isSkipEnabled: false))
        #expect(await handler.isMutedForAd)

        await handler.handleAdStateChange(AdStateData(adState: "1081", currentTime: 0, isSkipEnabled: true))
        #expect(await handler.isMutedForAd)

        await handler.handleAdStateChange(AdStateData(adState: "1082", currentTime: 61, isSkipEnabled: false))
        #expect(await !handler.isMutedForAd)
    }

    @Test func duplicateAdEventsMuteOnceAndEndRestores() async {
        guard AppPreferences.shared.muteAds else { return }
        let handler = makeHandler()
        await handler.handleAdPlaying(AdPlayingData(contentVideoId: "v", isSkipEnabled: false))
        await handler.handleAdPlaying(AdPlayingData(contentVideoId: "v", isSkipEnabled: false))
        #expect(await handler.isMutedForAd)
        await handler.handleAdNoLongerShowing()
        #expect(await !handler.isMutedForAd)
        await handler.handleAdNoLongerShowing()   // a second end signal is harmless
        #expect(await !handler.isMutedForAd)
    }

    @Test func adEndBeforeStartLeavesSoundAlone() async {
        let handler = makeHandler()
        await handler.handleAdStateChange(AdStateData(adState: "0", currentTime: 30, isSkipEnabled: false))
        #expect(await !handler.isMutedForAd)
    }
}
