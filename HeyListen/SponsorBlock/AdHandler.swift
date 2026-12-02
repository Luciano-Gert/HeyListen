import Foundation

public actor AdHandler {
    private static let logCategory = "AdHandler"

    private let loungeClient: LoungeClient
    private let preferences: AppPreferences

    private var isAdPlaying: Bool = false
    private var wasMutedByAd: Bool = false
    private var savedVolume: Int = 100
    private var savedMuted: Bool = false

    /// Skip Ad is retried while the ad is still showing: the command can fail (network, dropped
    /// session) or be ignored by the TV, and YouTube only allows skipping after ~5 seconds.
    /// 4 retries 2 s apart cover that window.
    private let skipRetryInterval: TimeInterval
    private static let maxSkipRetries = 4
    private var skipLoop: Task<Void, Never>?
    private var skipLoopID = 0
    /// Skip Ad commands sent so far (tests).
    private(set) var skipAttempts = 0

    public init(
        loungeClient: LoungeClient,
        preferences: AppPreferences = .shared,
        skipRetryInterval: TimeInterval = 2
    ) {
        self.loungeClient = loungeClient
        self.preferences = preferences
        self.skipRetryInterval = skipRetryInterval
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

    /// Skip the ad when the TV allows it (retrying until it's gone), otherwise mute it until it ends.
    ///
    /// Sending skipAd doesn't restore the volume. If the ad was muted, the sound comes back only once
    /// the TV confirms the ad is over (an ad-ended `onAdStateChange`, playback resuming or a new video).
    private func handleAdShowing(isSkipEnabled: Bool, source: String) async {
        if isSkipEnabled && preferences.skipAds {
            isAdPlaying = true
            startSkipping(reason: "\(source) reports the ad is skippable")
        } else if preferences.muteAds {
            await handleAdStarted()
        }
    }

    /// For ads detected from the timeline (no ad events from the TV): mute, and keep trying to skip
    /// until the ad is gone (it usually becomes skippable after ~5 seconds).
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
        startSkipping(reason: "ad detected from timeline")
    }

    /// Sends Skip Ad now, then again every `skipRetryInterval` while the ad is still showing, up to
    /// `maxSkipRetries` times. Duplicate ad events while it runs don't start a second loop.
    private func startSkipping(reason: String) {
        guard skipLoop == nil else { return }
        skipLoopID += 1
        let id = skipLoopID
        skipLoop = Task {
            await sendSkip(reason: reason)
            for retry in 1...Self.maxSkipRetries {
                try? await Task.sleep(nanoseconds: UInt64(skipRetryInterval * 1_000_000_000))
                guard !Task.isCancelled, isAdPlaying else { break }
                await sendSkip(reason: "ad still showing (retry \(retry)/\(Self.maxSkipRetries))")
            }
            if skipLoopID == id { skipLoop = nil }   // a newer loop may have replaced this one
        }
    }

    private func stopSkipping() {
        skipLoop?.cancel()
        skipLoop = nil
    }

    private func sendSkip(reason: String) async {
        skipAttempts += 1
        AppLog.info(Self.logCategory, "Trying skipAd (\(reason))")
        do {
            try await loungeClient.skipAd()
        } catch {
            AppLog.error(Self.logCategory, "skipAd failed: \(error.localizedDescription)")
        }
    }

    /// Whether HeyListen has muted the TV for an ad and not yet restored it (tests).
    var isMutedForAd: Bool { wasMutedByAd }

    /// Called when the player stops showing an ad (playback resumed, an ad-ended event or a new
    /// video). Stops skip retries and restores the sound if an ad muted it.
    public func handleAdNoLongerShowing() async {
        if wasMutedByAd {
            AppLog.info(Self.logCategory, "Ad no longer showing; restoring audio")
        }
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
        stopSkipping()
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
