import SwiftUI

/// Your name for the form, the currency, the plan, the monthly reminder, the recent-photos
/// recovery screen, and the account.
struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var plan: PlanStore
    @AppStorage(MonthlyReminder.enabledKey) private var reminderOn = true

    /// True after the reminder was switched on but the phone won't allow notifications.
    @State private var notificationsBlocked = false
    @State private var nameOpen = false
    @State private var nameDraft = ""
    @State private var confirmDelete = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                Button {
                    nameDraft = app.fullName
                    nameOpen = true
                } label: {
                    LabeledContent("Full name", value: app.fullName.isBlank ? "Not set" : app.fullName)
                }
                .foregroundStyle(Theme.onGround)
            } header: {
                Text("Your name")
            } footer: {
                Text("Printed on the claim form. Your first name starts off Names on each new receipt.")
            }
            .listRowBackground(Theme.surface)

            Section {
                Picker("Currency", selection: currency) {
                    ForEach(Currency.all) { option in
                        Text("\(option.name) (\(option.symbol))").tag(option)
                    }
                }
                .pickerStyle(.navigationLink)
            } header: {
                Text("Money")
            } footer: {
                Text("The symbol shown next to amounts, in the app and on exports. Amounts aren't converted.")
            }
            .listRowBackground(Theme.surface)

            Section {
                LabeledContent("Plan", value: plan.state.name)
                if plan.state != .complimentary {
                    Button(plan.state.isActive ? "Manage or cancel" : "See the yearly plan") {
                        app.showPlan = true
                    }
                }
            } header: {
                Text("Plan")
            } footer: {
                Text(plan.state.detail)
            }
            .listRowBackground(Theme.surface)

            Section {
                Toggle("Remind me on the 1st", isOn: $reminderOn)
                    .tint(Theme.save)
            } header: {
                Text("Monthly reminder")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("On the 1st of each month, a reminder to export last month's claim form and photos and to delete the receipts you no longer need. Nothing is deleted for you.")
                    if notificationsBlocked {
                        Text("Notifications are switched off for SlipHappens in the iPhone's Settings, so the reminder will only show when you open the app.")
                    }
                }
            }
            .listRowBackground(Theme.surface)
            .onChange(of: reminderOn) { _, isOn in
                Task {
                    if isOn {
                        notificationsBlocked = !(await MonthlyReminder.schedule())
                    } else {
                        MonthlyReminder.cancel()
                        notificationsBlocked = false
                    }
                }
            }

            Section {
                NavigationLink(value: Route.recentPhotos) {
                    Text("Recent photos")
                }
            } header: {
                Text("Lost a scan?")
            } footer: {
                Text("The newest photos in your account. Tap one to fill in its receipt again.")
            }
            .listRowBackground(Theme.surface)

            Section {
                LabeledContent("Signed in as", value: app.email)
                Button("Sign out") {
                    Task { await app.signOut() }
                }
                Button("Delete account", role: .destructive) {
                    confirmDelete = true
                }
            } header: {
                Text("Account")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Receipts and their photos are kept until you delete them. A deleted receipt's photo is removed within a week. Deleting your account removes everything straight away. It doesn't cancel a paid plan: do that under Plan above.")
                    if let error {
                        Text(error).foregroundStyle(Theme.danger)
                    }
                }
            }
            .disabled(busy)
            .listRowBackground(Theme.surface)

            Section {
                if let url = AppConfig.supportURL {
                    Link("Help and contact", destination: url)
                }
                if let url = AppConfig.privacyPolicyURL {
                    Link("Privacy policy", destination: url)
                }
                LabeledContent("Version", value: AppConfig.version)
            }
            .listRowBackground(Theme.surface)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Theme.ground)
        .navigationTitle("Settings")
        .alert("Your name", isPresented: $nameOpen) {
            TextField("Full name", text: $nameDraft)
                .textInputAutocapitalization(.words)
            Button("Save") {
                if !nameDraft.isBlank { app.setFullName(nameDraft) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("As it should appear on the claim form.")
        }
        .confirmationDialog("Delete your account?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete account", role: .destructive) {
                Task { await deleteAccount() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your receipts and photos are deleted with it. This can't be undone. A paid plan isn't cancelled by this: cancel it in the App Store.")
        }
    }

    private var currency: Binding<Currency> {
        Binding(get: { app.currency }, set: { app.setCurrency($0) })
    }

    private func deleteAccount() async {
        busy = true
        error = nil
        do {
            try await app.deleteAccount()
        } catch let failure {
            error = userMessage(for: failure)
        }
        busy = false
    }
}

/// Recovery: the newest photos in the account. Tapping one opens the review screen with that
/// photo attached, e.g. if a save failed. A photo whose receipt was deleted goes within a week.
struct RecentPhotosView: View {
    @EnvironmentObject private var app: AppModel
    @State private var photos: [StoredImage] = []
    @State private var loading = true
    @State private var error: String?

    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 8)]

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.ground)
            .navigationTitle("Recent photos")
            .navigationBarTitleDisplayMode(.inline)
            .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if loading {
            ProgressView()
        } else if let error {
            Text(error)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.onGround)
                .padding(32)
        } else if photos.isEmpty {
            Text("No photos stored.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.onGroundMuted)
                .padding(32)
        } else {
            ScrollView {
                Text("Tap a photo to fill in its receipt again.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.onGroundMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(photos) { photo in
                        Button {
                            app.open(.stored(path: photo.name))
                        } label: {
                            photoCell(photo)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Receipt photo from \(savedOn(photo))")
                    }
                }
                .padding(12)
            }
        }
    }

    private func photoCell(_ photo: StoredImage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Color.clear
                .aspectRatio(3 / 4, contentMode: .fit)
                .overlay {
                    StoredImageView(path: photo.name, contentMode: .fill)
                }
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            Text(savedOn(photo))
                .font(.footnote)
                .foregroundStyle(Theme.onGroundMuted)
        }
    }

    private func savedOn(_ photo: StoredImage) -> String {
        String(photo.createdAt.prefix(10))
    }

    private func load() async {
        do {
            photos = try await app.api.recentImages()
            error = nil
        } catch let failure {
            if !isCancellation(failure) { error = userMessage(for: failure) }
        }
        loading = false
    }
}
