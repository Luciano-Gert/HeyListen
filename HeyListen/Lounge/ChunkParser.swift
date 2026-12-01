import Foundation

public final class ChunkParser: @unchecked Sendable {
    private var buffer = Data()
    private static let logCategory = "ChunkParser"

    public init() {}

    public func reset() {
        buffer.removeAll(keepingCapacity: false)
    }

    public func push(_ data: Data) -> [(Int, LoungeEvent)] {
        buffer.append(data)
        var results: [(Int, LoungeEvent)] = []

        while true {
            guard let newLineIndex = buffer.firstIndex(of: 0x0A) else {
                break
            }

            let headerData = buffer.subdata(in: buffer.startIndex..<newLineIndex)
            guard let headerString = String(data: headerData, encoding: .ascii)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                  let length = Int(headerString), length > 0 else {
                if let dropped = String(data: headerData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                   !dropped.isEmpty {
                    AppLog.debug(Self.logCategory, "Skipping non-length header line: \(String(dropped.prefix(120)))")
                }
                buffer = buffer.subdata(in: buffer.index(after: newLineIndex)..<buffer.endIndex)
                continue
            }

            let start = buffer.index(after: newLineIndex)
            let remainingData = buffer.subdata(in: start..<buffer.endIndex)

            // BrowserChannel chunk lengths typically count UTF-16 characters (JS String.length),
            // though some implementations treat them as UTF-8 bytes. Try UTF-16 character framing first.
            var consumedByteCount: Int?
            var parsedRawEvents: [[Any]]?

            if let remainingString = String(data: remainingData, encoding: .utf8),
               remainingString.utf16.count >= length {
                let utf16End = remainingString.utf16.index(remainingString.utf16.startIndex, offsetBy: length)
                if let strEnd = utf16End.samePosition(in: remainingString) {
                    let chunkStr = String(remainingString[..<strEnd])
                    if let chunkUTF8 = chunkStr.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: chunkUTF8) as? [[Any]] {
                        parsedRawEvents = obj
                        consumedByteCount = chunkUTF8.count
                    }
                }
            }

            // Fallback: exact UTF-8 byte framing if UTF-16 slice did not produce valid JSON
            if parsedRawEvents == nil, remainingData.count >= length {
                let byteChunk = remainingData.subdata(in: remainingData.startIndex..<remainingData.index(remainingData.startIndex, offsetBy: length))
                if let obj = try? JSONSerialization.jsonObject(with: byteChunk) as? [[Any]] {
                    parsedRawEvents = obj
                    consumedByteCount = length
                } else {
                    // Both character and byte framing failed when buffer has enough bytes -> log & drop malformed chunk
                    let preview = String(data: byteChunk.prefix(200), encoding: .utf8) ?? "<binary>"
                    AppLog.warning(Self.logCategory, "Failed to parse JSON chunk (declared length=\(length), availableBytes=\(remainingData.count)): \(preview)")
                    buffer = buffer.subdata(in: buffer.index(start, offsetBy: length)..<buffer.endIndex)
                    continue
                }
            }

            guard let rawEvents = parsedRawEvents, let consumed = consumedByteCount else {
                // Incomplete chunk, await further data
                break
            }

            buffer = buffer.subdata(in: buffer.index(start, offsetBy: consumed)..<buffer.endIndex)

            for eventItem in rawEvents {
                guard eventItem.count >= 2,
                      let eventId = eventItem[0] as? Int,
                      let eventBody = eventItem[1] as? [Any],
                      let eventType = eventBody.first as? String else {
                    continue
                }

                let args = Array(eventBody.dropFirst())
                let parsedEvent = parseEvent(type: eventType, args: args)
                results.append((eventId, parsedEvent))
            }
        }

        return results
    }

