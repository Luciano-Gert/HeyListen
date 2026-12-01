import Foundation
import os

@Observable
@MainActor
public final class SearchService {
    public var query: String = "" {
        didSet {
            if suppressSearch { return }
            scheduleSearch(for: query)
        }
    }
    private var suppressSearch = false

    /// Sets a query and results without searching (README screenshots).
    func setPreviewState(query: String, results: [SearchResult]) {
        suppressSearch = true
        self.query = query
        suppressSearch = false
        self.results = results
        self.lastCompletedQuery = query
    }
    public var results: [SearchResult] = []
    public var isLoading: Bool = false
    public var errorMessage: String?

    private var activeSearchTask: Task<Void, Never>?
    /// Incremented for every new search; responses from older searches are ignored.
    private var generation = 0
    private var lastCompletedQuery: String?
    private let gateway: NetworkGateway
    private static let logger = Logger(subsystem: "com.luciano.HeyListen", category: "SearchService")
    private static let logCategory = "SearchService"

    public init(gateway: NetworkGateway = .shared) {
        self.gateway = gateway
    }

    /// Run the current query right away (Return key), skipping the debounce.
    public func searchNow() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return }
        // Don't redo a search that already succeeded and is on screen.
        if trimmed == lastCompletedQuery, !results.isEmpty, errorMessage == nil, !isLoading { return }
        startSearch(trimmed, debounce: false)
    }

    private func scheduleSearch(for text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            activeSearchTask?.cancel()
            generation += 1
            results = []
            isLoading = false
            errorMessage = nil
            lastCompletedQuery = nil
            return
        }
        // Text didn't meaningfully change (e.g. Return re-commits the same value): keep what's there.
        if trimmed == lastCompletedQuery, errorMessage == nil, !results.isEmpty {
            // Back to the query whose results are on screen: drop any newer in-flight search.
            activeSearchTask?.cancel()
            generation += 1
            isLoading = false
            return
        }
        startSearch(trimmed, debounce: true)
    }

    private func startSearch(_ trimmed: String, debounce: Bool) {
        activeSearchTask?.cancel()
        generation += 1
        let myGeneration = generation
        // Show the "Searching…" state immediately so the area never looks empty.
        isLoading = true
        errorMessage = nil

        activeSearchTask = Task { [weak self] in
            if debounce {
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
            guard let self, !Task.isCancelled, self.generation == myGeneration else { return }

            let started = Date()
            var outcome: Result<[SearchResult], Error> = .success([])
            for attempt in 1...2 {
                outcome = await self.performSearch(trimmed)
                guard !Task.isCancelled, self.generation == myGeneration else { return }
                if case .success(let items) = outcome, !items.isEmpty { break }
                if attempt == 1 {
                    AppLog.warning(Self.logCategory, "Search attempt 1 returned no results/failed (len=\(trimmed.count)); retrying")
                }
            }
            guard !Task.isCancelled, self.generation == myGeneration else { return }

            let ms = Int(Date().timeIntervalSince(started) * 1000)
            switch outcome {
            case .success(let items):
                self.results = items
                self.errorMessage = nil
                self.lastCompletedQuery = trimmed
                AppLog.info(Self.logCategory, "Search finished: \(items.count) result(s) in \(ms)ms")
            case .failure(let error):
                self.errorMessage = error.localizedDescription
                self.lastCompletedQuery = nil
                AppLog.error(Self.logCategory, "Search failed after \(ms)ms: \(error.localizedDescription)")
            }
            self.isLoading = false
        }
    }

    private enum SearchError: LocalizedError {
        case badStatus(Int)
        var errorDescription: String? {
            switch self {
            case .badStatus(let code): return "YouTube search failed (HTTP \(code)). Press Return to retry."
            }
        }
    }

    private func performSearch(_ trimmed: String) async -> Result<[SearchResult], Error> {
        // Direct YouTube URL or 11-char video ID
        if let videoId = extractVideoId(from: trimmed), let single = await fetchOEmbed(for: videoId) {
            return .success([single])
        }
        return await executeHTMLSearch(query: trimmed)
    }

    private func executeHTMLSearch(query: String) async -> Result<[SearchResult], Error> {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://www.youtube.com/results?search_query=\(encoded)") else {
            return .success([])
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 8
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await gateway.request(request)
            guard response.statusCode == 200 else {
                return .failure(SearchError.badStatus(response.statusCode))
            }
            let html = String(decoding: data, as: UTF8.self)
            return .success(SearchResultParser.parse(html: html))
        } catch {
            return .failure(error)
        }
    }

    private func extractVideoId(from input: String) -> String? {
        let pattern = #"(?:https?:\/\/)?(?:www\.|m\.)?(?:youtube\.com\/(?:watch\?v=|shorts\/)|youtu\.be\/)([\w-]{11})"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
            let range = NSRange(input.startIndex..<input.endIndex, in: input)
            if let match = regex.firstMatch(in: input, options: [], range: range),
               let vidRange = Range(match.range(at: 1), in: input) {
                return String(input[vidRange])
            }
        }

        // Or direct 11-character video ID
        let vidIdRegex = #"^[\w-]{11}$"#
        if input.range(of: vidIdRegex, options: .regularExpression) != nil {
            return input
        }

        return nil
    }

    func fetchOEmbed(for videoId: String) async -> SearchResult? {
        let videoURL = "https://www.youtube.com/watch?v=\(videoId)"
        guard let encodedURL = videoURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://www.youtube.com/oembed?url=\(encodedURL)&format=json") else {
            return nil
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"

        do {
            let (data, response) = try await gateway.request(request)
            guard response.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return nil
            }

            let title = json["title"] as? String ?? "YouTube Video"
            let author = json["author_name"] as? String ?? ""
            let thumbStr = json["thumbnail_url"] as? String
            let thumbURL = thumbStr != nil ? URL(string: thumbStr!) : nil

            return SearchResult(
                videoId: videoId,
                title: title,
                channelTitle: author,
                durationText: "",
                thumbnailURL: thumbURL
            )
        } catch {
            return nil
        }
    }
}
