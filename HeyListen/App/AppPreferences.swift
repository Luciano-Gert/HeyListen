import Foundation
import ServiceManagement
import os

@Observable
public final class AppPreferences: @unchecked Sendable {
    public static let shared = AppPreferences()

    private let defaults = UserDefaults.standard
    private static let logger = Logger(subsystem: "com.luciano.HeyListen", category: "AppPreferences")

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
                Self.logger.error("Failed to update launch at login: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private init() {
        if defaults.object(forKey: Keys.isSponsorBlockEnabled) == nil {
            self.isSponsorBlockEnabled = true
        } else {
            self.isSponsorBlockEnabled = defaults.bool(forKey: Keys.isSponsorBlockEnabled)
        }

        if let savedCategories = defaults.stringArray(forKey: Keys.skipCategories) {
            self.skipCategories = Set(savedCategories)
        } else {
            self.skipCategories = ["sponsor", "selfpromo", "music_offtopic", "intro", "outro", "interaction", "preview"]
        }

        if defaults.object(forKey: Keys.skipOffset) == nil {
            self.skipOffset = 0.0
        } else {
            self.skipOffset = defaults.double(forKey: Keys.skipOffset)
        }

        if defaults.object(forKey: Keys.minimumSkipLength) == nil {
            self.minimumSkipLength = 1.0
        } else {
            self.minimumSkipLength = defaults.double(forKey: Keys.minimumSkipLength)
        }

        if defaults.object(forKey: Keys.muteAds) == nil {
            self.muteAds = true
        } else {
            self.muteAds = defaults.bool(forKey: Keys.muteAds)
        }

        if defaults.object(forKey: Keys.skipAds) == nil {
            self.skipAds = true
        } else {
            self.skipAds = defaults.bool(forKey: Keys.skipAds)
        }

        if defaults.object(forKey: Keys.keepPlayedHistory) == nil {
            self.keepPlayedHistory = true
        } else {
            self.keepPlayedHistory = defaults.bool(forKey: Keys.keepPlayedHistory)
        }

        let systemName = Host.current().localizedName ?? "Mac"
        if let savedName = defaults.string(forKey: Keys.deviceName), !savedName.isEmpty, !["LoungeBar", "Hey Listen", "HeyListen", "HeyListen!"].contains(savedName) {
            self.deviceName = savedName
        } else {
            self.deviceName = systemName
        }
    }
}
