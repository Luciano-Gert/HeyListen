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

        let processed = SponsorBlockService.processSegments(rawSegments, minimumSkipLength: 1.0)
        #expect(processed.count == 1)
        #expect(processed[0].start == 10.0)
        #expect(processed[0].end == 35.0)
    }

    @Test func testCombiningCloseSegments() {

        let rawSegments: [RawSponsorBlockSegment] = [
            // Segment 1: 10s to 20s
            RawSponsorBlockSegment(category: "sponsor", actionType: "skip", segment: [10.0, 20.0], UUID: "u1", locked: 1),
            // Segment 2: 20.5s to 30s (less than 1s after segment 1 ends)
            RawSponsorBlockSegment(category: "sponsor", actionType: "skip", segment: [20.5, 30.0], UUID: "u2", locked: 1)
        ]

        let processed = SponsorBlockService.processSegments(rawSegments, minimumSkipLength: 1.0)
        #expect(processed.count == 1)
        #expect(processed[0].start == 10.0)
        #expect(processed[0].end == 30.0)
    }
}

/// Changing SponsorBlock settings must apply to videos that were already looked up.
struct SponsorBlockSettingsCacheTests {
    private static let raw = [
        RawSponsorBlockSegment(category: "sponsor", actionType: "skip", segment: [10, 40], UUID: "s", locked: 0),
        RawSponsorBlockSegment(category: "filler", actionType: "skip", segment: [100, 103], UUID: "f", locked: 0)
    ]

    @Test func categoriesAreAppliedOnEveryLookup() async {
        let service = SponsorBlockService()
        await service.primeCache(Self.raw, for: "vid")

        let sponsorOnly = await service.getSegments(for: "vid", categories: ["sponsor"], minimumSkipLength: 1)
        #expect(sponsorOnly.map(\.uuid) == ["s"])

        // User enables "Filler" afterwards: the cached video now skips it too.
        let withFiller = await service.getSegments(for: "vid", categories: ["sponsor", "filler"], minimumSkipLength: 1)
        #expect(withFiller.map(\.uuid) == ["s", "f"])
    }

    @Test func minimumLengthIsAppliedOnEveryLookup() async {
        let service = SponsorBlockService()
        await service.primeCache(Self.raw, for: "vid")
        let all = await service.getSegments(for: "vid", categories: ["sponsor", "filler"], minimumSkipLength: 1)
        #expect(all.count == 2)
        let longOnly = await service.getSegments(for: "vid", categories: ["sponsor", "filler"], minimumSkipLength: 5)
        #expect(longOnly.map(\.uuid) == ["s"])
    }
}
