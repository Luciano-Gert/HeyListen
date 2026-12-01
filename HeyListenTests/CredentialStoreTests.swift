import Testing
import Foundation
@testable import HeyListen

struct CredentialStoreTests {
    @Test func testSaveLoadDeleteRoundTrip() throws {
        let suite = "com.luciano.HeyListen.unitTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = CredentialStore(defaults: defaults)

        #expect(try store.load() == nil)

        let creds = LoungeCredentials(
            screenId: "test-screen-99",
            loungeToken: "test-token-xyz",
            deviceName: "Living Room Apple TV",
            deviceId: "custom-stable-device-id"
        )
        try store.save(credentials: creds)
        #expect(try store.load() == creds)

        let updated = LoungeCredentials(
            screenId: "test-screen-99",
            loungeToken: "new-token-abc",
            deviceName: "Living Room Apple TV",
            deviceId: "custom-stable-device-id"
        )
        try store.save(credentials: updated)
        #expect(try store.load()?.loungeToken == "new-token-abc")
        #expect(try store.load()?.deviceId == "custom-stable-device-id")

        try store.delete()
        #expect(try store.load() == nil)
    }
}
