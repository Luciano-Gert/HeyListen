import Foundation
import CryptoKit

public actor SponsorBlockService {
    public static let shared = SponsorBlockService()
    private static let logCategory = "SponsorBlockService"
    private static let apiBase = "https://sponsor.ajay.app/api"

    private let gateway: NetworkGateway
    /// Every skip segment of a video, for all categories. Settings (categories, minimum length) are
    /// applied on each lookup, so changing them takes effect for videos that are already cached.
    private var cache: [String: [RawSponsorBlockSegment]] = [:]

    public init(gateway: NetworkGateway = .shared) {
        self.gateway = gateway
    }

    nonisolated public static func hashPrefix(for videoId: String) -> String {
        let digest = SHA256.hash(data: Data(videoId.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(4))
    }

    public func getSegments(
        for videoId: String,
        categories: Set<String>,
        minimumSkipLength: Double = 1.0
    ) async -> [SponsorSegment] {
        guard !videoId.isEmpty, !categories.isEmpty else {
            return []
        }

        let raw: [RawSponsorBlockSegment]
        if let cached = cache[videoId] {
            AppLog.debug(Self.logCategory, "SponsorBlock cache hit for \(videoId): \(cached.count) raw segment(s)")
            raw = cached
        } else {
            guard let fetched = await fetchSegments(for: videoId) else { return [] }   // not cached: retry next time
            cache[videoId] = fetched
            raw = fetched
        }

        let segments = Self.segments(from: raw, categories: categories, minimumSkipLength: minimumSkipLength)
        AppLog.info(Self.logCategory, "SponsorBlock: \(segments.count) segment(s) to skip for \(videoId)")
        return segments
    }

    /// Applies the user's categories and minimum length to a video's segments.
    nonisolated static func segments(
        from raw: [RawSponsorBlockSegment],
        categories: Set<String>,
        minimumSkipLength: Double
    ) -> [SponsorSegment] {
        let selected = raw.filter { $0.category.map(categories.contains) ?? false }
        return processSegments(selected, minimumSkipLength: minimumSkipLength)
    }

    /// Seeds the cache without a request (tests).
    func primeCache(_ raw: [RawSponsorBlockSegment], for videoId: String) {
        cache[videoId] = raw
    }

    /// All skip segments of a video, for every category. `[]` when it has none; `nil` when the
    /// lookup failed (so it isn't cached).
    private func fetchSegments(for videoId: String) async -> [RawSponsorBlockSegment]? {
        let prefix = Self.hashPrefix(for: videoId)
        guard var components = URLComponents(string: "\(Self.apiBase)/skipSegments/\(prefix)") else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "actionType", value: "skip"),
            URLQueryItem(name: "service", value: "youtube")
        ] + AppPreferences.availableCategories.map { URLQueryItem(name: "category", value: $0.id) }

        guard let url = components.url else {
            return nil
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await gateway.request(request)
            if response.statusCode == 404 {
                AppLog.info(Self.logCategory, "SponsorBlock: no segments for \(videoId) (prefix=\(prefix), HTTP 404)")
                return []
            }
            guard response.statusCode == 200 else {
                AppLog.warning(Self.logCategory, "SponsorBlock lookup returned HTTP \(response.statusCode) for \(videoId)")
                return nil
            }
            guard let items = try? JSONDecoder().decode([RawSponsorBlockItem].self, from: data) else {
                AppLog.warning(Self.logCategory, "SponsorBlock JSON decode failed for prefix=\(prefix)")
                return nil
            }
            let raw = items.first(where: { $0.videoID == videoId })?.segments ?? []
            AppLog.info(Self.logCategory, "SponsorBlock fetched \(raw.count) raw segment(s) for \(videoId)")
            return raw
        } catch {
            AppLog.warning(Self.logCategory, "Failed to fetch SponsorBlock segments: \(error.localizedDescription)")
            return nil
        }
    }

    nonisolated public static func processSegments(
        _ rawSegments: [RawSponsorBlockSegment],
        minimumSkipLength: Double
    ) -> [SponsorSegment] {
        var segments: [SponsorSegment] = []

        for raw in rawSegments {
            guard let pair = raw.segment, pair.count >= 2,
                  let cat = raw.category,
                  let action = raw.actionType, action == "skip" else {
                continue
            }
            let start = pair[0]
            let end = pair[1]
            let uuid = raw.UUID ?? UUID().uuidString
            if end > start {
                segments.append(SponsorSegment(start: start, end: end, category: cat, actionType: action, uuid: uuid))
            }
        }

        guard !segments.isEmpty else { return [] }

        segments.sort { $0.end < $1.end }
        for i in 0..<segments.count {
            for j in 0..<segments.count {
                if segments[j].start <= segments[i].end && segments[i].end <= segments[j].end {
                    segments[i].end = segments[j].end
                }
            }
        }

        segments.sort { $0.start < $1.start }
        for i in stride(from: segments.count - 1, through: 0, by: -1) {
            for j in stride(from: segments.count - 1, through: 0, by: -1) {
                if segments[j].start <= segments[i].start && segments[i].start <= segments[j].end {
                    segments[i].start = segments[j].start
                }
            }
        }

        var combined: [SponsorSegment] = []
        for segment in segments {
            if let last = combined.last {
                if segment.start - last.end < 1.0 {
                    var merged = combined.removeLast()
                    merged.end = max(merged.end, segment.end)
                    combined.append(merged)
                    continue
                }
            }
            if (segment.end - segment.start) > minimumSkipLength {
                combined.append(segment)
            }
        }

        return combined.filter { ($0.end - $0.start) > minimumSkipLength }
    }
}
