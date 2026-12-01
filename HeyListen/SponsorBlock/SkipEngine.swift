import Foundation

@MainActor
public final class SkipEngine {
    private static let logCategory = "SkipEngine"

    private var currentVideoId: String = ""
    private var segments: [SponsorSegment] = []
    private var skippedUUIDs: Set<String> = []
    private var lastObservedPosition: Double = 0.0
    private var scheduledSkipTask: Task<Void, Never>?

    public var onPerformSeek: (@Sendable (Double) async -> Void)?

    public init() {}

    public func setSegments(_ newSegments: [SponsorSegment], for videoId: String) {
        if currentVideoId != videoId {
            currentVideoId = videoId
            skippedUUIDs.removeAll()
            lastObservedPosition = 0.0
            scheduledSkipTask?.cancel()
            scheduledSkipTask = nil
        }
        segments = newSegments.sorted { $0.start < $1.start }
        AppLog.info(Self.logCategory, "Loaded \(segments.count) skip segment(s) for videoId=\(videoId)")
    }

    public func scheduleNextSkip(
        currentTime: Double,
        duration: Double,
        isPlaying: Bool,
        offset: Double,
        playbackSpeed: Double = 1.0
    ) {
        scheduledSkipTask?.cancel()
        scheduledSkipTask = nil

        guard isPlaying, !segments.isEmpty else { return }

        var targetSegment: SponsorSegment?
        var startNextSegment: Double = 0.0

        for segment in segments {
            if skippedUUIDs.contains(segment.uuid) { continue }

            let isWithinRange = (segment.start <= currentTime && currentTime < segment.end)
            let isBeyond = (segment.start > currentTime)

            if isWithinRange || isBeyond {
                targetSegment = segment
                startNextSegment = isWithinRange ? currentTime : segment.start
                break
            }
        }

        guard let nextSeg = targetSegment else { return }

        let speed = playbackSpeed > 0 ? playbackSpeed : 1.0
        let timeToNext = max(0.0, ((startNextSegment - currentTime) / speed) - offset)
        let destination = min(max(0.0, nextSeg.end + offset), duration > 0 ? duration : Double.greatestFiniteMagnitude)

        AppLog.debug(Self.logCategory, "Scheduled skip for segment [\(String(format: "%.1f", nextSeg.start))–\(String(format: "%.1f", nextSeg.end))] in \(String(format: "%.1f", timeToNext))s -> \(String(format: "%.1f", destination))s")

        scheduledSkipTask = Task { [weak self] in
            if timeToNext > 0 {
                let nanoseconds = UInt64(timeToNext * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanoseconds)
            }
            guard let self = self, !Task.isCancelled else { return }

            if !self.skippedUUIDs.contains(nextSeg.uuid) {
                self.skippedUUIDs.insert(nextSeg.uuid)
                AppLog.info(Self.logCategory, "Executing scheduled SponsorBlock skip to \(String(format: "%.1f", destination))s (category=\(nextSeg.category))")
                if let performSeek = self.onPerformSeek {
                    await performSeek(destination)
                }
            }
        }
    }

    public func evaluatePlayback(
        currentTime: Double,
        duration: Double,
        isPlaying: Bool,
        offset: Double
    ) {
        guard isPlaying else {
            lastObservedPosition = currentTime
            scheduledSkipTask?.cancel()
            scheduledSkipTask = nil
            return
        }

        let previousPosition = lastObservedPosition
        lastObservedPosition = currentTime

        for segment in segments {
            if currentTime < (segment.start - 2.0) && skippedUUIDs.contains(segment.uuid) {
                skippedUUIDs.remove(segment.uuid)
            }
        }

        var targetSeek: Double?
        for segment in segments {
            let isInSegment = (currentTime >= segment.start && currentTime < segment.end)
            let justCrossedStart = (previousPosition < segment.start && currentTime >= segment.start)

            if (isInSegment || justCrossedStart) && !skippedUUIDs.contains(segment.uuid) {
                skippedUUIDs.insert(segment.uuid)
                let destination = min(max(0, segment.end + offset), duration > 0 ? duration : Double.greatestFiniteMagnitude)
                targetSeek = destination
                AppLog.info(Self.logCategory, "Triggering immediate SponsorBlock skip to \(String(format: "%.1f", destination))s (category=\(segment.category))")
                break
            }
        }

        if let seekDestination = targetSeek {
            scheduledSkipTask?.cancel()
            scheduledSkipTask = nil
            if let performSeek = onPerformSeek {
                Task {
                    await performSeek(seekDestination)
                }
            }
        }
    }

    public func reset() {
        scheduledSkipTask?.cancel()
        scheduledSkipTask = nil
        currentVideoId = ""
        segments.removeAll()
        skippedUUIDs.removeAll()
        lastObservedPosition = 0.0
    }
}
