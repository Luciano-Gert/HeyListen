import Foundation

public struct SponsorSegment: Sendable, Equatable, Identifiable {
    public var id: String { uuid }
    public var start: Double
    public var end: Double
    public let category: String
    public let actionType: String
    public let uuid: String

    public init(start: Double, end: Double, category: String, actionType: String = "skip", uuid: String = UUID().uuidString) {
        self.start = start
        self.end = end
        self.category = category
        self.actionType = actionType
        self.uuid = uuid
    }
}

public struct RawSponsorBlockItem: Codable, Sendable {
    public let videoID: String?
    public let segments: [RawSponsorBlockSegment]?
}

public struct RawSponsorBlockSegment: Codable, Sendable {
    public let category: String?
    public let actionType: String?
    public let segment: [Double]?
    public let UUID: String?
    public let locked: Int?
}
