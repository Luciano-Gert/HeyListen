import Foundation

public struct SearchResult: Identifiable, Equatable, Sendable {
    public var id: String { videoId }
    public let videoId: String
    public let title: String
    public let channelTitle: String
    public let durationText: String
    public let thumbnailURL: URL?

    public init(
        videoId: String,
        title: String,
        channelTitle: String,
        durationText: String,
        thumbnailURL: URL?
    ) {
        self.videoId = videoId
        self.title = title
        self.channelTitle = channelTitle
        self.durationText = durationText
        self.thumbnailURL = thumbnailURL
    }
}
