import SwiftUI
import AppKit

public struct MainView: View {
    @State private var preferences = AppPreferences.shared
    @State private var playerState: PlayerState
    @State private var isPaired: Bool = false
    @State private var showSettings: Bool = false
    @State private var didInitialize: Bool = false
    @State private var selectedTab: Tab = .search
    /// Drives only the sliding tab highlight, so its animation never touches the content layout.
    @State private var highlightedTab: Tab = .search
    @State private var volumeSendChain: Task<Void, Never>?
    @State private var tabSwitchTask: Task<Void, Never>?

    private enum Tab { case search, upNext }
    static let popoverWidth: CGFloat = 360

    private let loungeClient: LoungeClient
    /// Reports the content's natural size so the host can resize the popover without AppKit's
    /// animated resize (which made the content slide around).
    private let onContentSizeChange: ((CGSize) -> Void)?
    private let pairingService: PairingService
    private let credentialStore: CredentialStore
    private let sponsorBlockService: SponsorBlockService
    private let skipEngine: SkipEngine
    private let adHandler: AdHandler
    @State private var queueManager: QueueManager
    @State private var searchService: SearchService
    @State private var eventRouter: LoungeEventRouter

    public init(
        loungeClient: LoungeClient = LoungeClient(),
        pairingService: PairingService = .shared,
        credentialStore: CredentialStore = .shared,
        sponsorBlockService: SponsorBlockService = .shared,
        onContentSizeChange: ((CGSize) -> Void)? = nil
    ) {
        self.onContentSizeChange = onContentSizeChange
        self.loungeClient = loungeClient
        self.pairingService = pairingService
        self.credentialStore = credentialStore
        self.sponsorBlockService = sponsorBlockService
        self.skipEngine = SkipEngine()
        let ads = AdHandler(loungeClient: loungeClient, preferences: AppPreferences.shared)
        self.adHandler = ads
        let player = PlayerState()
        let queue = QueueManager(loungeClient: loungeClient, historyDefaults: .standard)
        self._playerState = State(initialValue: player)
        self._queueManager = State(initialValue: queue)
        let search = SearchService()
        self._searchService = State(initialValue: search)
        self._eventRouter = State(initialValue: LoungeEventRouter(
            playerState: player,
            queueManager: queue,
            adHandler: ads,
            sponsorBlockService: sponsorBlockService,
            preferences: AppPreferences.shared,
            metadataLookup: { videoId in await search.fetchOEmbed(for: videoId) }
        ))
    }

    /// Renders the connected popover with pre-filled state and no TV connection or network
    /// activity. Used to generate the README screenshots (see HeyListenTests/ScreenshotTests.swift).
    init(previewPlayer: PlayerState, previewQueue: QueueManager, previewSearch: SearchService, showUpNext: Bool,
         onContentSizeChange: ((CGSize) -> Void)? = nil) {
        let client = LoungeClient()
        self.init(loungeClient: client, onContentSizeChange: onContentSizeChange)
        let ads = AdHandler(loungeClient: client, preferences: AppPreferences.shared)
        self._playerState = State(initialValue: previewPlayer)
        self._queueManager = State(initialValue: previewQueue)
        self._searchService = State(initialValue: previewSearch)
        self._eventRouter = State(initialValue: LoungeEventRouter(
            playerState: previewPlayer, queueManager: previewQueue, adHandler: ads,
            sponsorBlockService: .shared, preferences: AppPreferences.shared,
            metadataLookup: { _ in nil }
        ))
        self._isPaired = State(initialValue: true)
        self._didInitialize = State(initialValue: true)   // skip credential loading / connecting
        self._selectedTab = State(initialValue: showUpNext ? .upNext : .search)
        self._highlightedTab = State(initialValue: showUpNext ? .upNext : .search)
    }

    private var hasNowPlaying: Bool { !playerState.videoId.isEmpty || playerState.isAdPlaying }

