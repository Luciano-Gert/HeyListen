import Foundation
@testable import HeyListen

extension LoungeClient {
    /// A client with its own empty credential store. Tests run inside the real app, so a default
    /// client could otherwise see the user's real pairing and send commands to their TV.
    static func isolatedForTests() -> LoungeClient {
        let defaults = UserDefaults(suiteName: "com.luciano.HeyListen.tests.\(UUID().uuidString)")!
        return LoungeClient(credentialStore: CredentialStore(defaults: defaults))
    }
}
