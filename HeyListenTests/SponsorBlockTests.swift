import Testing
import Foundation
import CryptoKit
@testable import HeyListen

struct SponsorBlockTests {
    @Test func testHashPrefixComputation() {
        let videoId = "dQw4w9WgXcQ"
        let prefix = SponsorBlockService.hashPrefix(for: videoId)

        // Manually compute expected SHA-256
        let digest = SHA256.hash(data: Data(videoId.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        let expectedPrefix = String(hex.prefix(4))

        #expect(prefix.count == 4)
        #expect(prefix == expectedPrefix)
    }

    @Test func testSegmentProcessingAndFiltering() {
        let service = SponsorBlockService()

        let rawSegments: [RawSponsorBlockSegment] = [
            // Normal sponsor segment (10s to 30s) -> duration 20s
            RawSponsorBlockSegment(category: "sponsor", actionType: "skip", segment: [10.0, 30.0], UUID: "u1", locked: 1),
            // Short segment below minimum length (0.5s) -> should be filtered out
            RawSponsorBlockSegment(category: "sponsor", actionType: "skip", segment: [40.0, 40.5], UUID: "u2", locked: 1),
            // Non-skip actionType -> should be filtered out
            RawSponsorBlockSegment(category: "sponsor", actionType: "mute", segment: [50.0, 60.0], UUID: "u3", locked: 1),
            // Overlapping segment (25s to 35s) -> should merge with [10.0, 30.0] into [10.0, 35.0]
            RawSponsorBlockSegment(category: "sponsor", actionType: "skip", segment: [25.0, 35.0], UUID: "u4", locked: 1)
        ]

        let processed = service.processSegments(rawSegments, minimumSkipLength: 1.0)
        #expect(processed.count == 1)
        #expect(processed[0].start == 10.0)
        #expect(processed[0].end == 35.0)
    }

    @Test func testCombiningCloseSegments() {
        let service = SponsorBlockService()

        let rawSegments: [RawSponsorBlockSegment] = [
            // Segment 1: 10s to 20s
            RawSponsorBlockSegment(category: "sponsor", actionType: "skip", segment: [10.0, 20.0], UUID: "u1", locked: 1),
            // Segment 2: 20.5s to 30s (less than 1s after segment 1 ends)
            RawSponsorBlockSegment(category: "sponsor", actionType: "skip", segment: [20.5, 30.0], UUID: "u2", locked: 1)
        ]

        let processed = service.processSegments(rawSegments, minimumSkipLength: 1.0)
        #expect(processed.count == 1)
        #expect(processed[0].start == 10.0)
        #expect(processed[0].end == 30.0)
    }
}
