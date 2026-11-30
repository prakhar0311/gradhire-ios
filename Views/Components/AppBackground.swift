import SwiftUI

// MARK: - App Background

/// The screen background: a flat warm off-white in light mode; in dark mode
/// near-black with a very faint, still accent tint at the top. Fills the
/// whole screen, behind the safe areas.
struct AppBackground: View {

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        AppTheme.background
            .overlay(alignment: .top) {
                if colorScheme == .dark {
                    LinearGradient(
                        colors: [AppTheme.accent.opacity(0.07), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 320)
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
