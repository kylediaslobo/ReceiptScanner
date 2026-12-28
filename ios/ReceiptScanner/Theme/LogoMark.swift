import SwiftUI

/// The app's mark: a till slip with a tick on it. Drawn in code so it stays sharp at any size.
/// The app icon (Assets.xcassets/AppIcon) is the same drawing; see ios/scripts/make-icon.py.
struct LogoMark: View {
    var size: CGFloat = 120

    var body: some View {
        ZStack {
            Slip().fill(Theme.save)
            Tick().stroke(
                Theme.ground,
                style: StrokeStyle(lineWidth: size * 7 / 120, lineCap: .round, lineJoin: .round)
            )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// Maps a point on the 120 by 120 drawing grid into `rect`.
    private static func point(_ x: CGFloat, _ y: CGFloat, in rect: CGRect) -> CGPoint {
        let scale = min(rect.width, rect.height) / 120
        return CGPoint(x: rect.minX + x * scale, y: rect.minY + y * scale)
    }

    /// A slip of paper with a torn, zigzag bottom edge.
    private struct Slip: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: LogoMark.point(38, 22, in: rect))
            path.addLine(to: LogoMark.point(82, 22, in: rect))
            path.addLine(to: LogoMark.point(82, 94, in: rect))
            // Eight teeth, each 5.5 wide, back along the bottom edge.
            for tooth in 1...8 {
                let x = 82 - CGFloat(tooth) * 5.5
                path.addLine(to: LogoMark.point(x, tooth % 2 == 1 ? 89 : 94, in: rect))
            }
            path.closeSubpath()
            return path
        }
    }

    private struct Tick: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: LogoMark.point(47, 55, in: rect))
            path.addLine(to: LogoMark.point(56.5, 64.5, in: rect))
            path.addLine(to: LogoMark.point(74, 45, in: rect))
            return path
        }
    }
}
