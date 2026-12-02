import Foundation
import os

public enum AppLogLevel: String, Sendable {
    case debug = "DEBUG"
    case info = "INFO"
    case warning = "WARN"
    case error = "ERROR"
}

public final class AppLog: Sendable {
    public static let shared = AppLog()

    private static let subsystem = "com.luciano.HeyListen"
    private static let maxFileBytes: UInt64 = 2 * 1024 * 1024 // 2 MB

    private let lock = NSLock()
    private nonisolated(unsafe) static let formatter: ISO8601DateFormatter = {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fmt
    }()

    public static var logDirectoryURL: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        return base.appendingPathComponent("Logs/HeyListen", isDirectory: true)
    }

    public static var logFileURL: URL {
        logDirectoryURL.appendingPathComponent("heylisten.log", isDirectory: false)
    }

    private static var rotatedLogFileURL: URL {
        logDirectoryURL.appendingPathComponent("heylisten.1.log", isDirectory: false)
    }

    private init() {
        ensureDirectoryExists()
    }

    public static func debug(_ category: String, _ message: String) {
        shared.write(level: .debug, category: category, message: message)
    }

    public static func info(_ category: String, _ message: String) {
        shared.write(level: .info, category: category, message: message)
    }

    public static func warning(_ category: String, _ message: String) {
        shared.write(level: .warning, category: category, message: message)
    }

    public static func error(_ category: String, _ message: String) {
        shared.write(level: .error, category: category, message: message)
    }

    /// Never log raw tokens, SIDs, gsessionids, or pairing codes.
    public static func tokenSummary(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "<empty>" }
        return "<present len=\(value.count)>"
    }

    public static func readRecentLines(maxLines: Int = 200) -> String {
        shared.lock.lock()
        defer { shared.lock.unlock() }

        guard let data = try? Data(contentsOf: logFileURL),
              let content = String(data: data, encoding: .utf8) else {
            return "No logs recorded yet at \(logFileURL.path)"
        }
        let lines = content.split(separator: "\n", omittingEmptySubsequences: false)
        return lines.suffix(maxLines).joined(separator: "\n")
    }

    public static func clearLogs() {
        shared.lock.lock()
        defer { shared.lock.unlock() }
        try? FileManager.default.removeItem(at: logFileURL)
        try? FileManager.default.removeItem(at: rotatedLogFileURL)
    }

    private static let isRunningTests: Bool =
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil

    private func ensureDirectoryExists() {
        try? FileManager.default.createDirectory(
            at: Self.logDirectoryURL,
            withIntermediateDirectories: true
        )
    }

    private func write(level: AppLogLevel, category: String, message: String) {
        let osLogger = Logger(subsystem: Self.subsystem, category: category)
        switch level {
        case .debug:
            osLogger.debug("\(message, privacy: .public)")
        case .info:
            osLogger.info("\(message, privacy: .public)")
        case .warning:
            osLogger.warning("\(message, privacy: .public)")
        case .error:
            osLogger.error("\(message, privacy: .public)")
        }

        // Unit tests run inside the real app; keep their messages out of the user's log file.
        guard !Self.isRunningTests else { return }

        lock.lock()
        defer { lock.unlock() }

        ensureDirectoryExists()
        rotateIfNeededLocked()

        let timestamp = Self.formatter.string(from: Date())
        let line = "\(timestamp) [\(level.rawValue)] [\(category)] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }

        let fileURL = Self.logFileURL
        if FileManager.default.fileExists(atPath: fileURL.path) {
            if let handle = try? FileHandle(forWritingTo: fileURL) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            }
        } else {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private func rotateIfNeededLocked() {
        let fm = FileManager.default
        let path = Self.logFileURL.path
        guard let attrs = try? fm.attributesOfItem(atPath: path),
              let size = attrs[.size] as? UInt64,
              size >= Self.maxFileBytes else {
            return
        }
        try? fm.removeItem(at: Self.rotatedLogFileURL)
        try? fm.moveItem(at: Self.logFileURL, to: Self.rotatedLogFileURL)
    }
}
