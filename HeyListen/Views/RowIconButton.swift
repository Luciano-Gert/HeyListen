import SwiftUI

/// Small round icon button used on the right side of list rows (search results and Up Next),
/// so both lists share exactly the same look.
struct RowIconButton: View {
    let symbol: String
    let help: String
    var tint: Color? = nil
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(tint ?? .primary.opacity(0.75))
                .frame(width: 24, height: 24)
                .background(Circle().fill((tint ?? Color.secondary).opacity(isHovering ? 0.2 : 0.1)))
                .contentShape(Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { isHovering = $0 }
    }
}
