import Foundation
import os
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

    private static let logger = Logger(subsystem: "com.luciano.HeyListen", category: "NetworkGateway")
    private static let allowedRootHosts = ["youtube.com", "sponsor.ajay.app", "i.ytimg.com"]
    public static let defaultMaxResponseSize = 10 * 1024 * 1024 // 10 MB

    private var session: URLSession!
    private var streamingSession: URLSession!
    private let imageCache = NSCache<NSURL, NSImage>()

    public init(maxResponseSize: Int = defaultMaxResponseSize) {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 15.0
        config.timeoutIntervalForResource = 60.0

        let streamConfig = URLSessionConfiguration.ephemeral
        streamConfig.urlCache = nil
        streamConfig.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        streamConfig.httpCookieStorage = nil
        streamConfig.httpShouldSetCookies = false
        streamConfig.timeoutIntervalForRequest = 180.0
        streamConfig.timeoutIntervalForResource = 86400.0

        super.init()
        self.session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.streamingSession = URLSession(configuration: streamConfig, delegate: self, delegateQueue: nil)
        self.imageCache.countLimit = 100
        self.imageCache.totalCostLimit = 50 * 1024 * 1024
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
            Self.logger.warning("Rejected HTTP redirection to non-allowlisted destination")
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }

    public func request(
        _ request: URLRequest,
        maxResponseSize: Int = defaultMaxResponseSize
    ) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else {
            throw NetworkGatewayError.invalidURL
        }
        switch Self.validate(url: url) {
        case .success:
            break
        case .failure(let error):
            throw error
        }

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
        guard let url = request.url else {
            throw NetworkGatewayError.invalidURL
        }
        switch Self.validate(url: url) {
        case .success:
            break
        case .failure(let error):
            throw error
        }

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
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        do {
            let (data, response) = try await request(req, maxResponseSize: 5 * 1024 * 1024)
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
