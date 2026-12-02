import Testing
import Foundation
@testable import HeyListen

private final class SafeBox<T>: @unchecked Sendable {
    private var value: T
    private let lock = NSLock()

    init(_ initial: T) {
        self.value = initial
    }

    func set(_ newValue: T) {
        lock.lock()
        defer { lock.unlock() }
        value = newValue
    }

    func get() -> T {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

extension Result where Failure: Equatable {
    var error: Failure? {
        switch self {
        case .failure(let err): return err
        case .success: return nil
        }
    }

    var isSuccess: Bool {
        switch self {
        case .success: return true
        case .failure: return false
        }
    }
}

struct NetworkGatewayTests {
    @Test func testSchemeValidation() {
        let httpURL = URL(string: "http://youtube.com/api/lounge")!
        #expect(NetworkGateway.validate(url: httpURL).error == .disallowedScheme)

        let ftpURL = URL(string: "ftp://youtube.com")!
        #expect(NetworkGateway.validate(url: ftpURL).error == .disallowedScheme)
    }

    @Test func testHostAllowlistAndLookalikes() {
        // Lookalikes must be rejected
        let evil1 = URL(string: "https://evilyoutube.com")!
        #expect(NetworkGateway.validate(url: evil1).error == .disallowedHost)

        let evil2 = URL(string: "https://youtube.com.evil.com")!
        #expect(NetworkGateway.validate(url: evil2).error == .disallowedHost)

        let evil3 = URL(string: "https://not-sponsor.ajay.app")!
        #expect(NetworkGateway.validate(url: evil3).error == .disallowedHost)

        let evil4 = URL(string: "https://fakei.ytimg.com")!
        #expect(NetworkGateway.validate(url: evil4).error == .disallowedHost)

        // Legitimate hosts must be accepted
        let valid1 = URL(string: "https://youtube.com/api/lounge")!
        #expect(NetworkGateway.validate(url: valid1).isSuccess)

        let valid2 = URL(string: "https://www.youtube.com/results?search_query=swift")!
        #expect(NetworkGateway.validate(url: valid2).isSuccess)

        let valid3 = URL(string: "https://m.youtube.com")!
        #expect(NetworkGateway.validate(url: valid3).isSuccess)

        let valid4 = URL(string: "https://sponsor.ajay.app/api/skipSegments/abcd")!
        #expect(NetworkGateway.validate(url: valid4).isSuccess)

        let valid5 = URL(string: "https://i.ytimg.com/vi/12345/default.jpg")!
        #expect(NetworkGateway.validate(url: valid5).isSuccess)
    }

    @Test func testUserInfoRejection() {
        let userinfoURL = URL(string: "https://user:pass@youtube.com/api")!
        #expect(NetworkGateway.validate(url: userinfoURL).error == .disallowedUserInfo)
    }

    @Test func testPortRestrictions() {
        let portURL = URL(string: "https://youtube.com:8443/api")!
        #expect(NetworkGateway.validate(url: portURL).error == .disallowedPort)

        let standardPortURL = URL(string: "https://youtube.com:443/api")!
        #expect(NetworkGateway.validate(url: standardPortURL).isSuccess)
    }

    @Test func testRedirectValidation() {
        let gateway = NetworkGateway()
        let session = URLSession(configuration: .ephemeral)
        let originalRequest = URLRequest(url: URL(string: "https://youtube.com/api")!)
        let response = HTTPURLResponse(url: originalRequest.url!, statusCode: 302, httpVersion: nil, headerFields: nil)!

        // Disallowed redirect target
        let disallowedReq = URLRequest(url: URL(string: "https://malicious.com")!)
        let captureBox = SafeBox<URLRequest?>(disallowedReq)
        gateway.urlSession(session, task: session.dataTask(with: originalRequest), willPerformHTTPRedirection: response, newRequest: disallowedReq) { req in
            captureBox.set(req)
        }
        #expect(captureBox.get() == nil)

        // Allowed redirect target
        let allowedReq = URLRequest(url: URL(string: "https://www.youtube.com/api")!)
        gateway.urlSession(session, task: session.dataTask(with: originalRequest), willPerformHTTPRedirection: response, newRequest: allowedReq) { req in
            captureBox.set(req)
        }
        #expect(captureBox.get() != nil)
    }
}

struct FormEncodingTests {
    @Test func encodesReservedCharactersAndSortsKeys() {
        let body = URLRequest.formEncode(["name": "Luciano’s Mac & TV", "a": "1+1=2"])
        #expect(body == "a=1%2B1%3D2&name=Luciano%E2%80%99s%20Mac%20%26%20TV")
    }

    @Test func formPostSetsMethodHeaderAndBody() throws {
        let url = try #require(URL(string: "https://www.youtube.com/api/lounge/pairing/get_screen"))
        let request = URLRequest.formPost(url, ["pairing_code": "123456789012"])
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        #expect(request.httpBody == Data("pairing_code=123456789012".utf8))
    }
}