    private func parseEvent(type: String, args: [Any]) -> LoungeEvent {
        switch type {
        case "c":
            if let sid = args.first as? String {
                return .sessionID(sid)
            }
            return .other(name: type)

        case "S":
            if let gsessionid = args.first as? String {
                return .gSessionID(gsessionid)
            }
            return .other(name: type)

        case "nowPlaying":
            guard let dict = args.first as? [String: Any] else {
                return .other(name: type)
            }
            let videoId = dict["videoId"] as? String ?? ""
            let listId = dict["listId"] as? String ?? ""
            let currentTime = parseDouble(dict["currentTime"]) ?? 0.0
            let duration = parseDouble(dict["duration"]) ?? 0.0
            let stateRaw = parseInt(dict["state"]) ?? PlaybackStatus.unstarted.rawValue
            let state = PlaybackStatus(rawValue: stateRaw) ?? .unstarted
            return .nowPlaying(NowPlayingData(
                videoId: videoId,
                listId: listId,
                currentTime: currentTime,
                duration: duration,
                state: state
            ))

        case "onStateChange":
            guard let dict = args.first as? [String: Any] else {
                return .other(name: type)
            }
            let currentTime = parseDouble(dict["currentTime"]) ?? 0.0
            let duration = parseDouble(dict["duration"]) ?? 0.0
            let stateRaw = parseInt(dict["state"]) ?? PlaybackStatus.unstarted.rawValue
            let state = PlaybackStatus(rawValue: stateRaw) ?? .unstarted
            return .stateChange(currentTime: currentTime, duration: duration, state: state)

        case "onVolumeChanged":
            guard let dict = args.first as? [String: Any] else {
                return .other(name: type)
            }
            let volume = parseInt(dict["volume"]) ?? 100
            let mutedStr = dict["muted"] as? String ?? "false"
            let mutedBool = (dict["muted"] as? Bool) ?? (mutedStr == "true")
            return .volumeChanged(VolumeData(volume: volume, muted: mutedBool))

        case "onAdStateChange":
            guard let dict = args.first as? [String: Any] else {
                return .other(name: type)
            }
            let adState = dict["adState"] as? String ?? (parseInt(dict["adState"]).map(String.init) ?? "")
            let currentTime = parseDouble(dict["currentTime"]) ?? 0.0
            let isSkipEnabled = (dict["isSkipEnabled"] as? String) == "true" || (dict["isSkipEnabled"] as? Bool) == true
            return .adStateChange(AdStateData(adState: adState, currentTime: currentTime, isSkipEnabled: isSkipEnabled))

        case "adPlaying":
            guard let dict = args.first as? [String: Any] else {
                return .other(name: type)
            }
            let contentVideoId = dict["contentVideoId"] as? String
            let isSkipEnabled = (dict["isSkipEnabled"] as? String) == "true" || (dict["isSkipEnabled"] as? Bool) == true
            return .adPlaying(AdPlayingData(contentVideoId: contentVideoId, isSkipEnabled: isSkipEnabled))

        case "autoplayUpNext":
            let videoId = (args.first as? [String: Any])?["videoId"] as? String ?? ""
            return .autoplayUpNext(videoId: videoId)

        case "onPlaybackSpeedChanged":
            let speed = parseDouble((args.first as? [String: Any])?["playbackSpeed"]) ?? 1.0
            return .playbackSpeedChanged(speed)

        case "loungeStatus":
            guard let dict = args.first as? [String: Any],
                  let devicesJson = dict["devices"] as? String,
                  let devicesData = devicesJson.data(using: .utf8),
                  let devices = try? JSONSerialization.jsonObject(with: devicesData) as? [[String: Any]] else {
                AppLog.warning(Self.logCategory, "loungeStatus missing/invalid devices payload")
                return .other(name: type)
            }
            var hasScreen = false
            var screenName: String?
            var summary: [String] = []
            for device in devices {
                let devType = device["type"] as? String ?? "?"
                let devName = device["name"] as? String ?? "?"
                summary.append("\(devType):\(devName)")
                if devType == "LOUNGE_SCREEN" {
                    hasScreen = true
                    screenName = device["name"] as? String
                }
            }
            AppLog.info(Self.logCategory, "loungeStatus devices=[\(summary.joined(separator: ", "))] screenOnline=\(hasScreen)")
            return .loungeStatus(screenOnline: hasScreen, screenName: screenName)

        case "loungeScreenDisconnected":
            let reason = (args.first as? [String: Any])?["reason"] as? String
            AppLog.warning(Self.logCategory, "loungeScreenDisconnected reason=\(reason ?? "none")")
            return .screenDisconnected(reason: reason)

        case "noop":
            return .noop

        default:
            AppLog.debug(Self.logCategory, "Unhandled Lounge event: \(type)")
            return .other(name: type)
        }
    }

    private func parseDouble(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let s = value as? String { return Double(s) }
        if let i = value as? Int { return Double(i) }
        return nil
    }

    private func parseInt(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let s = value as? String { return Int(s) }
        if let d = value as? Double { return Int(d) }
        return nil
    }
}
