import Foundation
import Network
import AppKit

public actor LoungeClient {
    private static let logCategory = "LoungeClient"
    private static let apiBase = "https://www.youtube.com/api/lounge"
    private static let clientApp = "ytios-phone-20.15.1"

    private let gateway: NetworkGateway
    private let credentialStore: CredentialStore
    private let pairingService: PairingService

    private var sid: String = ""
    private var gsessionid: String = ""
    private var aid: Int = 0
    private var rid: Int = 1
    private var ofs: Int = 0

    private var lastKnownVolume: Int = 100
    private var currentCredentials: LoungeCredentials?
    private var isConnecting: Bool = false
    private var isConnected: Bool = false
    private var pollingTask: Task<Void, Never>?
    private var activeStreamTask: Task<Void, Error>?
    private var watchdogTask: Task<Void, Never>?
    private var lastEventTime: Date = Date()
    private var hasSetupObservers: Bool = false

    private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "com.luciano.HeyListen.PathMonitor")

    private var eventHandler: (@Sendable (LoungeEvent) async -> Void)?
    private var eventDeliveryTask: Task<Void, Never>?

    public init(
        gateway: NetworkGateway = .shared,
        credentialStore: CredentialStore = .shared,
        pairingService: PairingService = .shared
    ) {
        self.gateway = gateway
        self.credentialStore = credentialStore
        self.pairingService = pairingService
    }

    public func setEventHandler(_ handler: @escaping @Sendable (LoungeEvent) async -> Void) {
        self.eventHandler = handler
    }

    private func setupNetworkAndSleepObservers() {
        guard !hasSetupObservers else { return }
        hasSetupObservers = true

        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            if path.status == .satisfied {
                Task {
                    await self.handleNetworkAvailable()
                }
            }
        }
        pathMonitor.start(queue: monitorQueue)

        NotificationCenter.default.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            Task {
                await self.handleSystemWake()
            }
        }
    }

    public func setCredentials(_ credentials: LoungeCredentials) {
        self.currentCredentials = credentials
        AppLog.info(Self.logCategory, "Credentials updated (device=\(credentials.deviceName ?? "unknown"), deviceIdLen=\(credentials.deviceId.count))")
    }

    public func isSessionConnected() -> Bool {
        return isConnected && !sid.isEmpty && !gsessionid.isEmpty
    }

    public func start() async {
        setupNetworkAndSleepObservers()
        if currentCredentials == nil {
            currentCredentials = try? credentialStore.load()
        }
        guard let creds = currentCredentials else {
            AppLog.info(Self.logCategory, "No credentials found, awaiting pairing")
            return
        }
        if pollingTask != nil && isSessionConnected() {
            AppLog.debug(Self.logCategory, "LoungeClient.start() skipped; already connected and polling")
            return
        }
        AppLog.info(Self.logCategory, "Starting LoungeClient for screen=\(creds.deviceName ?? "unknown")")
        startPollingLoop()
    }

    public func stop(sendTerminate: Bool = false) async {
        AppLog.info(Self.logCategory, "Stopping LoungeClient (sendTerminate=\(sendTerminate), wasConnected=\(isSessionConnected()))")
        if sendTerminate && isSessionConnected() {
            await disconnect()
        }
        pollingTask?.cancel()
        pollingTask = nil
        activeStreamTask?.cancel()
        activeStreamTask = nil
        watchdogTask?.cancel()
        watchdogTask = nil
        isConnected = false
        sid = ""
        gsessionid = ""
    }

    private func handleNetworkAvailable() async {
        if currentCredentials != nil && !isConnected && !isConnecting && pollingTask == nil {
            AppLog.info(Self.logCategory, "Network path satisfied, starting reconnect")
            startPollingLoop()
        }
    }

    private func handleSystemWake() async {
        AppLog.info(Self.logCategory, "System woke from sleep, resetting and reconnecting session")
        await stop(sendTerminate: false)
        if currentCredentials != nil {
            startPollingLoop()
        }
    }

    private func startPollingLoop() {
        pollingTask?.cancel()
        activeStreamTask?.cancel()
        pollingTask = Task { [weak self] in
            guard let self = self else { return }
            await self.runPollingLoop()
        }

        watchdogTask?.cancel()
        watchdogTask = Task { [weak self] in
            guard let self = self else { return }
            await self.runWatchdog()
        }
    }

    private func runWatchdog() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 10_000_000_000) // 10 seconds
            if Task.isCancelled { break }
            let elapsed = Date().timeIntervalSince(lastEventTime)
            if isConnected && elapsed > 75.0 {
                AppLog.warning(Self.logCategory, "Watchdog: no events for \(Int(elapsed))s; cancelling active stream only (keeping session loop alive)")
                lastEventTime = Date()
                activeStreamTask?.cancel()
            }
        }
    }

    private func runPollingLoop() async {
        var failureCount = 0

        while !Task.isCancelled {
            do {
                if !isSessionConnected() {
                    try await connect()
                }

                // Run stream in a child task so watchdog can abort a wedged stream
                // without killing runPollingLoop().
                let streamTask = Task {
                    try await self.pollStream()
                }
                activeStreamTask = streamTask
                try await streamTask.value
                activeStreamTask = nil

                failureCount = 0
                AppLog.debug(Self.logCategory, "Long-poll ended cleanly; reopening subscription on existing session")
            } catch is CancellationError {
                activeStreamTask = nil
                if Task.isCancelled { break }
                // Watchdog cancelled only activeStreamTask; retry quickly on existing session
                AppLog.info(Self.logCategory, "Active stream cancelled by watchdog; reopening subscription")
                try? await Task.sleep(nanoseconds: 500_000_000)
            } catch {
                activeStreamTask = nil
                if Task.isCancelled { break }

                let isAuthOrSessionDead: Bool
                if let gwError = error as? NetworkGatewayError,
                   case .httpError(let code) = gwError,
                   (code == 400 || code == 401 || code == 404 || code == 410) {
                    isAuthOrSessionDead = true
                } else {
                    isAuthOrSessionDead = false
                }

                if isAuthOrSessionDead {
                    AppLog.warning(Self.logCategory, "Session terminated by server (\(error.localizedDescription)); clearing sid/gsessionid")
                    isConnected = false
                    sid = ""
                    gsessionid = ""
                }

                failureCount += 1
                let baseDelay = 1.5
                let maxDelay = 30.0
                let expDelay = min(maxDelay, baseDelay * pow(1.5, Double(min(failureCount - 1, 5))))
                let jitter = Double.random(in: 0...0.5)
                let delay = expDelay + jitter

                AppLog.warning(Self.logCategory, "Poll loop error (#\(failureCount)), retrying in \(String(format: "%.1f", delay))s: \(error.localizedDescription)")
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
        }
    }

    public func isScreenAvailable() async -> Bool? {
        guard let creds = currentCredentials,
              let url = URL(string: "\(Self.apiBase)/pairing/get_screen_availability") else {
            return nil
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formEncode(["lounge_token": creds.loungeToken]).data(using: .utf8)

        do {
            let (data, response) = try await gateway.request(request)
            guard response.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let screens = json["screens"] as? [[String: Any]],
                  let first = screens.first,
                  let status = first["status"] as? String else {
                AppLog.warning(Self.logCategory, "get_screen_availability unexpected HTTP \(response.statusCode)")
                return nil
            }
            AppLog.info(Self.logCategory, "Screen availability check: status=\(status)")
            return status == "online"
        } catch {
            AppLog.warning(Self.logCategory, "get_screen_availability failed: \(error.localizedDescription)")
            return nil
        }
    }

    public func connect() async throws {
        guard let creds = currentCredentials else {
            AppLog.warning(Self.logCategory, "connect() aborted: no credentials")
            throw PairingError.screenNotFound
        }

        isConnecting = true
        defer { isConnecting = false }

        rid = 1
        ofs = 0

        _ = await isScreenAvailable()

        var (status, body) = try await sendBindConnect(creds: creds)
        if status == 401 || status == 410 {
            let errBody = String(data: body.prefix(250), encoding: .utf8) ?? "<binary>"
            AppLog.warning(Self.logCategory, "Bind connect returned HTTP \(status): \(errBody). Refreshing lounge token...")
            if let refreshed = try? await pairingService.refreshLoungeToken(screenId: creds.screenId) {
                self.currentCredentials = refreshed
                (status, body) = try await sendBindConnect(creds: refreshed)
            }
        }

        guard status == 200 else {
            let errBody = String(data: body.prefix(250), encoding: .utf8) ?? "<binary>"
            AppLog.error(Self.logCategory, "Bind connect failed HTTP \(status): \(errBody)")
            throw NetworkGatewayError.httpError(statusCode: status)
        }

        let parser = ChunkParser()
        let events = parser.push(body)
        AppLog.info(Self.logCategory, "Bind connect HTTP 200: parsed \(events.count) initial event(s)")
        for (eventAid, event) in events {
            aid = eventAid
            processEvent(event)
        }

        guard !sid.isEmpty && !gsessionid.isEmpty else {
            let preview = String(data: body.prefix(300), encoding: .utf8) ?? "<binary>"
            AppLog.error(Self.logCategory, "Bind connect missing SID/gsessionid (sid=\(AppLog.tokenSummary(sid)), gsession=\(AppLog.tokenSummary(gsessionid))). Body preview: \(preview)")
            throw NetworkGatewayError.invalidResponse
        }

        isConnected = true
        lastEventTime = Date()
        AppLog.info(Self.logCategory, "Lounge session connected (aid=\(aid), sid=\(AppLog.tokenSummary(sid)), gsession=\(AppLog.tokenSummary(gsessionid)))")
    }

    private func sendBindConnect(creds: LoungeCredentials) async throws -> (Int, Data) {
        guard let url = URL(string: "\(Self.apiBase)/bc/bind?RID=1&VER=8&CVER=1&auth_failure_option=send_error") else {
            throw NetworkGatewayError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let devName = currentDeviceName()

        // Align with iSponsorBlockTV / pyytlounge parameters accepted by Apple TV & TV clients
        let params: [String: String] = [
            "id": creds.deviceId,
            "mdx-version": "3",
            "TYPE": "xmlhttp",
            "theme": "cl",
            "sessionSource": "MDX_SESSION_SOURCE_UNKNOWN",
            "connectParams": "{\"setStatesParams\": \"{\\\"playbackSpeed\\\":0}\"}",
            "RID": "1",
            "CVER": "1",
            "capabilities": "que,dsdtr,atp,vsp",
            "ui": "false",
            "app": Self.clientApp,
            "pairing_type": "manual",
            "VER": "8",
            "loungeIdToken": creds.loungeToken,
            "device": "REMOTE_CONTROL",
            "name": devName
        ]

        AppLog.info(Self.logCategory, "Sending bind connect POST (app=\(Self.clientApp), deviceName=\(devName))")
        request.httpBody = formEncode(params).data(using: .utf8)
        let (data, response) = try await gateway.request(request)
        return (response.statusCode, data)
    }

    private func pollStream() async throws {
        guard let creds = currentCredentials, isSessionConnected() else {
            return
        }

        let devName = currentDeviceName()

        var components = URLComponents(string: "\(Self.apiBase)/bc/bind")
        components?.queryItems = [
            URLQueryItem(name: "RID", value: "rpc"),
            URLQueryItem(name: "CI", value: "0"),
            URLQueryItem(name: "TYPE", value: "xmlhttp"),
            URLQueryItem(name: "name", value: devName),
            URLQueryItem(name: "loungeIdToken", value: creds.loungeToken),
            URLQueryItem(name: "SID", value: sid),
            URLQueryItem(name: "AID", value: "\(aid)"),
            URLQueryItem(name: "gsessionid", value: gsessionid),
            URLQueryItem(name: "device", value: "REMOTE_CONTROL"),
            URLQueryItem(name: "app", value: Self.clientApp),
            URLQueryItem(name: "VER", value: "8"),
            URLQueryItem(name: "v", value: "2")
        ]

        guard let url = components?.url else {
            throw NetworkGatewayError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"

        AppLog.debug(Self.logCategory, "Opening long-poll GET stream (aid=\(aid))")
        let (bytes, response) = try await gateway.bytes(for: request)

        if response.statusCode == 400 || response.statusCode == 401 || response.statusCode == 404 || response.statusCode == 410 {
            AppLog.warning(Self.logCategory, "Long-poll GET rejected with HTTP \(response.statusCode)")
            sid = ""
            gsessionid = ""
            isConnected = false
            throw NetworkGatewayError.httpError(statusCode: response.statusCode)
        }

        guard response.statusCode == 200 else {
            AppLog.warning(Self.logCategory, "Long-poll GET unexpected HTTP \(response.statusCode)")
            throw NetworkGatewayError.httpError(statusCode: response.statusCode)
        }

        lastEventTime = Date()
        let parser = ChunkParser()
        var lineBuffer = Data()

        for try await byte in bytes {
            if Task.isCancelled { throw CancellationError() }
            lineBuffer.append(byte)

            if byte == 0x0A { // newline
                let parsedEvents = parser.push(lineBuffer)
                lineBuffer.removeAll(keepingCapacity: true)

                if !parsedEvents.isEmpty {
                    lastEventTime = Date()
                    for (eventAid, event) in parsedEvents {
                        aid = eventAid
                        processEvent(event)
                    }
                }
            }
        }
    }

    private func processEvent(_ event: LoungeEvent) {
        switch event {
        case .sessionID(let newSid):
            self.sid = newSid
            AppLog.debug(Self.logCategory, "Event: sessionID (\(AppLog.tokenSummary(newSid)))")
        case .gSessionID(let newGsessionid):
            self.gsessionid = newGsessionid
            AppLog.debug(Self.logCategory, "Event: gSessionID (\(AppLog.tokenSummary(newGsessionid)))")
        case .nowPlaying(let np):
            AppLog.info(Self.logCategory, "Event: nowPlaying videoId=\(np.videoId) state=\(np.state.rawValue) pos=\(String(format: "%.1f", np.currentTime))/\(String(format: "%.1f", np.duration))")
        case .stateChange(let pos, let dur, let st):
            AppLog.debug(Self.logCategory, "Event: onStateChange state=\(st.rawValue) pos=\(String(format: "%.1f", pos))/\(String(format: "%.1f", dur))")
        case .volumeChanged(let v):
            if v.volume > 0 {
                lastKnownVolume = v.volume
            }
            AppLog.debug(Self.logCategory, "Event: onVolumeChanged volume=\(v.volume) muted=\(v.muted)")
        case .adStateChange(let ad):
            AppLog.info(Self.logCategory, "Event: onAdStateChange adState=\(ad.adState) skipEnabled=\(ad.isSkipEnabled) time=\(String(format: "%.1f", ad.currentTime))")
        case .adPlaying(let ad):
            AppLog.info(Self.logCategory, "Event: adPlaying contentVideoId=\(ad.contentVideoId ?? "nil") skipEnabled=\(ad.isSkipEnabled)")
        case .autoplayUpNext(let vid):
            if !vid.isEmpty {
                AppLog.info(Self.logCategory, "Event: autoplayUpNext videoId=\(vid)")
            }
        case .playbackSpeedChanged(let speed):
            AppLog.info(Self.logCategory, "Event: onPlaybackSpeedChanged speed=\(speed)")
        case .loungeStatus(let online, let name):
            AppLog.info(Self.logCategory, "Event: loungeStatus online=\(online) screenName=\(name ?? "nil")")
        case .screenDisconnected(let reason):
            AppLog.warning(Self.logCategory, "Event: loungeScreenDisconnected reason=\(reason ?? "nil")")
            self.sid = ""
            self.gsessionid = ""
            self.isConnected = false
        case .noop:
            break
        case .other(let name):
            AppLog.debug(Self.logCategory, "Event: other(\(name))")
        }

        if let handler = eventHandler {
            // Chain deliveries so the UI sees events in the exact order the TV sent them.
            let previous = eventDeliveryTask
            eventDeliveryTask = Task {
                await previous?.value
                await handler(event)
            }
        }
    }

    public func disconnect() async {
        guard let creds = currentCredentials, isSessionConnected() else { return }

        rid += 1
        var components = URLComponents(string: "\(Self.apiBase)/bc/bind")
        components?.queryItems = [
            URLQueryItem(name: "RID", value: "\(rid)"),
            URLQueryItem(name: "CVER", value: "1"),
            URLQueryItem(name: "SID", value: sid),
            URLQueryItem(name: "AID", value: "\(aid)"),
            URLQueryItem(name: "gsessionid", value: gsessionid),
            URLQueryItem(name: "device", value: "REMOTE_CONTROL"),
            URLQueryItem(name: "app", value: Self.clientApp),
            URLQueryItem(name: "name", value: currentDeviceName()),
            URLQueryItem(name: "loungeIdToken", value: creds.loungeToken),
            URLQueryItem(name: "VER", value: "8"),
            URLQueryItem(name: "v", value: "2"),
            URLQueryItem(name: "auth_failure_option", value: "send_error")
        ]

        guard let url = components?.url else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formEncode([
            "ui": "",
            "TYPE": "terminate",
            "clientDisconnectReason": "MDX_SESSION_DISCONNECT_REASON_DISCONNECTED_BY_USER"
        ]).data(using: .utf8)

        do {
            let (_, response) = try await gateway.request(request)
            AppLog.info(Self.logCategory, "Sent terminate disconnect -> HTTP \(response.statusCode)")
        } catch {
            AppLog.warning(Self.logCategory, "Terminate disconnect request failed: \(error.localizedDescription)")
        }
    }

    public func sendCommand(name: String, params: [String: String] = [:]) async throws {
        if !isSessionConnected() {
            AppLog.info(Self.logCategory, "sendCommand(\(name)): session not connected yet; connecting first")
            try await connect()
        }

        var (status, body) = try await executeCommandRequest(name: name, params: params)
        if status == 400 || status == 401 || status == 404 || status == 410 {
            let errPreview = String(data: body.prefix(200), encoding: .utf8) ?? "<binary>"
            AppLog.warning(Self.logCategory, "Command '\(name)' returned HTTP \(status) (\(errPreview)); resetting session and retrying once")
            sid = ""
            gsessionid = ""
            isConnected = false

            if (status == 401 || status == 410), let creds = currentCredentials {
                if let refreshed = try? await pairingService.refreshLoungeToken(screenId: creds.screenId) {
                    self.currentCredentials = refreshed
                }
            }

            try await connect()
            (status, body) = try await executeCommandRequest(name: name, params: params)
        }

        guard status == 200 else {
            let errPreview = String(data: body.prefix(200), encoding: .utf8) ?? "<binary>"
            AppLog.error(Self.logCategory, "Command '\(name)' failed after retry with HTTP \(status): \(errPreview)")
            throw NetworkGatewayError.httpError(statusCode: status)
        }

        AppLog.info(Self.logCategory, "Command '\(name)' succeeded (HTTP 200, params=\(params))")
    }

    private func executeCommandRequest(name: String, params: [String: String]) async throws -> (Int, Data) {
        guard let creds = currentCredentials else {
            throw PairingError.screenNotFound
        }

        let devName = currentDeviceName()

        rid += 1
        var components = URLComponents(string: "\(Self.apiBase)/bc/bind")
        components?.queryItems = [
            URLQueryItem(name: "RID", value: "\(rid)"),
            URLQueryItem(name: "CVER", value: "1"),
            URLQueryItem(name: "SID", value: sid),
            URLQueryItem(name: "AID", value: "\(aid)"),
            URLQueryItem(name: "gsessionid", value: gsessionid),
            URLQueryItem(name: "device", value: "REMOTE_CONTROL"),
            URLQueryItem(name: "app", value: Self.clientApp),
            URLQueryItem(name: "name", value: devName),
            URLQueryItem(name: "loungeIdToken", value: creds.loungeToken),
            URLQueryItem(name: "VER", value: "8"),
            URLQueryItem(name: "v", value: "2")
        ]

        guard let url = components?.url else {
            throw NetworkGatewayError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        var bodyParams: [String: String] = [
            "count": "1",
            "ofs": "\(ofs)",
            "req0__sc": name
        ]
        ofs += 1

        for (k, v) in params {
            bodyParams["req0_\(k)"] = v
        }

        AppLog.debug(Self.logCategory, "POST command '\(name)' (RID=\(rid), ofs=\(ofs - 1), params=\(params))")
        request.httpBody = formEncode(bodyParams).data(using: .utf8)
        let (data, response) = try await gateway.request(request)
        return (response.statusCode, data)
    }

    public func play() async throws {
        try await sendCommand(name: "play")
    }

    public func pause() async throws {
        try await sendCommand(name: "pause")
    }

    public func next() async throws {
        try await sendCommand(name: "next")
    }

    public func previous() async throws {
        try await sendCommand(name: "previous")
    }

    public func seekTo(seconds: Double) async throws {
        let rounded = max(0, Int(round(seconds)))
        try await sendCommand(name: "seekTo", params: ["newTime": "\(rounded)"])
    }

    public func setVolume(volume: Int, muted: Bool? = nil) async throws {
        let clamped = min(100, max(0, volume))
        if clamped > 0 {
            lastKnownVolume = clamped
        }
        var params: [String: String] = ["volume": "\(clamped)"]
        if let muted {
            params["muted"] = muted ? "true" : "false"
        }
        try await sendCommand(name: "setVolume", params: params)
    }

    public func setMuted(_ muted: Bool) async throws {
        // TV receivers (Apple TV / iSponsorBlockTV / yt-cast-receiver) expect setVolume with both volume and muted
        let vol = max(1, lastKnownVolume)
        try await sendCommand(name: "setVolume", params: [
            "volume": "\(vol)",
            "muted": muted ? "true" : "false"
        ])
    }

    public func setPlaylist(videoId: String) async throws {
        try await sendCommand(name: "setPlaylist", params: [
            "videoId": videoId
        ])
    }

    public func addVideo(videoId: String) async throws {
        try await sendCommand(name: "addVideo", params: [
            "videoId": videoId
        ])
    }

    public func skipAd() async throws {
        try await sendCommand(name: "skipAd")
    }

    public func getNowPlaying() async throws {
        try await sendCommand(name: "getNowPlaying")
    }

    private func currentDeviceName() -> String {
        let configured = AppPreferences.shared.deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        return configured.isEmpty ? (Host.current().localizedName ?? "Mac") : configured
    }

    private func formEncode(_ params: [String: String]) -> String {
        var components = URLComponents()
        components.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        return components.percentEncodedQuery ?? ""
    }
}
