import SwiftUI

/// Icon-only toolbar button used in the popover header (Settings, Quit, …).
/// Settings uses `slider.horizontal.3` rather than a gear: a gear's teeth always read heavier and
/// off-center next to the thin power glyph, while sliders share its stroke weight. Sizes are tuned
/// so both glyphs have the same optical height on the same center line.
/// Fixed square hit area, identical symbol weight/size and a subtle hover background,
/// so neighbouring buttons line up and read as one set.
struct HeaderIconButton: View {
    let symbol: String
    let help: String
    /// Point size tuned per symbol so different glyphs look the same optical size.
    var pointSize: CGFloat = 13
    var weight: Font.Weight = .medium
    /// Optical correction for glyphs whose visual center isn't their geometric center.
    var verticalNudge: CGFloat = 0
    let action: () -> Void

    static let size: CGFloat = 26
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: pointSize, weight: weight))
                .symbolRenderingMode(.monochrome)
                .offset(y: verticalNudge)
                .foregroundColor(isHovering ? .primary : .secondary)
                .frame(width: Self.size, height: Self.size)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.secondary.opacity(isHovering ? 0.14 : 0))
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { h in withAnimation(.easeInOut(duration: 0.12)) { isHovering = h } }
    }
}
