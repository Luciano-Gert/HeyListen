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

/// Skip Ad is retried while the ad is still showing (the command can fail or be ignored).
/// Uses a short retry interval; commands fail because the client is unpaired.
struct AdSkipRetryTests {
    private func makeHandler() -> AdHandler {
        AdHandler(loungeClient: .isolatedForTests(), preferences: .shared, skipRetryInterval: 0.05)
    }

    private func settle() async { try? await Task.sleep(nanoseconds: 500_000_000) }

    @Test func failedSkipIsRetriedUntilTheLimit() async {
        guard AppPreferences.shared.skipAds else { return }
        let handler = makeHandler()
        await handler.handleAdPlaying(AdPlayingData(contentVideoId: "v", isSkipEnabled: true))
        await settle()
        #expect(await handler.skipAttempts == 5)   // first try + 4 retries
    }

    @Test func retriesStopWhenTheAdEnds() async {
        guard AppPreferences.shared.skipAds else { return }
        let handler = makeHandler()
        await handler.handleAdPlaying(AdPlayingData(contentVideoId: "v", isSkipEnabled: true))
        await handler.handleAdNoLongerShowing()
        await settle()
        #expect(await handler.skipAttempts == 1)
    }

    @Test func duplicateSkippableEventsShareOneRetryLoop() async {
        guard AppPreferences.shared.skipAds else { return }
        let handler = makeHandler()
        for _ in 0..<3 {
            await handler.handleAdStateChange(AdStateData(adState: "1081", currentTime: 0, isSkipEnabled: true))
        }
        await settle()
        #expect(await handler.skipAttempts == 5)
    }

    @Test func timelineAdUsesTheSameRetries() async {
        guard AppPreferences.shared.skipAds else { return }
        let handler = makeHandler()
        await handler.handleAdDetected(true)
        await settle()
        #expect(await handler.skipAttempts == 5)
        await handler.handleAdDetected(false)
        #expect(await !handler.isMutedForAd)
    }
}
