import SwiftUI
import UIKit

/// Every colour and typeface in the app. Screens only use these names, so changing the colour
/// scheme means changing the hex values in this file and nothing else.
///
/// The scheme is "Till": a dark counter with a bright slip on it. The receipt is the only light
/// thing on screen, so the colours come in two sets: those that sit on the dark ground and those
/// that sit on the paper. The app is always dark (UIUserInterfaceStyle in project.yml).
enum Theme {
    // MARK: On the ground

    /// The screen behind everything.
    static let ground = Color(hex: 0x16181B)
    /// Sheets, text boxes and grouped rows: one step lighter than the ground.
    static let surface = Color(hex: 0x1F2226)
    static let onGround = Color(hex: 0xF4F4F2)
    static let onGroundMuted = Color(hex: 0xA3A7AD)
    /// Borders of text boxes and the line under a month heading.
    static let onGroundRule = Color(hex: 0x4A4F56)
    /// Hairlines between list rows.
    static let hairline = Color(hex: 0x2E3237)
    /// Links and toolbar icons.
    static let link = Color(hex: 0x7BD896)
    static let danger = Color(hex: 0xFF8A80)

    // MARK: On the paper

    /// The receipt slip.
    static let paper = Color(hex: 0xFAFAF7)
    static let ink = Color(hex: 0x121416)
    static let inkMuted = Color(hex: 0x5A5E63)
    /// The slip's border, its dashed dividers and the outline of suggestion chips.
    static let rule = Color(hex: 0xC4C6C3)
    /// Fields that still need filling in, and suggestion chips.
    static let accent = Color(hex: 0x156C33)
    /// Text boxes on the slip: a shade whiter than the paper, so they read as somewhere to type.
    static let field = Color(hex: 0xFFFFFF)

    // MARK: Actions

    /// Save, and the main action on each screen (Scan, Sign in, Export). Also the slip in the logo.
    static let save = Color(hex: 0x2FBF5F)
    static let onSave = Color(hex: 0x0B1F12)
    static let action = save
    static let onAction = onSave
}

/// Monospace styles used on the paper receipt. Built on text styles so they follow Dynamic Type.
enum ReceiptFont {
    static let body = Font.system(.subheadline, design: .monospaced)
    static let small = Font.system(.footnote, design: .monospaced)
    static let heading = Font.system(.headline, design: .monospaced).weight(.bold)
    static let total = Font.system(.body, design: .monospaced).weight(.bold)
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(UIColor(hex: hex))
    }
}

/// The filled capsule used for the main action on a screen.
struct ActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ActionLabel(configuration: configuration)
    }

    /// A view of its own so it can read whether the button is enabled.
    private struct ActionLabel: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.onAction)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Theme.action, in: Capsule())
                .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
        }
    }
}
