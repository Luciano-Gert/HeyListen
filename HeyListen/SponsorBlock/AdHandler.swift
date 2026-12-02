import Foundation

public actor AdHandler {
    private static let logCategory = "AdHandler"

    private let loungeClient: LoungeClient
    private let preferences: AppPreferences

    private var isAdPlaying: Bool = false
    private var wasMutedByAd: Bool = false
    private var savedVolume: Int = 100
    private var savedMuted: Bool = false

    public init(
        loungeClient: LoungeClient,
        preferences: AppPreferences = .shared
    ) {
        self.loungeClient = loungeClient
        self.preferences = preferences
    }

    public func handleVolumeChange(volume: Int, muted: Bool) {
        // Guard against pushback-ad pre-fade to 0 (iSponsorBlockTV #524):
        // only record non-zero volume when we are not actively muting an ad.
        if !wasMutedByAd && !isAdPlaying {
            if volume > 0 {
                savedVolume = volume
            }
            savedMuted = muted
        }
    }

    public func handleAdStateChange(_ ad: AdStateData) async {
        if ad.isAdEnding {
            AppLog.info(Self.logCategory, "Ad state indicates ad ended (adState=\(ad.adState))")
            await handleAdEnded()
        } else {
            await handleAdShowing(isSkipEnabled: ad.isSkipEnabled, source: "onAdStateChange")
        }
    }

    public func handleAdPlaying(_ ad: AdPlayingData) async {
        await handleAdShowing(isSkipEnabled: ad.isSkipEnabled, source: "adPlaying")
    }

    /// Skip the ad when the TV allows it, otherwise mute it until it ends.
    ///
    /// Sending skipAd doesn't restore the volume: the skip can fail, or the TV can ignore it. If the
    /// ad was muted, the sound comes back only once the TV confirms the ad is over (an ad-ended
    /// `onAdStateChange` or playback resuming, see `handlePlaybackStateChange`).
    private func handleAdShowing(isSkipEnabled: Bool, source: String) async {
        if isSkipEnabled && preferences.skipAds {
            await trySkip(reason: "\(source) reports the ad is skippable")
        } else if preferences.muteAds {
            await handleAdStarted()
        }
    }

    /// For ads detected from the timeline (no ad events from the TV): mute, and try to skip —
    /// once right away and once after 5.5s, when YouTube usually makes ads skippable.
    public func handleAdDetected(_ active: Bool) async {
        guard active else {
            await handleAdEnded()
            return
        }
        if preferences.muteAds {
            await handleAdStarted()
        } else {
            isAdPlaying = true
        }
        guard preferences.skipAds else { return }
        await trySkip(reason: "ad detected")
        try? await Task.sleep(nanoseconds: 5_500_000_000)
        if isAdPlaying {
            await trySkip(reason: "ad still playing after 5.5s")
        }
    }

    /// Whether HeyListen has muted the TV for an ad and not yet restored it (tests).
    var isMutedForAd: Bool { wasMutedByAd }

    private func trySkip(reason: String) async {
        AppLog.info(Self.logCategory, "Trying skipAd (\(reason))")
        do {
            try await loungeClient.skipAd()
        } catch {
            AppLog.error(Self.logCategory, "skipAd failed: \(error.localizedDescription)")
        }
    }

    /// Called when the player stops showing an ad (playback resumed, an ad-ended event or a new
    /// video). Restores the sound if an ad muted it.
    public func handleAdNoLongerShowing() async {
        guard wasMutedByAd else { return }
        AppLog.info(Self.logCategory, "Ad no longer showing; restoring audio")
        await handleAdEnded()
    }

    public func handlePlaybackStateChange(state: PlaybackStatus) async {
        if state == .playing && wasMutedByAd {
            AppLog.info(Self.logCategory, "Playback resumed after ad; restoring audio")
            await handleAdEnded()
        }
    }

    private func handleAdStarted() async {
        isAdPlaying = true
        guard !wasMutedByAd else { return }
        wasMutedByAd = true

        AppLog.info(Self.logCategory, "Ad started; muting audio (savedVolume=\(savedVolume))")
        do {
            try await loungeClient.setMuted(true)
        } catch {
            AppLog.error(Self.logCategory, "Ad mute failed: \(error.localizedDescription)")
        }
    }

    private func handleAdEnded() async {
        isAdPlaying = false
        guard wasMutedByAd else { return }
        wasMutedByAd = false
        let restoreVol = max(1, savedVolume)
        let restoreMuted = savedMuted

        AppLog.info(Self.logCategory, "Ad ended; restoring volume=\(restoreVol) muted=\(restoreMuted)")
        do {
            try await loungeClient.setVolume(volume: restoreVol, muted: restoreMuted)
        } catch {
            AppLog.error(Self.logCategory, "Restore volume after ad failed: \(error.localizedDescription)")
        }
    }
}
