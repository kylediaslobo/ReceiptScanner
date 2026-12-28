import SwiftUI

@main
struct ReceiptScannerApp: App {
    @StateObject private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .tint(Theme.link)
                // The Till scheme is dark only: a dark counter with a bright slip on it.
                .preferredColorScheme(.dark)
        }
    }
}

/// Chooses between sign-in and the receipts list.
struct RootView: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        ZStack {
            Theme.ground.ignoresSafeArea()
            switch app.phase {
            case .notConfigured:
                NotConfiguredView()
            case .signedOut:
                SignInView()
            case .signedIn:
                HomeView()
            }
        }
    }
}

/// The receipts list with everything that pushes or presents from it.
struct HomeView: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        NavigationStack {
            ReceiptListView()
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .detail(let id):
                        ReceiptDetailView(receiptID: id)
                    case .settings:
                        SettingsView()
                    case .recentPhotos:
                        RecentPhotosView()
                    }
                }
        }
        .fullScreenCover(item: $app.review) { input in
            ReviewView(input: input, api: app.api, defaultNames: app.fullName.firstName)
        }
    }
}

/// Shown when the app was built without a Supabase project, instead of failing on every request.
struct NotConfiguredView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "wrench.and.screwdriver")
                .font(.system(size: 44))
                .foregroundStyle(Theme.onGroundMuted)
            Text("This build isn't set up")
                .font(.title3.weight(.semibold))
            Text("It was built without a Supabase project. Fill in ios/Config.xcconfig and build again.")
                .font(.subheadline)
                .foregroundStyle(Theme.onGroundMuted)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(Theme.onGround)
        .padding(32)
    }
}
