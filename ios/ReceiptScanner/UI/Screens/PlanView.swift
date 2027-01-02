import StoreKit
import SwiftUI

/// The plan screen: what the yearly plan costs and includes, with the button that starts it.
/// Opens when someone without the plan tries to add a receipt, and from Settings.
struct PlanView: View {
    @EnvironmentObject private var plan: PlanStore
    @Environment(\.dismiss) private var dismiss

    @State private var busy = false
    @State private var message: String?
    @State private var managing = false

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

                    if let message {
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
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .disabled(busy)
        .task { await plan.loadOffer() }
        .manageSubscriptionsSheet(isPresented: $managing)
    }

    private var headline: String {
        if plan.state.isActive { return plan.state.name }
        if let offer = plan.offer { return offer.headline }
        return plan.offerUnavailable ? "The price couldn't be loaded" : "Loading the price"
    }

    private var smallPrint: String {
        if plan.state.isActive { return plan.state.detail }
        let withoutPlan = "Without the plan you can still see, export and delete the receipts you have saved."
        guard let offer = plan.offer else { return withoutPlan }
        return offer.terms + " " + withoutPlan
    }

    /// The main button: start the plan, try loading it again, or manage a plan that is running.
    @ViewBuilder
    private var action: some View {
        if plan.state == .complimentary {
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
