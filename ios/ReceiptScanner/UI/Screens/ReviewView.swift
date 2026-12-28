import SwiftUI
import UIKit

@MainActor
final class ReviewModel: ObservableObject {
    /// Non-nil while uploading, reading or loading; shown as a progress message.
    @Published private(set) var working: String?
    /// Non-nil when the photo couldn't be uploaded or read. Offers retry or manual entry.
    @Published private(set) var loadError: String?
    @Published private(set) var draft = ReceiptDraft()
    @Published private(set) var saving = false
    @Published var message: String?
    @Published private(set) var savedID: String?
    @Published private(set) var dirty = false
    @Published private(set) var suggestions = Suggestions()

    let isEdit: Bool
    /// The photo just taken, while it's still on the phone.
    let localPhoto: UIImage?

    private var imagePath: String?
    private let receiptID: String?
    private let api: Supabase
    private let defaultNames: String
    private var started = false

    private static let commonExpenses = ["Breakfast", "Lunch", "Supper", "Snack", "Airport Parking", "Accommodation"]

    init(input: ReviewInput, api: Supabase, defaultNames: String) {
        var photo: UIImage?
        var path: String?
        var id: String?
        switch input {
        case .capture(let image): photo = image
        case .stored(let stored): path = stored
        case .edit(let receipt): id = receipt
        }
        localPhoto = photo
        imagePath = path
        receiptID = id
        isEdit = id != nil
        self.api = api
        self.defaultNames = defaultNames
        // Show progress from the first frame instead of flashing an empty form.
        working = id != nil ? "Loading receipt…" : (path != nil ? "Reading receipt…" : "Uploading photo…")
    }

    var canSave: Bool { working == nil && loadError == nil && !saving }

    func start() async {
        guard !started else { return }
        started = true
        async let pastValues: Void = loadSuggestions()
        await load()
        await pastValues
    }

    func load() async {
        loadError = nil
        do {
            if let receiptID {
                working = "Loading receipt…"
                draft = try await api.receipt(id: receiptID).draft
                working = nil
                return
            }
            if imagePath == nil, let localPhoto {
                working = "Uploading photo…"
                guard let jpeg = ImageProcessing.jpegForUpload(localPhoto) else {
                    throw AppError("That photo couldn't be prepared. Try again.")
                }
                imagePath = try await api.uploadImage(jpeg)
            }
            guard let path = imagePath else { throw AppError("No photo to read") }
            working = "Reading receipt…"
            var extracted = try await api.extract(imagePath: path).draft(names: defaultNames)
            extracted.imagePath = path
            draft = extracted
            working = nil
        } catch {
            working = nil
            loadError = userMessage(for: error)
        }
    }

    /// Past values for the prompted fields, most used first, topped up with common ones. Best effort.
    private func loadSuggestions() async {
        let past = (try? await api.pastChoices()) ?? []
        suggestions = Suggestions(
            natureOfExpense: Self.rankByUse(past.map(\.natureOfExpense) + Self.commonExpenses),
            company: Self.rankByUse(past.map(\.company))
        )
    }

    /// Skip extraction and fill the receipt in by hand. Keeps the uploaded photo attached if there is one.
    func enterByHand() {
        loadError = nil
        draft = ReceiptDraft(names: defaultNames, imagePath: imagePath)
    }

    func update(_ newDraft: ReceiptDraft) {
        guard newDraft != draft else { return }
        draft = newDraft
        dirty = true
    }

    func save() async {
        guard canSave else { return }
        if let problem = draft.validate() {
            message = problem
            return
        }
        saving = true
        do {
            savedID = try await api.save(draft)
            dirty = false
        } catch {
            message = userMessage(for: error)
        }
        saving = false
    }

    /// Distinct values, the most frequent first; ties keep their original (newest-first) order.
    static func rankByUse(_ values: [String]) -> [String] {
        var counts: [String: Int] = [:]
        var firstSeen: [String] = []
        for value in values.map(\.trimmed) where !value.isEmpty {
            if counts[value] == nil { firstSeen.append(value) }
            counts[value, default: 0] += 1
        }
        return firstSeen.enumerated()
            .sorted { a, b in
                let countA = counts[a.element] ?? 0
                let countB = counts[b.element] ?? 0
                return countA != countB ? countA > countB : a.offset < b.offset
            }
            .map(\.element)
    }
}

/// Check what was read from the photo, fill in the rest, and save. Also used to edit a saved receipt.
struct ReviewView: View {
    @EnvironmentObject private var app: AppModel
    @StateObject private var model: ReviewModel
    @State private var showPhoto = false
    @State private var confirmDiscard = false

    init(input: ReviewInput, api: Supabase, defaultNames: String) {
        _model = StateObject(wrappedValue: ReviewModel(input: input, api: api, defaultNames: defaultNames))
    }

    private var photoSource: PhotoSource? {
        if let photo = model.localPhoto { return .local(photo) }
        if let path = model.draft.imagePath { return .stored(path: path) }
        return nil
    }

    private var draft: Binding<ReceiptDraft> {
        Binding(get: { model.draft }, set: { model.update($0) })
    }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.ground)
                .navigationTitle(model.isEdit ? "Edit receipt" : "Review")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: leave)
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if photoSource != nil {
                            Button {
                                showPhoto = true
                            } label: {
                                Image(systemName: "photo")
                            }
                            .accessibilityLabel("View photo")
                        }
                        saveButton
                    }
                }
                .toast($model.message)
        }
        .task { await model.start() }
        .onChange(of: model.savedID) { _, id in
            guard id != nil else { return }
            app.dataChanged()
            app.review = nil
        }
        .sheet(isPresented: $showPhoto) {
            if let photoSource {
                PhotoViewer(source: photoSource)
            }
        }
        .confirmationDialog("Discard changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { app.review = nil }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("Your edits to this receipt won't be saved.")
        }
    }

    private var saveButton: some View {
        Button {
            Task { await model.save() }
        } label: {
            if model.saving {
                ProgressView().tint(Theme.onSave)
            } else {
                Text("Save").fontWeight(.semibold)
            }
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(Theme.save)
        .disabled(!model.canSave)
    }

    @ViewBuilder
    private var content: some View {
        if let working = model.working {
            VStack(spacing: 16) {
                ProgressView().controlSize(.large)
                Text(working).font(.body)
            }
            .foregroundStyle(Theme.ink)
        } else if let loadError = model.loadError {
            VStack(spacing: 24) {
                Text(loadError)
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.ink)
                HStack(spacing: 12) {
                    Button("Enter by hand") { model.enterByHand() }
                        .buttonStyle(.bordered)
                    Button("Try again") {
                        Task { await model.load() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(32)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    PaperReceipt(draft: draft, editable: true, suggestions: model.suggestions)
                    Text(
                        model.isEdit
                            ? "Change anything that's wrong, then save."
                            : "The date and amount were read from your photo. Check them, then fill in what it was for and the company."
                    )
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .padding(.horizontal, 4)
                }
                .padding(16)
                .padding(.bottom, 48)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func leave() {
        if model.dirty {
            confirmDiscard = true
        } else {
            app.review = nil
        }
    }
}
