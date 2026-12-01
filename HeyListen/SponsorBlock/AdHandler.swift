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

    public func handleAdStateChange(adState: String, currentTime: Double, isSkipEnabled: Bool) async {
        let isAdEnding = (adState == "0" || adState == "1082") && currentTime != 0.0

        if isAdEnding {
            AppLog.info(Self.logCategory, "Ad state indicates ad ended (adState=\(adState))")
            await handleAdEnded()
        } else if isSkipEnabled && preferences.skipAds {
            AppLog.info(Self.logCategory, "Ad is skippable; sending skipAd")
            do {
                try await loungeClient.skipAd()
            } catch {
                AppLog.error(Self.logCategory, "skipAd failed: \(error.localizedDescription)")
            }
            await handleAdEnded()
        } else if preferences.muteAds {
            await handleAdStarted()
        }
    }

    public func handleAdPlaying(contentVideoId: String?, isSkipEnabled: Bool) async {
        if isSkipEnabled && preferences.skipAds {
            AppLog.info(Self.logCategory, "adPlaying is skippable; sending skipAd")
            do {
                try await loungeClient.skipAd()
            } catch {
                AppLog.error(Self.logCategory, "skipAd failed: \(error.localizedDescription)")
            }
            await handleAdEnded()
        } else if preferences.muteAds {
            await handleAdStarted()
        }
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
