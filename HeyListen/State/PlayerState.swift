import Foundation

@Observable
@MainActor
public final class PlayerState {
    public var isConnected: Bool = false
    public var screenOnline: Bool = false
    public var screenName: String = "Apple TV"

    public enum ConnectionState {
        case connected, connecting, disconnected
    }

    /// Derived connection state used by the UI status indicator.
    public var connectionState: ConnectionState {
        if screenOnline { return .connected }
        if isConnected  { return .connecting }
        return .disconnected
    }

    public var videoId: String = ""
    public var title: String = ""
    /// The videoId that `title` / `channelTitle` describe. Differs from `videoId` while a lookup is pending.
    public private(set) var metadataVideoId: String = ""
    private var pendingMetadata: (videoId: String, title: String, channelTitle: String)?
    public var channelTitle: String = ""
    public var currentTime: Double = 0.0
    public var duration: Double = 0.0
    public var playbackState: PlaybackStatus = .unstarted
    public var playbackSpeed: Double = 1.0

    public var volume: Int = 100
    public var isMuted: Bool = false

    /// Volumes recently sent from HeyListen. The TV echoes them back seconds later (often in a burst);
    /// those echoes are ignored so the slider doesn't jump back through old values.
    private var recentLocalVolumes: [(volume: Int, at: Date)] = []
    private var lastLocalVolumeChangeAt: Date?
    private var lastLocalMuteChangeAt: Date?
    private static let echoMemory: TimeInterval = 10
    private static let localChangeWindow: TimeInterval = 1.5

    public var isAdPlaying: Bool = false
    public var isAdSkippable: Bool = false

    public var sponsorSegments: [SponsorSegment] = []

    private var playbackTimer: Task<Void, Never>?
    private static let logCategory = "PlayerState"

    public init() {}

    public func updateFromLoungeEvent(_ event: LoungeEvent) {
        switch event {
        case .sessionID:
            self.isConnected = true

        case .nowPlaying(let data):
            self.isConnected = true
            self.screenOnline = true
            if !data.videoId.isEmpty && data.videoId != self.videoId {
                self.videoId = data.videoId
                if let pending = pendingMetadata, pending.videoId == data.videoId {
                    applyMetadata(pending.videoId, pending.title, pending.channelTitle)
                    pendingMetadata = nil
                } else if metadataVideoId != data.videoId {
                    // Started by the TV (autoplay / remote): don't keep showing the previous video's title.
                    self.title = ""
                    self.channelTitle = ""
                }
                self.currentTime = data.currentTime
                self.duration = data.duration
                self.playbackState = data.state
                self.isAdPlaying = (data.state == .advertisement)
            } else {
                if data.currentTime > 0 || data.state == .playing {
                    self.currentTime = data.currentTime
                }
                if data.duration > 0 { self.duration = data.duration }
                self.playbackState = data.state
                if data.state == .playing {
                    self.isAdPlaying = false
                }
            }
            managePlaybackTimer()

        case .stateChange(let curTime, let dur, let state):
            self.screenOnline = true
            self.currentTime = curTime
            if dur > 0 { self.duration = dur }
            self.playbackState = state
            if state == .playing {
                self.isAdPlaying = false
            } else if state == .advertisement {
                self.isAdPlaying = true
            }
            managePlaybackTimer()

        case .volumeChanged(let volData):
            applyRemoteVolume(volData.volume, muted: volData.muted, now: Date())

        case .adStateChange(let adData):
            let isEnding = (adData.adState == "0" || adData.adState == "1082") && adData.currentTime != 0.0
            self.isAdPlaying = !isEnding
            self.isAdSkippable = adData.isSkipEnabled

        case .adPlaying(let adData):
            self.isAdPlaying = true
            self.isAdSkippable = adData.isSkipEnabled

        case .playbackSpeedChanged(let speed):
            self.playbackSpeed = speed > 0 ? speed : 1.0

        case .loungeStatus(let online, let name):
            self.screenOnline = online
            if let name = name, !name.isEmpty {
                self.screenName = name
            }
            AppLog.info(Self.logCategory, "Updated loungeStatus: screenOnline=\(online) screenName=\(self.screenName)")

        case .screenDisconnected:
            self.isConnected = false
            self.screenOnline = false
            stopPlaybackTimer()

        default:
            break
        }
    }

    private func managePlaybackTimer() {
        if playbackState == .playing {
            startPlaybackTimer()
        } else {
            stopPlaybackTimer()
        }
    }

    private func startPlaybackTimer() {
        playbackTimer?.cancel()
        playbackTimer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self = self, !Task.isCancelled else { break }
                if self.playbackState == .playing {
                    let nextTime = self.currentTime + self.playbackSpeed
                    if self.duration > 0 && nextTime > self.duration {
                        self.currentTime = self.duration
                    } else {
                        self.currentTime = nextTime
                    }
                } else {
                    break
                }
            }
        }
    }

    private func stopPlaybackTimer() {
        playbackTimer?.cancel()
        playbackTimer = nil
    }

    /// Call when the user changes the volume in HeyListen.
    public func noteLocalVolume(_ volume: Int, now: Date = Date()) {
        self.volume = volume
        lastLocalVolumeChangeAt = now
        recentLocalVolumes.removeAll { now.timeIntervalSince($0.at) > Self.echoMemory }
        recentLocalVolumes.append((volume, now))
    }

    /// Call when the user toggles mute in HeyListen.
    public func noteLocalMute(_ muted: Bool, now: Date = Date()) {
        self.isMuted = muted
        lastLocalMuteChangeAt = now
    }

    func applyRemoteVolume(_ remoteVolume: Int, muted: Bool, now: Date) {
        recentLocalVolumes.removeAll { now.timeIntervalSince($0.at) > Self.echoMemory }
        let isEcho = recentLocalVolumes.contains { $0.volume == remoteVolume }
        let userIsAdjusting = lastLocalVolumeChangeAt.map { now.timeIntervalSince($0) < Self.localChangeWindow } ?? false
        if !isEcho && !userIsAdjusting {
            self.volume = remoteVolume
        }
        let userToggledMute = lastLocalMuteChangeAt.map { now.timeIntervalSince($0) < Self.localChangeWindow } ?? false
        if !userToggledMute {
            self.isMuted = muted
        }
    }

    /// Records the title/channel for a video. Applied now if it's the current video, otherwise as soon
    /// as the TV reports that video playing.
    public func setMetadata(for videoId: String, title: String, channelTitle: String) {
        guard !videoId.isEmpty else { return }
        if videoId == self.videoId {
            applyMetadata(videoId, title, channelTitle)
        } else {
            pendingMetadata = (videoId, title, channelTitle)
        }
    }

    private func applyMetadata(_ videoId: String, _ title: String, _ channelTitle: String) {
        self.metadataVideoId = videoId
        self.title = title
        self.channelTitle = channelTitle
    }

    public func reset() {
        metadataVideoId = ""
        pendingMetadata = nil
        stopPlaybackTimer()
        isConnected = false
        screenOnline = false
        videoId = ""
        title = ""
        channelTitle = ""
        currentTime = 0.0
        duration = 0.0
        playbackState = .unstarted
        playbackSpeed = 1.0
        sponsorSegments = []
        isAdPlaying = false
        isAdSkippable = false
    }
}
