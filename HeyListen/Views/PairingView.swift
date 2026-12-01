import SwiftUI

public struct PairingView: View {
    public let pairingService: PairingService
    public let onQuit: () -> Void
    public let onPaired: (LoungeCredentials) -> Void

    @State private var codeInput: String = ""
    @State private var isPairing: Bool = false
    @State private var errorMessage: String?
    @FocusState private var isCodeFieldFocused: Bool

    public init(
        pairingService: PairingService = .shared,
        onQuit: @escaping () -> Void = {},
        onPaired: @escaping (LoungeCredentials) -> Void
    ) {
        self.pairingService = pairingService
        self.onQuit = onQuit
        self.onPaired = onPaired
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header
            VStack(spacing: 5) {
                Image(systemName: "tv.and.mediabox")
                    .font(.system(size: 20))
                    .foregroundColor(.secondary)

                Text("Connect to Apple TV")
                    .font(.system(size: 14, weight: .semibold))

                Text("On your Apple TV, open YouTube › Settings › Link with TV code.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)

            Divider()
                .padding(.vertical, 14)
                .padding(.horizontal, 24)

            // Code input
            VStack(spacing: 10) {
                TextField("Enter TV code", text: $codeInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 15, weight: .regular, design: .monospaced))
                    .multilineTextAlignment(.center)
                    .frame(width: 180)
                    .disabled(isPairing)
                    .focused($isCodeFieldFocused)
                    .onSubmit { submitPairing() }

                if let error = errorMessage {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 20)
                }

                Button {
                    submitPairing()
                } label: {
                    if isPairing {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Connecting…")
                        }
                        .frame(width: 120)
                    } else {
                        Text("Link TV")
                            .frame(width: 120)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(isPairing || normalizedCode.count < 6)
            }
            .padding(.bottom, 16)

            Divider()

            HStack {
                Spacer()
                Button(action: onQuit) {
                    Label("Quit", systemImage: "power")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: 300)
        .onAppear { isCodeFieldFocused = true }
    }

    private var normalizedCode: String {
        codeInput.filter(\.isNumber)
    }

    private func submitPairing() {
        guard !isPairing && normalizedCode.count >= 6 else { return }

        let code = codeInput
        codeInput = ""   // clear from memory/UI immediately
        errorMessage = nil
        isPairing = true

        Task {
            do {
                let credentials = try await pairingService.pairWithCode(code)
                await MainActor.run {
                    isPairing = false
                    onPaired(credentials)
                }
            } catch {
                await MainActor.run {
                    isPairing = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}
