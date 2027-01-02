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

    /// Receipts dated before `month`.
    func receiptsDated(before month: YearMonth) -> [Receipt] {
        receipts.filter { ($0.month ?? month) < month }
    }

    /// Deletes a month's receipts. Their photos are cleared out by the server afterwards.
    func deleteMonth(_ month: YearMonth, api: Supabase) async {
        let count = receipts.filter { $0.month == month }.count
        do {
            try await api.deleteReceipts(in: month)
            message = "Deleted \(count) receipts from \(month.label)"
        } catch {
            message = userMessage(for: error)
        }
    }

    /// Deletes every receipt dated before `month`.
    func deleteReceipts(before month: YearMonth, api: Supabase) async {
        let count = receiptsDated(before: month).count
        do {
            try await api.deleteReceipts(before: month)
            message = "Deleted \(count) receipts from before \(month.label)"
        } catch {
            message = userMessage(for: error)
        }
    }
}

/// The home screen: receipts grouped by month, with Scan at the bottom.
struct ReceiptListView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var plan: PlanStore
    @StateObject private var model = ReceiptListModel()

    @State private var showScanner = false
    @State private var scannedImage: UIImage?
    @State private var showPhotoPicker = false
    @State private var pickedPhoto: PhotosPickerItem?

    @State private var showExport = false
    /// Set from a month heading's menu; shows the "Delete this month?" question.
    @State private var monthToDelete: YearMonth?

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(MonthlyReminder.enabledKey) private var reminderOn = true
    /// The last month the reminder was shown for, as year * 100 + month. 0 until the first run.
    @AppStorage(MonthlyReminder.lastShownKey) private var reminderShownFor = 0
    @State private var showReminder = false

    @State private var nameOpen = false
    @State private var nameDraft = ""
    @State private var askedForName = false

    var body: some View {
        screen
            .sheet(isPresented: $showExport) {
                ExportSheet(months: model.months, fullName: app.fullName)
            }
            .alert("Your name", isPresented: $nameOpen) {
                TextField("Full name", text: $nameDraft)
                    .textInputAutocapitalization(.words)
                Button("Save") {
                    if !nameDraft.isBlank { app.setFullName(nameDraft) }
                }
                Button("Later", role: .cancel) {}
            } message: {
                Text("As it should appear on the claim form. Your first name also starts off Names on each new receipt.")
            }
            .alert(deleteTitle, isPresented: askingToDelete, presenting: monthToDelete) { month in
                Button("Delete \(count(in: month)) receipts", role: .destructive) {
                    Task {
                        await model.deleteMonth(month, api: app.api)
                        app.dataChanged()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { month in
                Text(deleteMessage(for: month))
            }
            .alert("It's a new month", isPresented: $showReminder) {
                Button("Export") {
                    // Give this message time to close before the export sheet opens.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { showExport = true }
                }
                Button("Delete \(earlierReceipts.count) receipts", role: .destructive) {
                    Task {
                        await model.deleteReceipts(before: thisMonth, api: app.api)
                        app.dataChanged()
                    }
                }
                Button("Not now", role: .cancel) {}
            } message: {
                Text(reminderMessage)
            }
    }

    /// The list with its toolbar, the camera and what loads it. The sheets and questions that
    /// open over it are added in `body`; two shorter chains compile more reliably than one long one.
    private var screen: some View {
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
                    .accessibilityLabel("Export")

                    NavigationLink(value: Route.settings) {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .safeAreaInset(edge: .bottom) { scanBar }
            .task(id: app.dataVersion) {
                await model.refresh(api: app.api)
                remindOncePerMonth()
            }
            // Ask to send notifications only once the name question is out of the way.
            .task(id: app.fullName.isBlank) {
                if reminderOn, !app.fullName.isBlank { await MonthlyReminder.schedule() }
            }
            .onChange(of: scenePhase) { _, phase in
                // The app may have stayed open in the background past midnight on the last of the month.
                if phase == .active { remindOncePerMonth() }
            }
            .onAppear(perform: askForNameOnce)
            .fullScreenCover(isPresented: $showScanner, onDismiss: reviewScannedImage) {
                ReceiptCamera { image in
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
    }

    private func deleteMessage(for month: YearMonth) -> String {
        "This deletes the \(count(in: month)) receipts dated in \(month.label), and their photos, from your account. "
            + "Export the claim form and the photos first if you still need them. It can't be undone."
    }

    private var reminderMessage: String {
        "You have \(earlierReceipts.count) receipts from before \(thisMonth.label). "
            + "Export the claim form and photos you still need, then delete them here. "
            + "Deleting removes the receipts and their photos and can't be undone. Nothing is deleted unless you do it."
    }

    private var thisMonth: YearMonth { YearMonth(containing: Date()) }

    private var earlierReceipts: [Receipt] { model.receiptsDated(before: thisMonth) }

    /// The monthly reminder inside the app: shown the first time the list is open in a new month,
    /// if there are receipts from earlier months to deal with.
    private func remindOncePerMonth() {
        let now = thisMonth.id
        if reminderShownFor == 0 {
            // First run: start counting from this month instead of reminding straight away.
            reminderShownFor = now
            return
        }
        guard reminderOn, reminderShownFor != now, !model.loading, !nameOpen else { return }
        reminderShownFor = now
        if !earlierReceipts.isEmpty { showReminder = true }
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
                        MonthHeader(group: group) { monthToDelete = group.month }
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
            LogoMark(size: 96)
            Text("Scan your first receipt")
                .font(.headline)
                .foregroundStyle(Theme.onGround)
            Text("Take a photo, then say what it was for and which company you went to see. The date and amount are read from the photo when they can be.")
                .font(.subheadline)
                .foregroundStyle(Theme.onGroundMuted)
                .multilineTextAlignment(.center)
        }
        .padding(32)
    }

    private var scanBar: some View {
        VStack(spacing: 10) {
            ToastLabel(message: $model.message)
            if plan.state == .inactive {
                Text("Adding receipts needs the yearly plan. Tap Scan to see it.")
                    .font(.footnote)
                    .foregroundStyle(Theme.onGroundMuted)
                    .multilineTextAlignment(.center)
            }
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
        Task {
            guard await plan.isActive() else {
                app.showPlan = true
                return
            }
            // The simulator has no camera, so it picks from the photo library instead.
            if ReceiptCamera.isSupported {
                showScanner = true
            } else {
                showPhotoPicker = true
            }
        }
    }

    /// Runs once the camera has closed; opening the review screen any earlier would be dropped.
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
    let onDelete: () -> Void

    @EnvironmentObject private var app: AppModel

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(group.month.label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.onGround)
            Spacer()
            Text("\(group.receipts.count) · \(app.currency.format(group.total))")
                .font(.footnote)
                .foregroundStyle(Theme.onGroundMuted)
            Menu {
                Button("Delete \(group.month.label)", systemImage: "trash", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body)
                    .foregroundStyle(Theme.link)
                    .frame(width: 44, height: 30)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More for \(group.month.label)")
        }
        .textCase(nil)
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background(Theme.ground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.onGroundRule).frame(height: 1)
        }
        .listRowInsets(EdgeInsets())
    }
}

private struct ReceiptRow: View {
    let receipt: Receipt

    @EnvironmentObject private var app: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(receipt.natureOfExpense)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(app.currency.format(receipt.amount))
                    .font(ReceiptFont.body.weight(.bold))
            }
            .foregroundStyle(Theme.onGround)
            Text([ISODay.display(receipt.expenseDate), receipt.formCompany, receipt.names].filter { !$0.isBlank }.joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(Theme.onGroundMuted)
                .lineLimit(1)
        }
    }
}
