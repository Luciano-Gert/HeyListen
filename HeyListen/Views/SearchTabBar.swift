import SwiftUI
import AppKit

/// One block that is both the tab switcher and the search field.
///
/// - Search mode:  the magnifier segment is expanded into the search field; "Up Next" is a compact pill.
/// - Up Next mode: the search field collapses back into a small magnifier button; "Up Next" expands.
///
/// Clicking the magnifier grows it into the field (and focuses it); clicking the pill collapses it.
/// The width changes are animated by the caller's `withAnimation` on `mode`.
struct SearchTabBar: View {
    enum Mode { case search, upNext }

    let mode: Mode
    let upNextCount: Int
    @Bindable var searchService: SearchService
    let onSelect: (Mode) -> Void

    @FocusState private var isFieldFocused: Bool

    private static let height: CGFloat = 30
    private static let compactSearchWidth: CGFloat = 34

    var body: some View {
        HStack(spacing: 4) {
            searchSegment
            upNextSegment
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.secondary.opacity(0.1))
        )
    }

    // MARK: Search segment (magnifier ↔ field)

    private var searchSegment: some View {
        let active = mode == .search
        return HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(active ? .secondary : .primary.opacity(0.7))

            if active {
                TextField("Search YouTube…", text: $searchService.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($isFieldFocused)
                    .onSubmit { searchService.searchNow() }
                    .onAppear { isFieldFocused = true }
                    .transition(.opacity)

                if searchService.isLoading {
                    ProgressView().controlSize(.mini)
                        .transition(.opacity)
                }

                if !searchService.query.isEmpty {
                    Button {
                        searchService.query = ""
                        isFieldFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.plain)
                    .help("Clear search")
                    .transition(.opacity)
                }
            }
        }
        .padding(.horizontal, active ? 10 : 0)
        .frame(height: Self.height)
        .frame(minWidth: Self.compactSearchWidth,
               maxWidth: active ? .infinity : Self.compactSearchWidth)
        .background(segmentBackground(active: active))
        .contentShape(Rectangle())
        .onTapGesture { if !active { onSelect(.search) } }
        .help(active ? "" : "Search")
    }

    // MARK: Up Next segment (compact pill ↔ full tab)

    private var upNextSegment: some View {
        let active = mode == .upNext
        return HStack(spacing: 5) {
            Image(systemName: "list.bullet")
                .font(.system(size: 11, weight: .semibold))
            if active {
                Text("Up Next")
                    .font(.system(size: 12, weight: .semibold))
                    .fixedSize()
                    .transition(.opacity)
            }
            if upNextCount > 0 {
                Text("\(upNextCount)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.accentColor))
            }
        }
        .foregroundColor(active ? .primary : .primary.opacity(0.7))
        .padding(.horizontal, 11)
        .frame(height: Self.height)
        .frame(maxWidth: active ? .infinity : nil)
        .fixedSize(horizontal: !active, vertical: false)
        .background(segmentBackground(active: active))
        .contentShape(Rectangle())
        .onTapGesture { if !active { onSelect(.upNext) } }
        .help(active ? "" : "Up Next")
    }

    private func segmentBackground(active: Bool) -> some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(Color(NSColor.controlBackgroundColor))
            .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
            .opacity(active ? 1 : 0)
    }
}
