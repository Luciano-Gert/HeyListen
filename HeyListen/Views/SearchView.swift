import SwiftUI
import AppKit

public struct SearchView: View {
    @Bindable public var searchService: SearchService
    public let onPlayNow: (SearchResult) -> Void
    public let onPlayNext: (SearchResult) -> Void
    public let onAddToQueue: (SearchResult) -> Void

    public init(
        searchService: SearchService,
        onPlayNow: @escaping (SearchResult) -> Void,
        onPlayNext: @escaping (SearchResult) -> Void,
        onAddToQueue: @escaping (SearchResult) -> Void
    ) {
        self.searchService = searchService
        self.onPlayNow = onPlayNow
        self.onPlayNext = onPlayNext
        self.onAddToQueue = onAddToQueue
    }

    static let rowHeight: CGFloat = 60
    static let visibleRows = 4

    public var body: some View {
        // The search field lives in SearchTabBar; this view shows only status / results.
        if !searchService.query.isEmpty {
            statusOrResults
        }
    }

    // MARK: - Results area

    @ViewBuilder
    private var statusOrResults: some View {
        if let error = searchService.errorMessage {
            statusLine(error, symbol: "exclamationmark.triangle")
        } else if !searchService.results.isEmpty {
            resultsList
                .opacity(searchService.isLoading ? 0.55 : 1)
        } else if searchService.isLoading {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Searching…")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        } else if searchService.query.trimmingCharacters(in: .whitespaces).count >= 2 {
            statusLine("No results", symbol: "magnifyingglass")
        }
    }

    private func statusLine(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 11))
            .foregroundColor(.secondary)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
    }

    /// Sized to the results: up to 4 rows visible, scroll for the rest.
    private var resultsList: some View {
        let visible = min(searchService.results.count, Self.visibleRows)
        return VStack(spacing: 0) {
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(searchService.results) { item in
                        ResultRowView(
                            result: item,
                            onPlayNow: { onPlayNow(item) },
                            onPlayNext: { onPlayNext(item) },
                            onAddToQueue: { onAddToQueue(item) }
                        )
                        .frame(height: Self.rowHeight)
                    }
                }
            }
            .scrollIndicators(.visible)
            .frame(height: CGFloat(visible) * Self.rowHeight)
        }
    }
}
