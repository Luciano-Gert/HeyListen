import Foundation

public enum PairingError: LocalizedError, Sendable {
    case invalidPairingCode
    case screenNotFound
    case networkFailure(underlying: String)
    case serverRejected(statusCode: Int)

    public var errorDescription: String? {
        switch self {
        case .invalidPairingCode:
            return "Invalid pairing code. Please enter the digits shown on your TV."
        case .screenNotFound:
            return "No screen found for this pairing code. Please verify the code on your TV."
        case .networkFailure(let msg):
            return "Pairing network request failed: \(msg)"
        case .serverRejected(let code):
            return "YouTube server rejected pairing (HTTP \(code))."
        }
    }
}

public final class PairingService: Sendable {
    public static let shared = PairingService()
    private static let logCategory = "PairingService"
    private static let loungeApiBase = "https://www.youtube.com/api/lounge"

    private let gateway: NetworkGateway
    private let credentialStore: CredentialStore

    public init(
        gateway: NetworkGateway = .shared,
        credentialStore: CredentialStore = .shared
    ) {
        self.gateway = gateway
        self.credentialStore = credentialStore
    }

    public static func normalizeCode(_ rawCode: String) -> String {
        return rawCode.filter(\.isNumber)
    }

    public func pairWithCode(_ rawCode: String) async throws -> LoungeCredentials {
        let normalizedCode = Self.normalizeCode(rawCode)
        guard !normalizedCode.isEmpty else {
            AppLog.warning(Self.logCategory, "Rejected empty pairing code")
            throw PairingError.invalidPairingCode
        }

        guard let url = URL(string: "\(Self.loungeApiBase)/pairing/get_screen") else {
            throw PairingError.invalidPairingCode
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let bodyString = "pairing_code=\(normalizedCode)"
        request.httpBody = bodyString.data(using: .utf8)

        AppLog.info(Self.logCategory, "Submitting pairing code (digits=\(normalizedCode.count)) to /pairing/get_screen")

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await gateway.request(request)
        } catch {
            AppLog.error(Self.logCategory, "Pairing request failed: \(error.localizedDescription)")
            throw PairingError.networkFailure(underlying: error.localizedDescription)
        }

        guard response.statusCode == 200 else {
            AppLog.error(Self.logCategory, "Pairing endpoint returned HTTP \(response.statusCode)")
            throw PairingError.serverRejected(statusCode: response.statusCode)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let screenDict = json["screen"] as? [String: Any],
              let screenId = screenDict["screenId"] as? String,
              let loungeToken = screenDict["loungeToken"] as? String else {
            AppLog.error(Self.logCategory, "Pairing HTTP 200 response missing required screen fields")
            throw PairingError.screenNotFound
        }

        let deviceName = screenDict["name"] as? String
        let existing = try? credentialStore.load()
        let stableDeviceId = (existing?.screenId == screenId && !(existing?.deviceId.isEmpty ?? true))
            ? existing!.deviceId
            : UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()

        let credentials = LoungeCredentials(
            screenId: screenId,
            loungeToken: loungeToken,
            deviceName: deviceName,
            deviceId: stableDeviceId
        )

        try credentialStore.save(credentials: credentials)
        AppLog.info(Self.logCategory, "Pairing successful: screenName=\(deviceName ?? "unknown"), screenId=\(AppLog.tokenSummary(screenId)), token=\(AppLog.tokenSummary(loungeToken))")
        return credentials
    }

    public func refreshLoungeToken(screenId: String) async throws -> LoungeCredentials {
        guard let url = URL(string: "\(Self.loungeApiBase)/pairing/get_lounge_token_batch") else {
            throw PairingError.invalidPairingCode
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let bodyString = "screen_ids=\(screenId)"
        request.httpBody = bodyString.data(using: .utf8)

        AppLog.info(Self.logCategory, "Refreshing lounge token via /pairing/get_lounge_token_batch")
        let (data, response) = try await gateway.request(request)
        guard response.statusCode == 200 else {
            AppLog.error(Self.logCategory, "Token refresh returned HTTP \(response.statusCode)")
            throw PairingError.serverRejected(statusCode: response.statusCode)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let screens = json["screens"] as? [[String: Any]],
              let firstScreen = screens.first,
              let newScreenId = firstScreen["screenId"] as? String,
              let newLoungeToken = firstScreen["loungeToken"] as? String else {
            AppLog.error(Self.logCategory, "Token refresh HTTP 200 missing screens payload")
            throw PairingError.screenNotFound
        }

        let existing = try? credentialStore.load()
        let stableDeviceId = existing?.deviceId ?? UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let updated = LoungeCredentials(
            screenId: newScreenId,
            loungeToken: newLoungeToken,
            deviceName: existing?.deviceName,
            deviceId: stableDeviceId
        )
        try credentialStore.save(credentials: updated)
        AppLog.info(Self.logCategory, "Refreshed lounge token successfully (token=\(AppLog.tokenSummary(newLoungeToken)))")
        return updated
    }
}
