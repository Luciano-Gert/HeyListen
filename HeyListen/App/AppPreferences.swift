import Foundation
import ServiceManagement

@Observable
public final class AppPreferences: @unchecked Sendable {
    public static let shared = AppPreferences()

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let isSponsorBlockEnabled = "isSponsorBlockEnabled"
        static let skipCategories = "skipCategories"
        static let skipOffset = "skipOffset"
        static let minimumSkipLength = "minimumSkipLength"
        static let muteAds = "muteAds"
        static let skipAds = "skipAds"
        static let deviceName = "deviceName"
        static let keepPlayedHistory = "keepPlayedHistory"
    }

    public static let availableCategories: [(id: String, label: String)] = [
        ("sponsor", "Sponsor"),
        ("selfpromo", "Self Promotion"),
        ("music_offtopic", "Music Offtopic"),
        ("intro", "Intro / Intermission"),
        ("outro", "Outro / End Cards"),
        ("interaction", "Interaction Reminder"),
        ("preview", "Preview / Recap"),
        ("filler", "Filler Tangent"),
        ("exclusive_access", "Exclusive Access"),
        ("hook", "Hook / Greetings")
    ]

    private static let defaultSkipCategories = ["sponsor", "selfpromo", "music_offtopic", "intro", "outro", "interaction", "preview"]

    public var isSponsorBlockEnabled: Bool {
        didSet { defaults.set(isSponsorBlockEnabled, forKey: Keys.isSponsorBlockEnabled) }
    }

    public var skipCategories: Set<String> {
        didSet { defaults.set(Array(skipCategories), forKey: Keys.skipCategories) }
    }

    public var skipOffset: Double {
        didSet { defaults.set(skipOffset, forKey: Keys.skipOffset) }
    }

    public var minimumSkipLength: Double {
        didSet { defaults.set(minimumSkipLength, forKey: Keys.minimumSkipLength) }
    }

    public var muteAds: Bool {
        didSet { defaults.set(muteAds, forKey: Keys.muteAds) }
    }

    public var skipAds: Bool {
        didSet { defaults.set(skipAds, forKey: Keys.skipAds) }
    }

    /// Keep videos played through HeyListen listed under "Recently Played" in the Up Next tab.
    public var keepPlayedHistory: Bool {
        didSet { defaults.set(keepPlayedHistory, forKey: Keys.keepPlayedHistory) }
    }

    public var deviceName: String {
        didSet { defaults.set(deviceName, forKey: Keys.deviceName) }
    }

    public var launchAtLogin: Bool {
        get {
            SMAppService.mainApp.status == .enabled
        }
        set {
            do {
                if newValue {
                    if SMAppService.mainApp.status != .enabled {
                        try SMAppService.mainApp.register()
                    }
                } else {
                    if SMAppService.mainApp.status == .enabled {
                        try SMAppService.mainApp.unregister()
                    }
                }
            } catch {
                AppLog.error("AppPreferences", "Failed to update launch at login: \(error.localizedDescription)")
            }
        }
    }

    private init() {
        let saved = defaults
        func stored<T>(_ key: String, default value: T) -> T {
            saved.object(forKey: key) as? T ?? value
        }
        isSponsorBlockEnabled = stored(Keys.isSponsorBlockEnabled, default: true)
        skipCategories = Set(stored(Keys.skipCategories, default: Self.defaultSkipCategories))
        skipOffset = stored(Keys.skipOffset, default: 0.0)
        minimumSkipLength = stored(Keys.minimumSkipLength, default: 1.0)
        muteAds = stored(Keys.muteAds, default: true)
        skipAds = stored(Keys.skipAds, default: true)
        keepPlayedHistory = stored(Keys.keepPlayedHistory, default: true)

        // Older versions defaulted the remote name to the app's name; use the Mac's name instead.
        let legacyNames: Set<String> = ["LoungeBar", "Hey Listen", "HeyListen", "HeyListen!"]
        if let savedName = defaults.string(forKey: Keys.deviceName), !savedName.isEmpty, !legacyNames.contains(savedName) {
            deviceName = savedName
        } else {
            deviceName = Host.current().localizedName ?? "Mac"
        }
    }
}
