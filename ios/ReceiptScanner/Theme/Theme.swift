import SwiftUI
import UIKit

/// Every colour and typeface in the app. Screens only use these names, so changing the colour
/// scheme means changing the hex values in this file and nothing else.
enum Theme {
    /// The screen behind everything.
    static let ground = dynamic(light: 0xEFEBE3, dark: 0x151513)
    /// The receipt slip, cards and sheets.
    static let paper = dynamic(light: 0xFFFDF8, dark: 0x22211E)
    static let ink = dynamic(light: 0x1F1E1B, dark: 0xECEAE3)
    static let inkMuted = dynamic(light: 0x5F5E58, dark: 0xA3A199)
    /// Borders on the slip and the dashed dividers.
    static let rule = dynamic(light: 0xB4B2A9, dark: 0x55544F)
    /// Hairlines between list rows.
    static let hairline = dynamic(light: 0xD3D1C7, dark: 0x3A3935)
    /// Links, toolbar icons and fields that still need filling in.
    static let accent = dynamic(light: 0x185FA5, dark: 0x85B7EB)
    /// The Save button. Same in light and dark so it always reads as "save".
    static let save = Color(hex: 0x3B6D11)
    static let onSave = Color.white
    static let danger = dynamic(light: 0xA32D2D, dark: 0xF09595)
    /// The main action button (Scan, Sign in, Export).
    static let action = ink
    static let onAction = paper

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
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
