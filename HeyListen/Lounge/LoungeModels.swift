import Foundation

public enum PlaybackStatus: Int, Sendable, Codable {
    case unstarted = -1
    case ended = 0
    case playing = 1
    case paused = 2
    case buffering = 3
    case cued = 5
    case advertisement = 1081

    public var isPlaying: Bool {
        self == .playing
    }
}

public struct NowPlayingData: Sendable, Equatable {
    public let videoId: String
    public let listId: String
    public let currentTime: Double
    public let duration: Double
    public let state: PlaybackStatus

    public init(
        videoId: String,
        listId: String = "",
        currentTime: Double = 0,
        duration: Double = 0,
        state: PlaybackStatus = .unstarted
    ) {
        self.videoId = videoId
        self.listId = listId
        self.currentTime = currentTime
        self.duration = duration
        self.state = state
    }
}

public struct VolumeData: Sendable, Equatable {
    public let volume: Int
    public let muted: Bool

    public init(volume: Int, muted: Bool) {
        self.volume = volume
        self.muted = muted
    }
}

public struct AdStateData: Sendable, Equatable {
    public let adState: String
    public let currentTime: Double
    public let isSkipEnabled: Bool

    public init(adState: String, currentTime: Double, isSkipEnabled: Bool) {
        self.adState = adState
        self.currentTime = currentTime
        self.isSkipEnabled = isSkipEnabled
    }

    /// "0" (ad finished) or "1082" (ad skipped), reported once the video's own timeline resumes.
    public var isAdEnding: Bool {
        (adState == "0" || adState == "1082") && currentTime != 0
    }
}

public struct AdPlayingData: Sendable, Equatable {
    public let contentVideoId: String?
    public let isSkipEnabled: Bool

    public init(contentVideoId: String?, isSkipEnabled: Bool) {
        self.contentVideoId = contentVideoId
        self.isSkipEnabled = isSkipEnabled
    }
}

public enum LoungeEvent: Sendable, Equatable {
    case sessionID(String)
    case gSessionID(String)
    case nowPlaying(NowPlayingData)
    case stateChange(currentTime: Double, duration: Double, state: PlaybackStatus)
    case volumeChanged(VolumeData)
    case adStateChange(AdStateData)
    case adPlaying(AdPlayingData)
    case autoplayUpNext(videoId: String)
    case playbackSpeedChanged(Double)
    case loungeStatus(screenOnline: Bool, screenName: String?)
    case screenDisconnected(reason: String?)
    case noop
    case other(name: String)
}
