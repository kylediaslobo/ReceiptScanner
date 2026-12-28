import SwiftUI

/// One saved receipt, read-only, with its photo, Edit and Delete.
struct ReceiptDetailView: View {
    let receiptID: String

    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var receipt: Receipt?
    @State private var loading = true
    @State private var error: String?
    @State private var deleted = false
    @State private var confirmDelete = false
    @State private var showPhoto = false

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.ground)
            .navigationTitle(receipt?.natureOfExpense ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let receipt {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if receipt.imagePath != nil {
                            Button {
                                showPhoto = true
                            } label: {
                                Image(systemName: "photo")
                            }
                            .accessibilityLabel("View photo")
                        }
                        Button("Edit") { app.review = .edit(id: receipt.id) }
                        Button(role: .destructive) {
                            confirmDelete = true
                        } label: {
                            Image(systemName: "trash")
                        }
                        .accessibilityLabel("Delete")
                    }
                }
            }
            // Runs again after an edit is saved, so the slip shows the new values.
            .task(id: app.dataVersion) { await load() }
            .sheet(isPresented: $showPhoto) {
                if let path = receipt?.imagePath {
                    PhotoViewer(source: .stored(path: path))
                }
            }
            .confirmationDialog("Delete this receipt?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    Task { await delete() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("It will be removed from your account. This can't be undone.")
            }
    }

    @ViewBuilder
    private var content: some View {
        if let receipt {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    PaperReceipt(draft: .constant(receipt.draft), editable: false)
                    Text("Saved \(String(receipt.createdAt.prefix(10)))")
                        .font(.footnote)
                        .foregroundStyle(Theme.onGroundMuted)
                        .padding(.horizontal, 4)
                    if let error {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(Theme.danger)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity)
            }
        } else if loading {
            ProgressView()
        } else {
            VStack(spacing: 16) {
                Text(error ?? "This receipt couldn't be loaded.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.onGround)
                Button("Try again") {
                    Task { await load() }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.save)
                .foregroundStyle(Theme.onSave)
            }
            .padding(32)
        }
    }

    private func load() async {
        guard !deleted else { return }
        do {
            receipt = try await app.api.receipt(id: receiptID)
            error = nil
        } catch let failure {
            if !isCancellation(failure) { error = userMessage(for: failure) }
        }
        loading = false
    }

    private func delete() async {
        do {
            try await app.api.deleteReceipt(id: receiptID)
            deleted = true
            app.dataChanged()
            dismiss()
        } catch let failure {
            error = userMessage(for: failure)
        }
    }
}
