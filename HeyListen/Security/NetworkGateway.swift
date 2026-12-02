import Foundation
import AppKit

public enum NetworkGatewayError: LocalizedError, Equatable, Sendable {
    case invalidURL
    case disallowedScheme
    case disallowedHost
    case disallowedUserInfo
    case disallowedPort
    case responseTooLarge
    case invalidResponse
    case httpError(statusCode: Int)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid URL"
        case .disallowedScheme:
            return "Disallowed URL scheme (HTTPS required)"
        case .disallowedHost:
            return "Disallowed URL host"
        case .disallowedUserInfo:
            return "Disallowed userinfo in URL"
        case .disallowedPort:
            return "Disallowed port in URL (port 443 required)"
        case .responseTooLarge:
            return "Network response exceeded maximum allowed size"
        case .invalidResponse:
            return "Invalid HTTP response"
        case .httpError(let code):
            return "HTTP error: \(code)"
        }
    }
}

public final class NetworkGateway: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    public static let shared = NetworkGateway()

    private static let allowedRootHosts = ["youtube.com", "sponsor.ajay.app", "i.ytimg.com"]
    public static let defaultMaxResponseSize = 10 * 1024 * 1024 // 10 MB

    private var session: URLSession!
    private var streamingSession: URLSession!
    private let imageCache = NSCache<NSURL, NSImage>()

    public init(maxResponseSize: Int = defaultMaxResponseSize) {
        super.init()
        self.session = makeSession(requestTimeout: 15, resourceTimeout: 60)
        // The Lounge long-poll stays open for minutes at a time.
        self.streamingSession = makeSession(requestTimeout: 180, resourceTimeout: 86_400)
        self.imageCache.countLimit = 100
        self.imageCache.totalCostLimit = 50 * 1024 * 1024
    }

    /// Ephemeral, cookie-less and cache-less: nothing is persisted between requests.
    private func makeSession(requestTimeout: TimeInterval, resourceTimeout: TimeInterval) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = requestTimeout
        config.timeoutIntervalForResource = resourceTimeout
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    public static func validate(url: URL) -> Result<Void, NetworkGatewayError> {
        guard let scheme = url.scheme?.lowercased() else {
            return .failure(.invalidURL)
        }
        guard scheme == "https" else {
            return .failure(.disallowedScheme)
        }
        if url.user != nil || url.password != nil {
            return .failure(.disallowedUserInfo)
        }
        if let port = url.port, port != 443 {
            return .failure(.disallowedPort)
        }
        guard let host = url.host?.lowercased(), !host.isEmpty else {
            return .failure(.invalidURL)
        }
        let isAllowed = allowedRootHosts.contains { root in
            host == root || host.hasSuffix("." + root)
        }
        guard isAllowed else {
            return .failure(.disallowedHost)
        }
        return .success(())
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let newURL = request.url,
              case .success = Self.validate(url: newURL) else {
            AppLog.warning("NetworkGateway", "Rejected HTTP redirection to non-allowlisted destination")
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }

    private static func ensureAllowed(_ request: URLRequest) throws {
        guard let url = request.url else {
            throw NetworkGatewayError.invalidURL
        }
        try validate(url: url).get()
    }

    public func request(
        _ request: URLRequest,
        maxResponseSize: Int = defaultMaxResponseSize
    ) async throws -> (Data, HTTPURLResponse) {
        try Self.ensureAllowed(request)
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkGatewayError.invalidResponse
        }
        guard data.count <= maxResponseSize else {
            throw NetworkGatewayError.responseTooLarge
        }
        return (data, httpResponse)
    }

    public func bytes(
        for request: URLRequest
    ) async throws -> (URLSession.AsyncBytes, HTTPURLResponse) {
        try Self.ensureAllowed(request)
        let (asyncBytes, response) = try await streamingSession.bytes(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkGatewayError.invalidResponse
        }
        return (asyncBytes, httpResponse)
    }

    /// Puts an image in the cache so `loadImage` returns it without a request (README screenshots).
    func primeImageCache(_ image: NSImage, for url: URL) {
        imageCache.setObject(image, forKey: url as NSURL)
    }

    public func loadImage(from url: URL) async -> NSImage? {
        if let cached = imageCache.object(forKey: url as NSURL) {
            return cached
        }
        do {
            let (data, response) = try await request(URLRequest(url: url), maxResponseSize: 5 * 1024 * 1024)
            guard response.statusCode == 200, let image = NSImage(data: data) else {
                return nil
            }
            imageCache.setObject(image, forKey: url as NSURL, cost: data.count)
            return image
        } catch {
            return nil
        }
    }
}

extension URLRequest {
    /// A POST request with an `application/x-www-form-urlencoded` body.
    static func formPost(_ url: URL, _ params: [String: String]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(formEncode(params).utf8)
        return request
    }

    /// Form-encodes key/value pairs (sorted, so request bodies are deterministic). Everything except
    /// RFC 3986 unreserved characters is percent-encoded, including `&`, `=` and `+`.
    static func formEncode(_ params: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        func encode(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s }
        return params
            .sorted { $0.key < $1.key }
            .map { "\(encode($0.key))=\(encode($0.value))" }
            .joined(separator: "&")
    }
}
