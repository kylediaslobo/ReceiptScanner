import SwiftUI

/// The notice shown over the app when a newer version exists: Update goes to the App Store (or
/// TestFlight for a test build), Later closes it until the app is next opened.
struct UpdateNotice: View {
    let update: AvailableUpdate

    @EnvironmentObject private var app: AppModel
    @Environment(\.openURL) private var openURL

    private var message: String {
        if let version = update.version {
            return "Version \(version) of SlipHappens is ready. Update to get the latest fixes and features."
        }
        return "A newer version of SlipHappens is ready. Update to get the latest fixes and features."
    }

    var body: some View {
        ZStack {
            // Dims the screen behind and keeps taps from reaching it.
            Theme.ground.opacity(0.8)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {}

            VStack(spacing: 0) {
                LogoMark(size: 56)
                Text("Update available")
                    .font(.title3.weight(.semibold))
                    .padding(.top, 14)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Theme.onGroundMuted)
                    .multilineTextAlignment(.center)
                    .padding(.top, 6)

                Button("Update") {
                    openURL(update.url)
                    app.dismissUpdate()
                }
                .buttonStyle(ActionButtonStyle())
                .padding(.top, 20)

                Button("Later") { app.dismissUpdate() }
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .padding(.top, 4)
            }
            .foregroundStyle(Theme.onGround)
            .padding(24)
            .frame(maxWidth: 340)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.onGroundRule, lineWidth: 1))
            .padding(24)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
        .transition(.opacity)
    }
}
