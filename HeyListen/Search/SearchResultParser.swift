import Foundation
import os

// Isolated parser for extracting video search results from YouTube HTML
public enum SearchResultParser {
    private static let logger = Logger(subsystem: "com.luciano.HeyListen", category: "SearchResultParser")

    public static func parse(html: String) -> [SearchResult] {
        guard let jsonString = extractInitialDataJSON(from: html),
              let jsonData = jsonString.data(using: .utf8) else {
            return []
        }

        return parseJSONData(jsonData)
    }

    public static func parseJSONData(_ data: Data) -> [SearchResult] {
        guard let root = try? JSONDecoder().decode(InitialDataRoot.self, from: data) else {
            return []
        }

        var results: [SearchResult] = []
        let sections = root.contents?.twoColumnSearchResultsRenderer?.primaryContents?.sectionListRenderer?.contents ?? []

        for section in sections {
            let items = section.itemSectionRenderer?.contents ?? []
            for item in items {
                guard let vr = item.videoRenderer,
                      let vidId = vr.videoId, !vidId.isEmpty else {
                    continue
                }

                let title = vr.title?.runs?.first?.text ?? vr.title?.simpleText ?? ""
                let channel = vr.ownerText?.runs?.first?.text
                    ?? vr.longBylineText?.runs?.first?.text
                    ?? vr.shortBylineText?.runs?.first?.text ?? ""
                let duration = vr.lengthText?.simpleText
                    ?? vr.lengthText?.runs?.first?.text ?? ""

                var thumbURL: URL?
                if let thumbs = vr.thumbnail?.thumbnails, !thumbs.isEmpty {
                    // Pick the last thumbnail which is typically highest resolution
                    if let rawURLString = thumbs.last?.url {
                        let normalized = rawURLString.hasPrefix("//") ? "https:" + rawURLString : rawURLString
                        thumbURL = URL(string: normalized)
                    }
                }

                results.append(SearchResult(
                    videoId: vidId,
                    title: title,
                    channelTitle: channel,
                    durationText: duration,
                    thumbnailURL: thumbURL
                ))
            }
        }

        return results
    }

    public static func extractInitialDataJSON(from html: String) -> String? {
        let markers = ["ytInitialData = {", "var ytInitialData = {", "window[\"ytInitialData\"] = {"]
        var startIndex: String.Index?

        for marker in markers {
            if let range = html.range(of: marker) {
                // Find index of the opening curly brace
                if let braceIndex = html[range.lowerBound...].firstIndex(of: "{") {
                    startIndex = braceIndex
                    break
                }
            }
        }

        guard let start = startIndex else {
            return nil
        }

        // Scan balanced curly braces to extract valid JSON
        var depth = 0
        var currentIndex = start
        var inString = false
        var isEscaped = false

        while currentIndex < html.endIndex {
            let char = html[currentIndex]

            if isEscaped {
                isEscaped = false
            } else if char == "\\" && inString {
                isEscaped = true
            } else if char == "\"" {
                inString.toggle()
            } else if !inString {
                if char == "{" {
                    depth += 1
                } else if char == "}" {
                    depth -= 1
                    if depth == 0 {
                        let endIndex = html.index(after: currentIndex)
                        return String(html[start..<endIndex])
                    }
                }
            }

            currentIndex = html.index(after: currentIndex)
        }

        return nil
    }
}

// MARK: - Defensive Codable Models for YouTube initialData
private struct InitialDataRoot: Codable {
    let contents: RootContents?
}

private struct RootContents: Codable {
    let twoColumnSearchResultsRenderer: TwoColumnRenderer?
}

private struct TwoColumnRenderer: Codable {
    let primaryContents: PrimaryContents?
}

private struct PrimaryContents: Codable {
    let sectionListRenderer: SectionListRenderer?
}

private struct SectionListRenderer: Codable {
    let contents: [SectionContentItem]?
}

private struct SectionContentItem: Codable {
    let itemSectionRenderer: ItemSectionRenderer?
}

private struct ItemSectionRenderer: Codable {
    let contents: [ItemRendererWrapper]?
}

private struct ItemRendererWrapper: Codable {
    let videoRenderer: VideoRendererItem?
}

private struct VideoRendererItem: Codable {
    let videoId: String?
    let title: TextRunsContainer?
    let ownerText: TextRunsContainer?
    let longBylineText: TextRunsContainer?
    let shortBylineText: TextRunsContainer?
    let lengthText: TextRunsContainer?
    let thumbnail: ThumbnailContainer?
}

private struct TextRunsContainer: Codable {
    let simpleText: String?
    let runs: [TextRun]?
}

private struct TextRun: Codable {
    let text: String?
}

private struct ThumbnailContainer: Codable {
    let thumbnails: [ThumbnailItem]?
}

private struct ThumbnailItem: Codable {
    let url: String?
    let width: Int?
    let height: Int?
}
