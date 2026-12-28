import SwiftUI

/// Your name for the form, the recent-photos recovery screen, and the account.
struct SettingsView: View {
    @EnvironmentObject private var app: AppModel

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
                Text("Printed on the claim form. Your first name fills in Names on each new receipt.")
            }
            .listRowBackground(Theme.surface)

            Section {
                NavigationLink(value: Route.recentPhotos) {
                    Text("Recent photos")
                }
            } header: {
                Text("Lost a scan?")
            } footer: {
                Text("Photos are kept for a month. Tap one to fill in its receipt again.")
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
                    Text("Receipts are kept for a year and photos for a month, then deleted. Deleting your account removes them all straight away.")
                    if let error {
                        Text(error).foregroundStyle(Theme.danger)
                    }
                }
            }
            .disabled(busy)
            .listRowBackground(Theme.surface)

            Section {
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
            Text("Your receipts and photos are deleted with it. This can't be undone.")
        }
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

/// Recovery: the newest photos (kept for a month). Tapping one opens the review screen with
/// that photo attached, e.g. if a save failed or a receipt was deleted by mistake.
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
            Text("No photos stored. Photos are kept for a month.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.onGroundMuted)
                .padding(32)
        } else {
            ScrollView {
                Text("Tap a photo to fill in its receipt again. Photos are kept for a month.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.onGroundMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(photos) { photo in
                        Button {
                            app.review = .stored(path: photo.name)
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
