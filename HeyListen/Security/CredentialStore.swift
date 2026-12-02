import Foundation

public struct LoungeCredentials: Codable, Equatable, Sendable {
    public let screenId: String
    public let loungeToken: String
    public let deviceName: String?
    public let deviceId: String

    public init(
        screenId: String,
        loungeToken: String,
        deviceName: String?,
        deviceId: String = LoungeCredentials.newDeviceId()
    ) {
        self.screenId = screenId
        self.loungeToken = loungeToken
        self.deviceName = deviceName
        self.deviceId = deviceId
    }

    /// A random id for this remote, sent to the TV as the device `id`.
    public static func newDeviceId() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    /// Credentials saved by older versions may lack `deviceId`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.screenId = try container.decode(String.self, forKey: .screenId)
        self.loungeToken = try container.decode(String.self, forKey: .loungeToken)
        self.deviceName = try container.decodeIfPresent(String.self, forKey: .deviceName)
        self.deviceId = try container.decodeIfPresent(String.self, forKey: .deviceId) ?? Self.newDeviceId()
    }
}

public enum CredentialStoreError: LocalizedError, Sendable {
    case encodingFailed
    case decodingFailed

    public var errorDescription: String? {
        switch self {
        case .encodingFailed: return "Failed to encode credentials"
        case .decodingFailed: return "Failed to decode credentials"
        }
    }
}

/// Persists the paired TV's Lounge credentials in the app's sandboxed UserDefaults.
///
/// The Lounge token comes from the TV's "Link with TV code" pairing and can always be re-obtained by
/// pairing again, so it is stored as a plain app preference rather than in the Keychain (which on
/// ad-hoc signed builds prompts for access on every rebuild).
public final class CredentialStore: @unchecked Sendable {
    public static let shared = CredentialStore()

    private let defaults: UserDefaults
    private let key: String
    private static let logCategory = "CredentialStore"

    public init(defaults: UserDefaults = .standard, key: String = "loungeCredentials") {
        self.defaults = defaults
        self.key = key
    }

    public func save(credentials: LoungeCredentials) throws {
        guard let encoded = try? JSONEncoder().encode(credentials) else {
            throw CredentialStoreError.encodingFailed
        }
        defaults.set(encoded, forKey: key)
        AppLog.info(Self.logCategory, "Saved credentials (screenId \(AppLog.tokenSummary(credentials.screenId)))")
    }

    public func load() throws -> LoungeCredentials? {
        guard let data = defaults.data(forKey: key) else {
            AppLog.info(Self.logCategory, "No saved credentials found")
            return nil
        }
        do {
            let credentials = try JSONDecoder().decode(LoungeCredentials.self, from: data)
            AppLog.info(Self.logCategory, "Loaded credentials (device=\(credentials.deviceName ?? "unknown"))")
            return credentials
        } catch {
            AppLog.error(Self.logCategory, "Failed to decode credentials: \(error.localizedDescription)")
            throw CredentialStoreError.decodingFailed
        }
    }

    public func delete() throws {
        defaults.removeObject(forKey: key)
        AppLog.info(Self.logCategory, "Deleted saved credentials")
    }
}
