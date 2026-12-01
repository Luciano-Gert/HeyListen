import Foundation

public struct QueueItem: Identifiable, Equatable, Sendable, Codable {
    public let id: UUID
    public let videoId: String
    public let title: String
    public let channelTitle: String
    public let durationText: String
    public let thumbnailURL: URL?

    public init(
        id: UUID = UUID(),
        videoId: String,
        title: String,
        channelTitle: String,
        durationText: String = "",
        thumbnailURL: URL? = nil
    ) {
        self.id = id
        self.videoId = videoId
        self.title = title
        self.channelTitle = channelTitle
        self.durationText = durationText
        self.thumbnailURL = thumbnailURL
    }
}
