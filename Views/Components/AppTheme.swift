import SwiftUI
import UIKit
import Combine

// MARK: - App Theme (design tokens)

/// Every color in the app, each with a light and a dark value. Views use
/// these names only, never raw colors, so both themes stay consistent.
///
/// Text colors meet WCAG AA (4.5:1) on `background` and `surface` in both
/// themes, and so does each accent/status color on its `…Soft` tint.
nonisolated enum AppTheme {

    // MARK: Surfaces

    /// Screen background: warm off-white / near-black
    static let background = dynamic(light: 0xF7F6F3, dark: 0x111114)
    /// Cards, sheets and raised surfaces
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x1B1B20)
    /// Chips, inputs, tracks and skeletons
    static let surfaceMuted = dynamic(light: 0xEFEDE8, dark: 0x24242A)
    /// Hairline borders and dividers
    static let border = dynamic(light: 0xE3E0DA, dark: 0x2C2C33)
    /// Soft card shadow in light mode; none in dark mode
    static let shadow = Color(UIColor { $0.userInterfaceStyle == .dark ? .clear : UIColor.black.withAlphaComponent(0.06) })

    /// The moving highlight on loading skeletons
    static let shimmer = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor.white.withAlphaComponent(0.05) : UIColor.white.withAlphaComponent(0.7) })

    // MARK: Text

    static let textPrimary = dynamic(light: 0x1C1B22, dark: 0xF2F2F5)
    static let textSecondary = dynamic(light: 0x57555F, dark: 0xB0AFBA)
    /// The faintest readable text (captions, hints); still AA
    static let textTertiary = dynamic(light: 0x6B6975, dark: 0xA09FAB)

    // MARK: Accent

    /// The brand's deep indigo-violet: primary actions and key highlights only
    static let accent = dynamic(light: 0x4F3CC9, dark: 0xA497FF)
    static let accentSoft = dynamic(light: 0xEDECFA, dark: 0x312F44)
    /// Text and icons on an `accent` fill
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x15131C)

    // MARK: Status

    static let success = dynamic(light: 0x0B7A5C, dark: 0x43D1A9)
    static let successSoft = dynamic(light: 0xE7F2EF, dark: 0x213836)
    static let warning = dynamic(light: 0x8F5B00, dark: 0xF2B740)
    static let warningSoft = dynamic(light: 0xF4EFE6, dark: 0x3D3425)
    static let danger = dynamic(light: 0xC0362C, dark: 0xFF8178)
    static let dangerSoft = dynamic(light: 0xF9EBEA, dark: 0x3F2B2E)
    static let teal = dynamic(light: 0x0A7468, dark: 0x3FCFBF)
    static let tealSoft = dynamic(light: 0xE6F1F0, dark: 0x213839)
    static let blue = dynamic(light: 0x2B59C3, dark: 0x7FA6FF)
    static let blueSoft = dynamic(light: 0xEAEEF9, dark: 0x2B3144)

    // MARK: Solid Fills (white text on top)

    /// System-drawn controls that always use white text, like swipe
    /// actions: the deep light-theme colors in both themes (all 4.5:1+ with white)
    static let solidAccent = Color(UIColor(hex: 0x4F3CC9))
    static let solidTeal = Color(UIColor(hex: 0x0A7468))
    static let solidBlue = Color(UIColor(hex: 0x2B59C3))
    static let solidWarning = Color(UIColor(hex: 0x8F5B00))
    static let solidDanger = Color(UIColor(hex: 0xC0362C))
    /// Text on the solid fills
    static let onSolid = Color.white

    // MARK: Resume Paper

    /// The resume PDF and its placeholders: always white paper, whatever the theme
    static let paper = Color.white
    /// Text drawn on `paper` (placeholders): dark gray in both themes
    static let paperText = Color(UIColor(hex: 0x57555F))
    /// Small labels over the PDF ("Tap to enlarge"): dark chip, white text
    static let paperBadge = Color(UIColor.black.withAlphaComponent(0.65))
    static let onPaperBadge = Color.white

    // MARK: Brand

    /// The logo mark only (Welcome, app icon style); not for buttons
    static let brandGradient = LinearGradient(
        colors: [Color(hex: 0x5B3FE0), Color(hex: 0x14B8A6)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    /// Icons on `brandGradient`
    static let onBrand = Color.white

    // MARK: Scores

    /// Match and resume scores: strong, fair, needs work
    static func scoreColor(_ score: Int) -> Color {
        switch score {
        case 85...: return success
        case 65..<85: return accent
        default: return warning
        }
    }

    static func scoreSoftColor(_ score: Int) -> Color {
        switch score {
        case 85...: return successSoft
        case 65..<85: return accentSoft
        default: return warningSoft
        }
    }

    // MARK: Helpers

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

nonisolated private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

nonisolated private extension Color {
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}

// MARK: - Shared Styles

extension View {

    /// A card: solid surface, hairline border, soft shadow in light mode
    func card(padding: CGFloat = 16, cornerRadius: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(AppTheme.border, lineWidth: 0.5)
            )
            .shadow(color: AppTheme.shadow, radius: 8, y: 2)
    }

    /// Small uppercase label above a section ("NEW MATCHES FOR YOU")
    func sectionLabelStyle() -> some View {
        self
            .font(.caption.weight(.semibold))
            .tracking(0.8)
            .foregroundColor(AppTheme.textTertiary)
    }
}

/// The one primary action on a screen: solid accent
struct PrimaryButtonStyle: ButtonStyle {
    var fullWidth = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundColor(AppTheme.onAccent)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.vertical, 15)
            .padding(.horizontal, 24)
            .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// Secondary actions: accent text on a soft accent tint
struct SecondaryButtonStyle: ButtonStyle {
    var fullWidth = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundColor(AppTheme.accent)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.vertical, 12)
            .padding(.horizontal, 24)
            .background(AppTheme.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

// MARK: - Theme

/// Light or Dark (no "follow the iPhone" option).
enum AppAppearance: String {
    case light, dark

    var colorScheme: ColorScheme { self == .dark ? .dark : .light }
    var interfaceStyle: UIUserInterfaceStyle { self == .dark ? .dark : .light }
}

/// The app's theme. Light by default; guests start in Light every launch.
/// A signed-in user's choice is kept on this device and restored on launch,
/// and forgotten on sign-out.
final class ThemeStore: ObservableObject {

    static let shared = ThemeStore()

    @Published private(set) var appearance: AppAppearance

    private static let savedKey = "appearance_signed_in"
    private let defaults: UserDefaults
    private var isSignedIn = false
    private var hasSession = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // While the stored session is read at launch: the saved choice (only
        // a signed-in user has one), so a dark theme doesn't flash light
        appearance = defaults.string(forKey: Self.savedKey).flatMap(AppAppearance.init) ?? .light
    }

    func sessionChanged(to phase: AppSession.Phase) {
        switch phase {
        case .launching:
            break
        case .signedIn:
            isSignedIn = true
            hasSession = true
            if let saved = defaults.string(forKey: Self.savedKey).flatMap(AppAppearance.init) {
                appearance = saved
            } else {
                // A choice made as a guest carries into the account
                defaults.set(appearance.rawValue, forKey: Self.savedKey)
            }
        case .welcome, .guest:
            // Launch or sign-out: back to Light. Welcome → guest keeps a
            // choice the guest just made.
            if isSignedIn || !hasSession {
                defaults.removeObject(forKey: Self.savedKey)
                appearance = .light
            }
            isSignedIn = false
            hasSession = true
        }
    }

    func toggle() {
        appearance = appearance == .dark ? .light : .dark
        if isSignedIn { defaults.set(appearance.rawValue, forKey: Self.savedKey) }
        Telemetry.log(.themeChanged(theme: appearance == .dark ? .dark : .light))
    }
}

/// Applied once at the app root: every screen and sheet follows the theme
/// at once. The window style also covers what UIKit presents (share sheet,
/// Safari, file picker, alerts).
struct AppearanceModifier: ViewModifier {

    @ObservedObject private var theme = ThemeStore.shared

    func body(content: Content) -> some View {
        content
            .preferredColorScheme(theme.appearance.colorScheme)
            .onChange(of: theme.appearance, initial: true) { _, appearance in
                for scene in UIApplication.shared.connectedScenes {
                    for window in (scene as? UIWindowScene)?.windows ?? [] {
                        window.overrideUserInterfaceStyle = appearance.interfaceStyle
                    }
                }
            }
    }
}

/// Sun/moon button that flips between Light and Dark (Welcome and the
/// Resume tab, top left).
struct ThemeToggleButton: View {

    @ObservedObject private var theme = ThemeStore.shared

    var body: some View {
        let isDark = theme.appearance == .dark
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.easeInOut(duration: 0.25)) { theme.toggle() }
        } label: {
            Image(systemName: isDark ? "sun.max.fill" : "moon.fill")
                .font(.body.weight(.semibold))
                .foregroundColor(AppTheme.accent)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(isDark ? "Switch to light mode" : "Switch to dark mode")
    }
}
