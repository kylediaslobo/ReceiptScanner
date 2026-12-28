import PhotosUI
import SwiftUI
import UIKit

@MainActor
final class ReceiptListModel: ObservableObject {
    @Published private(set) var receipts: [Receipt] = []
    @Published private(set) var loading = true
    @Published var message: String?

    var months: [MonthGroup] { receipts.byMonth }

    func refresh(api: Supabase) async {
        do {
            receipts = try await api.listReceipts()
        } catch {
            if !isCancellation(error) { message = userMessage(for: error) }
        }
        loading = false
    }

    /// Deletes a month's receipts once its claim form has been exported.
    func deleteMonth(_ month: YearMonth, api: Supabase) async {
        let count = receipts.filter { $0.month == month }.count
        do {
            try await api.deleteReceipts(in: month)
            message = "Deleted \(count) receipts from \(month.label)"
        } catch {
            message = userMessage(for: error)
        }
    }
}

/// The home screen: receipts grouped by month, with Scan at the bottom.
struct ReceiptListView: View {
    @EnvironmentObject private var app: AppModel
    @StateObject private var model = ReceiptListModel()

    @State private var showScanner = false
    @State private var scannedImage: UIImage?
    @State private var showPhotoPicker = false
    @State private var pickedPhoto: PhotosPickerItem?

    @State private var showExport = false
    /// Set by the export sheet; once the sheet has closed it becomes `monthToDelete`.
    @State private var exportedMonth: YearMonth?
    @State private var monthToDelete: YearMonth?

    @State private var nameOpen = false
    @State private var nameDraft = ""
    @State private var askedForName = false

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.ground)
            .navigationTitle("Receipts")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showExport = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .disabled(model.receipts.isEmpty)
                    .accessibilityLabel("Export to Excel")

                    NavigationLink(value: Route.settings) {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .safeAreaInset(edge: .bottom) { scanBar }
            .task(id: app.dataVersion) { await model.refresh(api: app.api) }
            .onAppear(perform: askForNameOnce)
            .fullScreenCover(isPresented: $showScanner, onDismiss: reviewScannedImage) {
                DocumentScanner { image in
                    scannedImage = image
                    showScanner = false
                }
                .ignoresSafeArea()
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $pickedPhoto, matching: .images)
            .onChange(of: pickedPhoto) { _, item in
                guard let item else { return }
                pickedPhoto = nil
                Task { await reviewPickedPhoto(item) }
            }
            .sheet(isPresented: $showExport, onDismiss: askAboutExportedMonth) {
                ExportSheet(months: model.months, fullName: app.fullName) { month in
                    exportedMonth = month
                }
            }
            .alert("Your name", isPresented: $nameOpen) {
                TextField("Full name", text: $nameDraft)
                    .textInputAutocapitalization(.words)
                Button("Save") {
                    if !nameDraft.isBlank { app.setFullName(nameDraft) }
                }
                Button("Later", role: .cancel) {}
            } message: {
                Text("As it should appear on the claim form. Your first name fills in Names on each new receipt.")
            }
            .alert(deleteTitle, isPresented: askingToDelete, presenting: monthToDelete) { month in
                Button("Delete \(count(in: month))", role: .destructive) {
                    Task {
                        await model.deleteMonth(month, api: app.api)
                        app.dataChanged()
                    }
                }
                Button("Keep", role: .cancel) {}
            } message: { month in
                Text("\(month.label) has been exported with \(count(in: month)) receipts. Delete them from the app now, or keep them in case you need to export again?")
            }
    }

    @ViewBuilder
    private var content: some View {
        if model.loading {
            ProgressView()
        } else if model.receipts.isEmpty {
            emptyState
        } else {
            List {
                ForEach(model.months) { group in
                    Section {
                        ForEach(group.receipts) { receipt in
                            NavigationLink(value: Route.detail(id: receipt.id)) {
                                ReceiptRow(receipt: receipt)
                            }
                            .listRowBackground(Theme.ground)
                            .listRowSeparatorTint(Theme.hairline)
                            .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
                        }
                    } header: {
                        MonthHeader(group: group)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                // A task of its own, so redrawing the list halfway through doesn't cancel the request.
                await Task { await model.refresh(api: app.api) }.value
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "doc.text")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(Theme.inkMuted)
                .padding(.bottom, 8)
            Text("Scan your first receipt")
                .font(.headline)
                .foregroundStyle(Theme.ink)
            Text("Take a photo and the date and amount are filled in for you.")
                .font(.subheadline)
                .foregroundStyle(Theme.inkMuted)
                .multilineTextAlignment(.center)
        }
        .padding(32)
    }

    private var scanBar: some View {
        VStack(spacing: 10) {
            ToastLabel(message: $model.message)
            Button(action: scan) {
                Label("Scan a receipt", systemImage: "camera")
            }
            .buttonStyle(ActionButtonStyle())
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .background(Theme.ground)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
    }

    private var deleteTitle: String {
        guard let month = monthToDelete else { return "" }
        return "Delete \(month.label)?"
    }

    private var askingToDelete: Binding<Bool> {
        Binding(get: { monthToDelete != nil }, set: { if !$0 { monthToDelete = nil } })
    }

    private func count(in month: YearMonth) -> Int {
        model.receipts.filter { $0.month == month }.count
    }

    private func scan() {
        // The simulator has no document camera, so it picks from the photo library instead.
        if DocumentScanner.isSupported {
            showScanner = true
        } else {
            showPhotoPicker = true
        }
    }

    /// Runs once the scanner has closed; opening the review screen any earlier would be dropped.
    private func reviewScannedImage() {
        guard let image = scannedImage else { return }
        scannedImage = nil
        app.review = .capture(image)
    }

    private func reviewPickedPhoto(_ item: PhotosPickerItem) async {
        let data = try? await item.loadTransferable(type: Data.self)
        // Give the picker time to finish closing before the review screen opens.
        try? await Task.sleep(nanoseconds: 500_000_000)
        if let data, let image = UIImage(data: data) {
            app.review = .capture(image)
        } else {
            model.message = "That photo couldn't be opened."
        }
    }

    private func askAboutExportedMonth() {
        monthToDelete = exportedMonth
        exportedMonth = nil
    }

    /// Ask on first run, so new receipts have a default for Names.
    private func askForNameOnce() {
        guard app.fullName.isBlank, !askedForName else { return }
        askedForName = true
        nameDraft = ""
        nameOpen = true
    }
}

private struct MonthHeader: View {
    let group: MonthGroup

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(group.month.label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Spacer()
            Text("\(group.receipts.count) · \(formatRand(group.total))")
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
        }
        .textCase(nil)
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background(Theme.ground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.rule).frame(height: 1)
        }
        .listRowInsets(EdgeInsets())
    }
}

private struct ReceiptRow: View {
    let receipt: Receipt

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(receipt.natureOfExpense)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(formatRand(receipt.amount))
                    .font(ReceiptFont.body.weight(.bold))
            }
            .foregroundStyle(Theme.ink)
            Text([ISODay.display(receipt.expenseDate), receipt.company, receipt.names].joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(Theme.inkMuted)
                .lineLimit(1)
        }
    }
}