    public var body: some View {
        Group {
            if !isPaired {
                PairingView(
                    pairingService: pairingService,
                    onQuit: {
                        AppLog.info("MainView", "Quit tapped from pairing view")
                        NSApp.terminate(nil)
                    }
                ) { credentials in
                    AppLog.info("MainView", "Pairing completed; configuring event handler and starting LoungeClient")
                    Task {
                        await loungeClient.setEventHandler { [eventRouter] event in
                            await eventRouter.handle(event)
                        }
                        await loungeClient.setCredentials(credentials)
                        await loungeClient.start()
                    }
                    isPaired = true
                }
            } else if showSettings {
                // Render Settings directly inside the single popover instead of a broken .sheet
                SettingsView(
                    preferences: preferences,
                    playerState: playerState,
                    onForgetDevice: {
                        AppLog.info("MainView", "Forget Device tapped")
                        try? credentialStore.delete()
                        Task { await loungeClient.stop(sendTerminate: true) }
                        playerState.reset()
                        queueManager.clearQueue()
                        isPaired = false
                        showSettings = false
                    },
                    onClose: { showSettings = false }
                )
                .frame(width: Self.popoverWidth, height: 540)
            } else {
                connectedView
                    .frame(width: Self.popoverWidth)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            onContentSizeChange?(newSize)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear {
            if !didInitialize {
                didInitialize = true
                setupInitialState()
            }
        }
        .onChange(of: preferences.keepPlayedHistory) { _, keep in
            if !keep { queueManager.clearHistory() }
        }
        .onChange(of: playerState.videoId) { _, newVideoId in
            handleVideoChanged(newVideoId)
        }
        .onChange(of: playerState.currentTime) { _, newTime in
            skipEngine.evaluatePlayback(
                currentTime: newTime,
                duration: playerState.duration,
                isPlaying: playerState.playbackState == .playing,
                offset: preferences.skipOffset
            )
        }
        .onChange(of: playerState.playbackState) { _, newState in
            if newState == .ended { queueManager.handleVideoPlaybackEnded() }
            if newState == .playing {
                skipEngine.scheduleNextSkip(
                    currentTime: playerState.currentTime,
                    duration: playerState.duration,
                    isPlaying: true,
                    offset: preferences.skipOffset,
                    playbackSpeed: playerState.playbackSpeed
                )
            }
            Task { await adHandler.handlePlaybackStateChange(state: newState) }
        }
    }

    // MARK: - Connected Layout

    @ViewBuilder
    private var connectedView: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            // ── Player ─────────────────────────────────────────────────
            nowPlayingStrip
            Divider()

            // ── Tabs ───────────────────────────────────────────────────
            SearchTabBar(
                mode: highlightedTab == .search ? .search : .upNext,
                upNextCount: queueManager.queue.count,
                searchService: searchService,
                onSelect: { selectTab($0 == .search ? .search : .upNext) }
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Group {
            switch selectedTab {
            case .search:
                SearchView(
                    searchService: searchService,
                    onPlayNow: { item in
                        let q = makeQueueItem(from: item)
                        playerState.setMetadata(for: item.videoId, title: item.title, channelTitle: item.channelTitle)
                        queueManager.playNow(item: q)
                    },
                    onPlayNext: { item in
                        queueManager.playNext(item: makeQueueItem(from: item),
                                             isCurrentlyPlaying: hasNowPlaying)
                    },
                    onAddToQueue: { item in
                        queueManager.addToQueue(item: makeQueueItem(from: item),
                                                isCurrentlyPlaying: hasNowPlaying)
                    }
                )
            case .upNext:
                QueueView(
                    queue: queueManager.queue,
                    history: preferences.keepPlayedHistory ? queueManager.history : [],
                    currentVideoId: playerState.videoId,
                    onRemoveItem: { id in queueManager.removeItem(id: id) },
                    onPlayItem: { item in
                        queueManager.removeItem(id: item.id)
                        playerState.setMetadata(for: item.videoId, title: item.title, channelTitle: item.channelTitle)
                        queueManager.playNow(item: item)
                    },
                    onClearQueue: { queueManager.clearQueue() },
                    onReplay: { item in
                        playerState.setMetadata(for: item.videoId, title: item.title, channelTitle: item.channelTitle)
                        queueManager.playNow(item: QueueItem(videoId: item.videoId, title: item.title,
                                                             channelTitle: item.channelTitle,
                                                             durationText: item.durationText,
                                                             thumbnailURL: item.thumbnailURL))
                    },
                    onRequeue: { item in
                        queueManager.addToQueue(item: QueueItem(videoId: item.videoId, title: item.title,
                                                                channelTitle: item.channelTitle,
                                                                durationText: item.durationText,
                                                                thumbnailURL: item.thumbnailURL),
                                                isCurrentlyPlaying: hasNowPlaying)
                    },
                    onRemoveHistoryItem: { id in queueManager.removeFromHistory(id: id) },
                    onClearHistory: { queueManager.clearHistory() }
                )
            }
            }
            // Swap instantly (one height change, animated by the popover itself), then fade the new
            // content in. Animating SwiftUI frames while the popover also resizes made it bounce.
            .id(selectedTab)
            .modifier(FadeInOnAppear())
        }
    }

    /// Animate the search/tab bar first (popover size unchanged), then swap the content below once
    /// the bar has settled — a single instant resize, so nothing drifts while the popover resizes.
    private func selectTab(_ tab: Tab) {
        guard highlightedTab != tab else { return }
        withAnimation(.smooth(duration: 0.3)) { highlightedTab = tab }
        tabSwitchTask?.cancel()
        tabSwitchTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 280_000_000)
            guard !Task.isCancelled else { return }
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { selectedTab = tab }
        }
    }

    private var nowPlayingStrip: some View {
        NowPlayingStripView(
            playerState: playerState,
            queueCount: queueManager.queue.count,
            onPlayPause: {
                let willPause = playerState.playbackState == .playing
                Task {
                    do {
                        if willPause {
                            try await loungeClient.pause()
                        } else {
                            try await loungeClient.play()
                        }
                    } catch {
                        AppLog.error("MainView", "Play/Pause failed: \(error.localizedDescription)")
                    }
                }
            },
            onPrevious: {
                Task {
                    do {
                        try await loungeClient.previous()
                    } catch {
                        AppLog.error("MainView", "Previous failed: \(error.localizedDescription)")
                    }
                }
            },
            onNext: { queueManager.next() },
            onSeek: { target in
                Task {
                    do {
                        try await loungeClient.seekTo(seconds: target)
                    } catch {
                        AppLog.error("MainView", "Seek failed: \(error.localizedDescription)")
                    }
                }
            },
            onVolumeChange: { newVol in
                playerState.noteLocalVolume(newVol)
                // Chain sends so they reach the TV in order (an older value can't land last).
                let previous = volumeSendChain
                volumeSendChain = Task {
                    await previous?.value
                    do {
                        try await loungeClient.setVolume(volume: newVol)
                    } catch {
                        AppLog.error("MainView", "Volume change failed: \(error.localizedDescription)")
                    }
                }
            },
            onToggleMute: {
                let newMute = !playerState.isMuted
                playerState.noteLocalMute(newMute)
                Task {
                    do {
                        try await loungeClient.setMuted(newMute)
                    } catch {
                        AppLog.error("MainView", "Toggle mute failed: \(error.localizedDescription)")
                    }
                }
            }
        )
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            connectionDot

            Text("HeyListen!")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.primary)
                .lineLimit(1)

            Text(connectionStatusText)
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
                .help(connectionLabel)   // e.g. "Connected to Living Room TV"

            Spacer()

            HStack(spacing: 2) {
                HeaderIconButton(symbol: "slider.horizontal.3", help: "Settings", pointSize: 14) {
                    showSettings = true
                }
                HeaderIconButton(symbol: "power", help: "Quit HeyListen!", pointSize: 12, verticalNudge: -0.5) {
                    AppLog.info("MainView", "Quit tapped from main header")
                    NSApp.terminate(nil)
                }
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
    }

    // MARK: - Connection indicator

    private var connectionDot: some View {
        Circle()
            .fill(connectionColor)
            .frame(width: 7, height: 7)
            .help(connectionLabel)
    }

    private var connectionColor: Color {
        switch playerState.connectionState {
        case .connected:    return Color(red: 0.2, green: 0.78, blue: 0.35)
        case .connecting:   return .orange
        case .disconnected: return Color(NSColor.systemRed)
        }
    }

    private var connectionStatusText: String {
        switch playerState.connectionState {
        case .connected:    return "Connected"
        case .connecting:   return "Connecting…"
        case .disconnected: return "Offline"
        }
    }

    private var connectionLabel: String {
        switch playerState.connectionState {
        case .connected:    return "Connected to \(playerState.screenName)"
        case .connecting:   return "Connecting to Lounge…"
        case .disconnected: return "Disconnected"
        }
    }

    // MARK: - Helpers

    private func makeQueueItem(from item: SearchResult) -> QueueItem {
        QueueItem(
            videoId: item.videoId,
            title: item.title,
            channelTitle: item.channelTitle,
            durationText: item.durationText,
            thumbnailURL: item.thumbnailURL
        )
    }

    // MARK: - Setup

    private func setupInitialState() {
        AppLog.info("MainView", "Initializing MainView state")
        skipEngine.onPerformSeek = { [weak loungeClient] targetTime in
            guard let client = loungeClient else { return }
            do {
                try await client.seekTo(seconds: targetTime)
            } catch {
                AppLog.error("SkipEngine", "seekTo(\(targetTime)) failed: \(error.localizedDescription)")
            }
        }

        queueManager.onPlayVideo = { item in
            playerState.setMetadata(for: item.videoId, title: item.title, channelTitle: item.channelTitle)
        }

        guard let creds = try? credentialStore.load() else {
            isPaired = false
            return
        }

        if let name = creds.deviceName, !name.isEmpty {
            playerState.screenName = name
        }
        isPaired = true
        Task {
            await loungeClient.setEventHandler { [eventRouter] event in
                await eventRouter.handle(event)
            }
            await loungeClient.setCredentials(creds)
            await loungeClient.start()
        }
    }

    private func handleVideoChanged(_ videoId: String) {
        guard !videoId.isEmpty else {
            playerState.sponsorSegments = []
            skipEngine.reset()
            return
        }
        guard preferences.isSponsorBlockEnabled else {
            playerState.sponsorSegments = []
            skipEngine.reset()
            return
        }
        Task {
            let segments = await sponsorBlockService.getSegments(
                for: videoId,
                categories: preferences.skipCategories,
                minimumSkipLength: preferences.minimumSkipLength
            )
            await MainActor.run {
                if playerState.videoId == videoId {
                    playerState.sponsorSegments = segments
                    skipEngine.setSegments(segments, for: videoId)
                    skipEngine.scheduleNextSkip(
                        currentTime: playerState.currentTime,
                        duration: playerState.duration,
                        isPlaying: playerState.playbackState == .playing,
                        offset: preferences.skipOffset,
                        playbackSpeed: playerState.playbackSpeed
                    )
                }
            }
        }
    }
}

/// Fades content in on appear without animating its size or position.
private struct FadeInOnAppear: ViewModifier {
    @State private var visible = false
    func body(content: Content) -> some View {
        content
            // Animation scoped to the opacity only — layout/position changes never animate.
            .animation(.easeOut(duration: 0.18)) { $0.opacity(visible ? 1 : 0) }
            .onAppear { visible = true }
    }
}
