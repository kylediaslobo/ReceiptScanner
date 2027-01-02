import SwiftUI
import UIKit

@MainActor
final class ReviewModel: ObservableObject {
    /// Non-nil while a saved receipt is loading; shown as a progress message.
    @Published private(set) var working: String?
    /// Non-nil when a saved receipt couldn't be loaded. Offers a retry.
    @Published private(set) var loadError: String?
    @Published private(set) var draft = ReceiptDraft()
    @Published private(set) var saving = false
    @Published var message: String?
    @Published private(set) var savedID: String?
    @Published private(set) var dirty = false
    @Published private(set) var suggestions = Suggestions()

    let isEdit: Bool
    /// The photo just taken, as it is shown and as it will be uploaded when the receipt is saved:
    /// cropped to the receipt once one has been found, unless the whole photo was asked for.
    @Published private(set) var localPhoto: UIImage?
    /// True while `localPhoto` is the cropped version.
    @Published private(set) var cropped = false
    /// The fields that were filled in from the print on the photo, e.g. ["date", "amount"].
    @Published private(set) var readFromPhoto: [String] = []

    /// The photo exactly as it was taken.
    private let originalPhoto: UIImage?
    private var croppedPhoto: UIImage?
    private let receiptID: String?
    private let api: Supabase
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
        originalPhoto = photo
        receiptID = id
        isEdit = id != nil
        self.api = api
        localPhoto = photo
        if id != nil {
            // Show progress from the first frame instead of flashing an empty form.
            working = "Loading receipt…"
        } else {
            // A new receipt starts with the claimant's first name. The date, where it was bought
            // and the amount are read off the photo when they can be; everything else is typed in.
            draft = ReceiptDraft(names: defaultNames, imagePath: path)
        }
    }

    var canSave: Bool { working == nil && loadError == nil && !saving }

    /// Whether there is a cropped version to switch to or from. Not once the photo has been uploaded.
    var canToggleCrop: Bool { croppedPhoto != nil && draft.imagePath == nil && !saving }

    func start() async {
        guard !started else { return }
        started = true
        async let pastValues: Void = loadSuggestions()
        async let crop: Void = cropPhoto()
        await load()
        await pastValues
        await crop
        await readPhoto()
    }

    /// Fills in the date, the issuing company and the amount from the print on the photo, where they can
    /// be made out and haven't been entered already. Runs on the phone; see `ReceiptReader`.
    private func readPhoto() async {
        guard !isEdit, let photo = localPhoto else { return }
        let reading = await ReceiptReader.read(photo, knownCompanies: suggestions.company)
        guard savedID == nil, !saving else { return }
        var filled: [String] = []
        if draft.date.isBlank, let date = reading.date {
            draft.date = date
            filled.append("date")
        }
        if draft.company.isBlank, let company = reading.company {
            draft.company = company
            filled.append("place it was bought")
        }
        if draft.amount.isBlank, let amount = reading.amount {
            draft.amount = NSDecimalNumber(decimal: amount).doubleValue.moneyText
            filled.append("amount")
        }
        readFromPhoto = filled
    }

    /// Looks for the receipt in the new photo and, if it's found, shows it cut out and straightened.
    private func cropPhoto() async {
        guard let originalPhoto, let result = await ReceiptCrop.cropped(originalPhoto) else { return }
        // If Save was pressed in the meantime, the whole photo has gone up; leave it at that.
        guard draft.imagePath == nil, !saving else { return }
        croppedPhoto = result
        localPhoto = result
        cropped = true
    }

    /// Switches between the cropped receipt and the whole photo, for when the crop got it wrong.
    func toggleCrop() {
        guard canToggleCrop else { return }
        cropped.toggle()
        localPhoto = cropped ? croppedPhoto : originalPhoto
    }

    /// Loads the saved receipt when editing. A new receipt has nothing to load.
    func load() async {
        guard let receiptID else { return }
        loadError = nil
        working = "Loading receipt…"
        do {
            draft = try await api.receipt(id: receiptID).draft
        } catch {
            loadError = userMessage(for: error)
        }
        working = nil
    }

    /// Past values for the prompted fields, most used first, topped up with common ones. Best effort.
    private func loadSuggestions() async {
        let past = (try? await api.pastChoices()) ?? []
        suggestions = Suggestions(
            natureOfExpense: Self.rankByUse(past.map(\.natureOfExpense) + Self.commonExpenses),
            company: Self.rankByUse(past.map(\.company)),
            visitedCompany: Self.rankByUse(past.map(\.visitedCompany))
        )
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
            // The photo goes up first, so a receipt never points at a photo that isn't there.
            if draft.imagePath == nil, let localPhoto {
                guard let jpeg = ImageProcessing.jpegForUpload(localPhoto) else {
                    throw AppError("That photo couldn't be prepared. Try again.")
                }
                draft.imagePath = try await api.uploadImage(jpeg)
            }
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

/// Type in a receipt's details next to its photo, and save. Also used to edit a saved receipt.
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
                    ToolbarItem(placement: .topBarTrailing) {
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
                Text("Save")
                    .fontWeight(.semibold)
                    .foregroundStyle(model.canSave ? Theme.onSave : Theme.onGroundMuted)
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
            .foregroundStyle(Theme.onGround)
        } else if let loadError = model.loadError {
            VStack(spacing: 24) {
                Text(loadError)
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.onGround)
                Button("Try again") {
                    Task { await model.load() }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.save)
                .foregroundStyle(Theme.onSave)
            }
            .padding(32)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let photoSource {
                        photoPreview(photoSource)
                    }
                    if model.canToggleCrop {
                        Button(model.cropped ? "Use the whole photo" : "Crop to the receipt") {
                            model.toggleCrop()
                        }
                        .font(.footnote.weight(.semibold))
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    PaperReceipt(draft: draft, editable: true, suggestions: model.suggestions)
                    if let readNote {
                        Text(readNote)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.onGround)
                            .padding(.horizontal, 4)
                    }
                    Text(
                        model.isEdit
                            ? "Change anything that's wrong, then save."
                            : "Say what it was for and which company you went to see. The date, the place it was bought and the amount are read from the photo when they can be."
                    )
                    .font(.footnote)
                    .foregroundStyle(Theme.onGroundMuted)
                    .padding(.horizontal, 4)
                }
                .padding(16)
                .padding(.bottom, 48)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    /// Says which fields came off the photo, so they get checked. Nil when none did.
    private var readNote: String? {
        let fields = model.readFromPhoto
        if fields.isEmpty { return nil }
        if fields.count == 1 { return "The \(fields[0]) was read from the photo. Check it before saving." }
        // "date, place it was bought and amount"
        let list = fields.dropLast().joined(separator: ", ") + " and " + (fields.last ?? "")
        return "The \(list) were read from the photo. Check them before saving."
    }

    /// The receipt photo above the form, so the date and amount can be copied from it.
    private func photoPreview(_ source: PhotoSource) -> some View {
        Button {
            showPhoto = true
        } label: {
            ZStack {
                switch source {
                case .local(let image):
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                case .stored(let path):
                    StoredImageView(path: path)
                }
            }
            .frame(maxWidth: 560)
            .frame(height: 240)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Receipt photo")
        .accessibilityHint("Opens the photo full screen")
    }

    private func leave() {
        if model.dirty {
            confirmDiscard = true
        } else {
            app.review = nil
        }
    }
}
