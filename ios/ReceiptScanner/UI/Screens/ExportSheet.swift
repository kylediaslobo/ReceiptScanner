import SwiftUI

/// Pick the month to export and confirm the name printed on the form, then hand the .xlsx to the share sheet.
struct ExportSheet: View {
    let months: [MonthGroup]
    /// Called with the month once its claim form has actually been sent or saved.
    let onExported: (YearMonth) -> Void

    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var selected: YearMonth?
    @State private var sharing: SharedFile?
    @State private var error: String?

    init(months: [MonthGroup], fullName: String, onExported: @escaping (YearMonth) -> Void) {
        self.months = months
        self.onExported = onExported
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
                        .disabled(name.isBlank || selectedGroup == nil)
                        .padding(.top, 18)

                    Text("Opens the share sheet for Mail, Messages or Files. Afterwards you choose to delete that month's receipts or keep them.")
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
            .navigationTitle("Export claim form")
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
            ActivityView(url: file.url) { completed in
                sharing = nil
                if completed, let month = selected {
                    onExported(month)
                    dismiss()
                }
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
                    Text("\(group.receipts.count) receipts · \(formatRand(group.total))")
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
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("exports", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(ClaimForm.fileName(for: group.month))
            try ClaimForm.xlsx(claimant: claimant, month: group.month, receipts: group.receipts).write(to: url, options: .atomic)
            error = nil
            sharing = SharedFile(url: url)
        } catch {
            self.error = "The claim form couldn't be written. Try again."
        }
    }
}
