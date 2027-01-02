import StoreKit
import SwiftUI

/// The plan screen: what the yearly plan costs and includes, with the button that starts it.
/// As a `wall` it is the whole app for a signed-in account without the plan; otherwise it is a
/// sheet opened from Settings.
struct PlanView: View {
    /// True when there is nothing behind this screen to go back to.
    var wall = false

    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var plan: PlanStore
    @Environment(\.dismiss) private var dismiss

    @State private var busy = false
    @State private var message: String?
    @State private var managing = false
    @State private var confirmDelete = false

    private let benefits = [
        "Scan receipts and have the date and amount read for you",
        "Export each month as an Excel claim form and a PDF of the photos",
        "Your receipts on any iPhone you sign in on"
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    LogoMark(size: 72)
                    Text("SlipHappens Yearly")
                        .font(.title2.weight(.bold))
                        .padding(.top, 14)
                    Text(headline)
                        .font(.headline)
                        .foregroundStyle(Theme.link)
                        .multilineTextAlignment(.center)
                        .padding(.top, 6)

                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(benefits, id: \.self) { benefit in
                            Label {
                                Text(benefit)
                            } icon: {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.bold))
                                    .foregroundStyle(Theme.save)
                            }
                        }
                    }
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
                    .padding(.top, 24)

                    action
                        .padding(.top, 24)

                    if let message = message ?? plan.problem {
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(Theme.danger)
                            .multilineTextAlignment(.center)
                            .padding(.top, 12)
                    }

                    Text(smallPrint)
                        .font(.footnote)
                        .foregroundStyle(Theme.onGroundMuted)
                        .multilineTextAlignment(.center)
                        .padding(.top, 16)

                    Button("Restore purchases") {
                        Task { await restore() }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.link)
                    .frame(minHeight: 44)
                    .padding(.top, 8)

                    HStack(spacing: 20) {
                        if let url = AppConfig.termsURL {
                            Link("Terms of use", destination: url)
                        }
                        if let url = AppConfig.privacyPolicyURL {
                            Link("Privacy policy", destination: url)
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.link)
                    .padding(.top, 4)

                    if wall { accountLinks }
                }
                .foregroundStyle(Theme.onGround)
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.ground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !wall {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
            }
        }
        .disabled(busy)
        .task { await plan.loadOffer() }
        .manageSubscriptionsSheet(isPresented: $managing)
        .confirmationDialog("Delete your account?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete account", role: .destructive) {
                Task { await deleteAccount() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your receipts and photos are deleted with it. This can't be undone. A paid plan isn't cancelled by this: cancel it in the App Store.")
        }
    }

    /// The way out for someone who doesn't want the plan: another account, or none at all.
    private var accountLinks: some View {
        VStack(spacing: 2) {
            Text("Signed in as \(app.email)")
                .font(.footnote)
                .foregroundStyle(Theme.onGroundMuted)
            HStack(spacing: 24) {
                Button("Sign out") {
                    Task { await app.signOut() }
                }
                Button("Delete account") { confirmDelete = true }
                    .foregroundStyle(Theme.danger)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.link)
            .frame(minHeight: 44)
        }
        .padding(.top, 20)
    }

    private var headline: String {
        if plan.state.isActive { return plan.state.name }
        if let offer = plan.offer { return offer.headline }
        return plan.offerUnavailable ? "The price couldn't be loaded" : "Loading the price"
    }

    private var smallPrint: String {
        if plan.state.isActive { return plan.state.detail }
        let withoutPlan = "Receipts you have already saved are kept, and open again once the plan is active."
        guard let offer = plan.offer else { return withoutPlan }
        return offer.terms + " " + withoutPlan
    }

    /// The main button: start the plan, try loading it again, or manage a plan that is running.
    @ViewBuilder
    private var action: some View {
        if plan.problem != nil {
            // This Apple ID has paid; the server just hasn't confirmed it. Buying again isn't the answer.
            Button {
                Task { await retry() }
            } label: {
                if busy {
                    ProgressView().tint(Theme.onAction)
                } else {
                    Text("Try again")
                }
            }
            .buttonStyle(ActionButtonStyle())
        } else if plan.state == .complimentary {
            // Nothing to buy or manage.
            Button("Done") { dismiss() }
                .buttonStyle(ActionButtonStyle())
        } else if plan.state.isActive {
            Button("Manage or cancel") { managing = true }
                .buttonStyle(ActionButtonStyle())
        } else if let offer = plan.offer {
            Button {
                Task { await buy() }
            } label: {
                if busy {
                    ProgressView().tint(Theme.onAction)
                } else {
                    Text(offer.buttonTitle)
                }
            }
            .buttonStyle(ActionButtonStyle())
        } else if plan.offerUnavailable {
            Button("Try again") {
                Task { await plan.loadOffer() }
            }
            .buttonStyle(ActionButtonStyle())
        } else {
            ProgressView()
                .frame(minHeight: 54)
        }
    }

    private func buy() async {
        busy = true
        message = nil
        do {
            if try await plan.buy() { dismiss() }
        } catch let failure {
            message = planMessage(for: failure)
        }
        busy = false
    }

    private func retry() async {
        busy = true
        message = nil
        await plan.refresh()
        busy = false
    }

    private func deleteAccount() async {
        busy = true
        message = nil
        do {
            try await app.deleteAccount()
        } catch let failure {
            message = userMessage(for: failure)
        }
        busy = false
    }

    private func restore() async {
        busy = true
        message = nil
        do {
            if try await plan.restore() {
                dismiss()
            } else {
                message = "No plan was found for the Apple ID on this iPhone."
            }
        } catch let failure {
            message = planMessage(for: failure)
        }
        busy = false
    }

    private func planMessage(for error: Error) -> String {
        if let error = error as? AppError { return error.message }
        return "The App Store couldn't be reached. Check your internet and try again."
    }
}
