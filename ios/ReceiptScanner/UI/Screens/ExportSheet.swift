import SwiftUI
import UIKit

/// Pick the month to export and confirm the name printed on the form, then hand the claim form
/// (.xlsx) or the month's receipt photos (.pdf) to the share sheet.
struct ExportSheet: View {
    let months: [MonthGroup]

    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var selected: YearMonth?
    @State private var sharing: SharedFile?
    @State private var error: String?
    /// Non-nil while the photos are being fetched for the PDF, e.g. "Fetching photo 3 of 12…".
    @State private var progress: String?

    init(months: [MonthGroup], fullName: String) {
        self.months = months
        _name = State(initialValue: fullName)
        // Claims usually go in early in the month, for the month just ended.
        let lastMonth = YearMonth(containing: Date()).previous
        let preferred = months.first { $0.month == lastMonth } ?? months.first
        _selected = State(initialValue: preferred?.month)
    }

    private var selectedGroup: MonthGroup? {
        months.first { $0.month == selected }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    caption("NAME ON THE FORM")
                    TextField("", text: $name, prompt: Text("Full name"))
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .modifier(BoxedField())
                        .padding(.top, 6)

                    caption("MONTH").padding(.top, 20)
                    ForEach(months) { group in
                        monthRow(group)
                    }

                    if let group = selectedGroup {
                        HStack(spacing: 12) {
                            Image(systemName: "tablecells")
                                .font(.title3)
                                .foregroundStyle(Theme.save)
                            Text(ClaimForm.fileName(for: group.month))
                                .font(ReceiptFont.small)
                        }
                        .padding(.top, 16)
                    }

                    if let error {
                        Text(error)
                            .font(.subheadline)
                            .foregroundStyle(Theme.danger)
                            .padding(.top, 12)
                    }

                    Button("Export to Excel", action: export)
                        .buttonStyle(ActionButtonStyle())
                        .disabled(name.isBlank || selectedGroup == nil || progress != nil)
                        .padding(.top, 18)

                    Button(action: exportPhotos) {
                        HStack(spacing: 10) {
                            if progress != nil { ProgressView().tint(Theme.onGround) }
                            Text(progress ?? "Export photos as a PDF")
                                .font(.body.weight(.semibold))
                        }
                        .foregroundStyle(Theme.onGround)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .overlay(Capsule().stroke(Theme.onGroundRule, lineWidth: 1))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(selectedGroup == nil || progress != nil)
                    .padding(.top, 10)

                    Text("Each opens the share sheet for Mail, Messages or Files. The PDF has one receipt photo to a page. Nothing is deleted when you export.")
                        .font(.footnote)
                        .foregroundStyle(Theme.onGroundMuted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 12)
                }
                .foregroundStyle(Theme.onGround)
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Theme.surface)
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.fraction(0.8), .large])
        .presentationDragIndicator(.visible)
        .sheet(item: $sharing) { file in
            ActivityView(url: file.url) { _ in
                sharing = nil
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Theme.onGroundMuted)
    }

    private func monthRow(_ group: MonthGroup) -> some View {
        let isSelected = group.month == selected
        return Button {
            selected = group.month
        } label: {
            HStack(spacing: 14) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Theme.save : Theme.onGroundMuted)
                VStack(alignment: .leading, spacing: 0) {
                    Text(group.month.label)
                        .font(.body.weight(isSelected ? .semibold : .regular))
                    Text("\(group.receipts.count) receipts · \(app.currency.format(group.total))")
                        .font(.subheadline)
                        .foregroundStyle(Theme.onGroundMuted)
                }
                Spacer()
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.onGroundRule).frame(height: 1)
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Writes the selected month onto the claim form and opens the share sheet.
    private func export() {
        guard let group = selectedGroup else { return }
        let claimant = name.trimmed
        app.setFullName(claimant)
        do {
            let data = ClaimForm.xlsx(claimant: claimant, month: group.month, receipts: group.receipts, currency: app.currency)
            let url = try write(data, named: ClaimForm.fileName(for: group.month))
            error = nil
            sharing = SharedFile(url: url)
        } catch {
            self.error = "The claim form couldn't be written. Try again."
        }
    }

    /// Fetches the selected month's photos, lays them out as a PDF and opens the share sheet.
    private func exportPhotos() {
        guard let group = selectedGroup, progress == nil else { return }
        let withPhotos = group.receipts
            .filter { $0.imagePath != nil }
            .sorted { ($0.expenseDate, $0.createdAt) < ($1.expenseDate, $1.createdAt) }
        guard !withPhotos.isEmpty else {
            error = "No photos are saved for \(group.month.label)."
            return
        }
        error = nil
        let currency = app.currency
        let api = app.api
        Task {
            var pages: [ReceiptPDF.Page] = []
            var missing = 0
            for (index, receipt) in withPhotos.enumerated() {
                progress = "Fetching photo \(index + 1) of \(withPhotos.count)…"
                var photo: UIImage?
                if let path = receipt.imagePath, let data = try? await api.downloadImage(path: path) {
                    photo = UIImage(data: data)
                }
                if photo == nil { missing += 1 }
                pages.append(ReceiptPDF.Page(receipt: receipt, photo: photo))
            }
            progress = nil

            guard missing < withPhotos.count else {
                error = "The photos couldn't be downloaded. Check your connection and try again."
                return
            }
            do {
                let data = ReceiptPDF.data(title: "Receipt photos \(group.month.label)", pages: pages, currency: currency)
                let url = try write(data, named: ReceiptPDF.fileName(for: group.month))
                error = missing == 0 ? nil : "\(missing) of the photos couldn't be downloaded. Their pages say so."
                sharing = SharedFile(url: url)
            } catch {
                self.error = "The PDF couldn't be written. Try again."
            }
        }
    }

    /// Saves an export in the temporary folder, where the share sheet can pick it up.
    private func write(_ data: Data, named name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("exports", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }
}
