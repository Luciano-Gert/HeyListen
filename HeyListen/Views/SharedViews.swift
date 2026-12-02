import SwiftUI
import AppKit

/// A 16:9 video thumbnail loaded through `NetworkGateway` (allowlisted and cached), with a
/// placeholder while it loads or when there is no image.
struct VideoThumbnail: View {
    let url: URL?
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
    /// Symbol drawn on the placeholder; `nil` for a plain tile.
    var placeholderSymbol: String? = nil
    var placeholderSymbolSize: CGFloat = 14

    @State private var image: NSImage?

    /// YouTube's medium-quality thumbnail for a video.
    static func url(forVideoId videoId: String) -> URL? {
        videoId.isEmpty ? nil : URL(string: "https://i.ytimg.com/vi/\(videoId)/mqdefault.jpg")
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(16 / 9, contentMode: .fill)
            } else {
                Rectangle()
                    .fill(Color.secondary.opacity(0.12))
                    .overlay {
                        if let placeholderSymbol {
                            Image(systemName: placeholderSymbol)
                                .font(.system(size: placeholderSymbolSize))
                                .foregroundColor(.secondary.opacity(0.55))
                        }
                    }
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .task(id: url) {
            guard let url else {
                image = nil
                return
            }
            image = await NetworkGateway.shared.loadImage(from: url)
        }
    }
}

extension View {
    /// List-row hover: tracks the pointer and adds a faint highlight behind the row.
    func hoverableRow(_ isHovering: Binding<Bool>) -> some View {
        self
            .background(isHovering.wrappedValue ? Color.secondary.opacity(0.06) : Color.clear)
            .contentShape(Rectangle())
            .onHover { h in
                withAnimation(.easeInOut(duration: 0.1)) { isHovering.wrappedValue = h }
            }
    }
}

extension PlayerState.ConnectionState {
    /// Status dot color, shared by the header and Settings.
    var color: Color {
        switch self {
        case .connected:    return Color(red: 0.2, green: 0.78, blue: 0.35)
        case .connecting:   return .orange
        case .disconnected: return Color(NSColor.systemRed)
        }
    }
}

extension NSApplication {
    /// Quits the app, noting in the log where Quit was chosen.
    func quit(from source: String) {
        AppLog.info("App", "Quit selected from \(source)")
        terminate(nil)
    }
}
