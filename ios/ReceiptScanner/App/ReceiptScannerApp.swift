import SwiftUI

@main
struct ReceiptScannerApp: App {
    @StateObject private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(app.plan)
                .tint(Theme.link)
                // The Till scheme is dark only: a dark counter with a bright slip on it.
                .preferredColorScheme(.dark)
        }
    }
}

/// Chooses between sign-in, the plan screen and the receipts list, and shows the update notice
/// over any of them.
struct RootView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var plan: PlanStore
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Theme.ground.ignoresSafeArea()
            switch app.phase {
            case .notConfigured:
                NotConfiguredView()
            case .signedOut:
                SignInView()
            case .signedIn:
                // The app opens for an account with the plan or with free access. Anyone else
                // gets the plan screen, with a way to sign out or delete the account.
                switch plan.state {
                case .checking:
                    CheckingPlanView()
                case .inactive:
                    PlanView(wall: true)
                case .active, .complimentary:
                    HomeView()
                }
            }
            if let update = app.update {
                UpdateNotice(update: update)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: app.update)
        .task { await app.checkForUpdate() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await app.checkForUpdate() }
                // A plan may have renewed, lapsed or been bought on another device meanwhile.
                Task { await plan.refresh() }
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
            ReviewView(input: input, api: app.api, defaultNames: app.firstName)
        }
        .sheet(isPresented: $app.showPlan) {
            PlanView()
        }
    }
}

/// Shown for the moment it takes to hear from the App Store and the server about the plan.
struct CheckingPlanView: View {
    var body: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text("Checking your plan…")
                .font(.subheadline)
                .foregroundStyle(Theme.onGroundMuted)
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
