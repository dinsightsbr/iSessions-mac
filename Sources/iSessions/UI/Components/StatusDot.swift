import SwiftUI

/// Connection state as a small dot (a spinner while refreshing), in a fixed frame so rows never shift.
struct StatusDot: View {
    let state: ConnectionState

    var body: some View {
        ZStack {
            if case .refreshing = state {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.6)
            } else {
                Circle()
                    .fill(Theme.color(for: state))
                    .frame(width: 6, height: 6)
            }
        }
        .frame(width: 12, height: 12)
        .help(state.detail ?? state.label)
        .accessibilityLabel(state.label)
    }
}
