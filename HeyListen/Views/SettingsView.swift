import SwiftUI
import AppKit

public struct SettingsView: View {
    @Bindable public var preferences: AppPreferences
    public let playerState: PlayerState
    public let onForgetDevice: () -> Void
    public let onClose: () -> Void

    @State private var showRecentLogs: Bool = false
    @State private var recentLogText: String = ""
    @State private var copiedPath: Bool = false

    public init(
        preferences: AppPreferences = .shared,
        playerState: PlayerState,
        onForgetDevice: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.preferences = preferences
        self.playerState = playerState
        self.onForgetDevice = onForgetDevice
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 0) {
            // ── Header ───────────────────────────────────────────────
            HStack {
                Text("Settings")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("Done", action: onClose)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.return, modifiers: [])
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {

                    // ── Connected Device ─────────────────────────────
                    GroupBox {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(playerState.screenOnline ? Color(red: 0.2, green: 0.78, blue: 0.35) : Color(NSColor.systemRed))
                                    .frame(width: 7, height: 7)
                                Text(playerState.screenName)
                                    .font(.system(size: 12, weight: .semibold))
                                Spacer()
                                Button("Forget Device", role: .destructive, action: onForgetDevice)
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }

                            Divider()

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Remote name shown on TV:")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(.secondary)
                                TextField("e.g. MacBook Pro", text: $preferences.deviceName)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11))
                                Text("This name appears in the Apple TV notification when connecting.")
                                    .font(.system(size: 10))
                                    .foregroundColor(.secondary.opacity(0.8))
                            }
                        }
                        .padding(8)
                    } label: {
                        Label("Connected Device", systemImage: "tv")
                            .font(.system(size: 11, weight: .semibold))
                    }

                    // ── SponsorBlock ─────────────────────────────────
                    GroupBox {
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle("Enable SponsorBlock skipping", isOn: $preferences.isSponsorBlockEnabled)
                                .font(.system(size: 12, weight: .medium))

                            if preferences.isSponsorBlockEnabled {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Categories to skip:")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(.secondary)

                                    ForEach(AppPreferences.availableCategories, id: \.id) { category in
                                        Toggle(category.label, isOn: Binding(
                                            get: { preferences.skipCategories.contains(category.id) },
                                            set: { isSelected in
                                                if isSelected {
                                                    preferences.skipCategories.insert(category.id)
                                                } else {
                                                    preferences.skipCategories.remove(category.id)
                                                }
                                            }
                                        ))
                                        .font(.system(size: 11))
                                    }

                                    Divider().padding(.vertical, 2)

                                    HStack {
                                        Text("Skip offset:")
                                            .font(.system(size: 11))
                                        Spacer()
                                        Text(String(format: "%.1f s", preferences.skipOffset))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(.secondary)
                                    }
                                    Slider(value: $preferences.skipOffset, in: -1.0...1.0, step: 0.1)

                                    HStack {
                                        Text("Min. segment length:")
                                            .font(.system(size: 11))
                                        Spacer()
                                        Text(String(format: "%.0f s", preferences.minimumSkipLength))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(.secondary)
                                    }
                                    Slider(value: $preferences.minimumSkipLength, in: 0...10, step: 1)
                                }
                                .padding(.leading, 4)
                            }
                        }
                        .padding(8)
                    } label: {
                        Label("SponsorBlock", systemImage: "shield.checkerboard")
                            .font(.system(size: 11, weight: .semibold))
                    }

                    // ── Ad Handling ──────────────────────────────────
                    GroupBox {
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle("Automatically mute native ads", isOn: $preferences.muteAds)
                                .font(.system(size: 12))
                            Toggle("Click 'Skip Ad' when available", isOn: $preferences.skipAds)
                                .font(.system(size: 12))
                        }
                        .padding(8)
                    } label: {
                        Label("Ad Handling", systemImage: "speaker.slash")
                            .font(.system(size: 11, weight: .semibold))
                    }

                    // ── General & Diagnostics ────────────────────────
                    GroupBox {
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle("Launch at login", isOn: $preferences.launchAtLogin)
                                .font(.system(size: 12))

                            Toggle("Keep played videos in Up Next", isOn: $preferences.keepPlayedHistory)
                                .font(.system(size: 12))
                            Text("Shows videos played through HeyListen! under \u{201C}Recently Played\u{201D}. Turning this off clears the list.")
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                            Divider()

                            Text("Diagnostic Logs")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.secondary)

                            HStack(spacing: 6) {
                                Button("Reveal in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([AppLog.logFileURL])
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button(showRecentLogs ? "Hide Preview" : "View Logs") {
                                    if !showRecentLogs {
                                        recentLogText = AppLog.readRecentLines(maxLines: 80)
                                    }
                                    showRecentLogs.toggle()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button(copiedPath ? "Copied" : "Copy Path") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(AppLog.logFileURL.path, forType: .string)
                                    copiedPath = true
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }

                            if showRecentLogs {
                                ScrollView {
                                    Text(recentLogText)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundColor(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .textSelection(.enabled)
                                }
                                .frame(height: 120)
                                .padding(6)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color(NSColor.textBackgroundColor))
                                )

                                HStack {
                                    Button("Refresh") {
                                        recentLogText = AppLog.readRecentLines(maxLines: 80)
                                    }
                                    .controlSize(.mini)
                                    Button("Clear Logs") {
                                        AppLog.clearLogs()
                                        recentLogText = AppLog.readRecentLines(maxLines: 80)
                                    }
                                    .controlSize(.mini)
                                    Spacer()
                                }
                            }
                        }
                        .padding(8)
                    } label: {
                        Label("General", systemImage: "gearshape")
                            .font(.system(size: 11, weight: .semibold))
                    }

                    // ── Quit ─────────────────────────────────────────
                    Button(role: .destructive) {
                        AppLog.info("SettingsView", "Quit HeyListen! tapped")
                        NSApp.terminate(nil)
                    } label: {
                        Label("Quit HeyListen!", systemImage: "power")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)

                }
                .padding(16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
