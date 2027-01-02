import SwiftUI

/// Values from earlier receipts, offered as one-tap chips beside the prompted fields.
struct Suggestions: Equatable {
    var natureOfExpense: [String] = []
    /// Companies that issued earlier receipts.
    var company: [String] = []
    /// Companies visited before.
    var visitedCompany: [String] = []
}

/// The receipt drawn as a slip of paper, holding one line of the expense claim form.
/// With `editable` every value becomes a text box; the date opens a calendar.
struct PaperReceipt: View {
    @Binding var draft: ReceiptDraft
    var editable: Bool
    var suggestions = Suggestions()

    @EnvironmentObject private var app: AppModel

    private enum Field: Hashable {
        case nature, visited, names, company, description, amount
    }

    @FocusState private var focus: Field?
    @State private var pickingDate = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("EXPENSE CLAIM")
                .font(ReceiptFont.heading)
                .kerning(1)
                .frame(maxWidth: .infinity)

            DashedDivider()

            label("Date").padding(.top, -12)
            dateRow

            label("Nature of expense")
            if editable {
                // The frequently used ones, one tap each. Anything else goes in the box below.
                SuggestionChips(current: draft.natureOfExpense, options: suggestions.natureOfExpense, filterAsTyped: false) {
                    draft.natureOfExpense = $0
                    focus = nil
                }
                .padding(.bottom, 8)
            }
            field("Or type something else", text: $draft.natureOfExpense, focus: .nature, multiline: true)

            if editable || !draft.visitedCompany.isBlank {
                label("Company visited")
                field("Whose company did you see?", text: $draft.visitedCompany, focus: .visited, capitalization: .words)
            }
            if editable {
                SuggestionChips(current: draft.visitedCompany, options: suggestions.visitedCompany) {
                    draft.visitedCompany = $0
                }
            }

            label("Names")
            field("First names will do, e.g. Pedro/Victor", text: $draft.names, focus: .names, capitalization: .words)

            // Where the receipt came from. Read off the photo when it can be; not needed to save.
            if editable || !draft.company.isBlank {
                label("Bought from")
                field("Shop or restaurant (optional)", text: $draft.company, focus: .company, capitalization: .words)
            }
            if editable {
                SuggestionChips(current: draft.company, options: suggestions.company) {
                    draft.company = $0
                }
            }

            if editable || !draft.description.isBlank {
                label("Description")
                field("Why was it needed? (optional)", text: $draft.description, focus: .description, multiline: true)
            }

            DashedDivider()

            amountRow
        }
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
        .frame(maxWidth: 560)
        .background(Theme.paper, in: RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.rule, lineWidth: 1))
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus = nil }
            }
        }
        .sheet(isPresented: $pickingDate) {
            DatePickerSheet(iso: $draft.date)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text.uppercased())
            .font(ReceiptFont.small)
            .foregroundStyle(Theme.inkMuted)
            .padding(.top, 14)
            .padding(.bottom, 2)
    }

    @ViewBuilder
    private var dateRow: some View {
        if editable {
            Button {
                focus = nil
                pickingDate = true
            } label: {
                Text(draft.date.isBlank ? "Tap to pick the date" : ISODay.display(draft.date))
                    .font(ReceiptFont.body)
                    .foregroundStyle(draft.date.isBlank ? Theme.accent : Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            Text(ISODay.display(draft.date))
                .font(ReceiptFont.body)
                .padding(.vertical, 2)
        }
    }

    /// A text box in receipt type. Read-only mode renders plain text and hides empty values.
    @ViewBuilder
    private func field(
        _ prompt: String,
        text: Binding<String>,
        focus field: Field,
        multiline: Bool = false,
        capitalization: TextInputAutocapitalization = .sentences
    ) -> some View {
        if editable {
            // Empty prompted fields read in the accent colour so they stand out as "fill me in".
            TextField("", text: text, prompt: Text(prompt).foregroundColor(Theme.accent), axis: multiline ? .vertical : .horizontal)
                .font(ReceiptFont.body)
                .textInputAutocapitalization(capitalization)
                .focused($focus, equals: field)
                .frame(minHeight: 28)
                .modifier(PaperBox())
        } else if !text.wrappedValue.isBlank {
            Text(text.wrappedValue)
                .font(ReceiptFont.body)
                .padding(.vertical, 2)
        }
    }

    private var amountRow: some View {
        HStack(spacing: 0) {
            Text("AMOUNT")
            Spacer(minLength: 12)
            if editable {
                Text(app.currency.symbol + " ").foregroundStyle(Theme.inkMuted)
                TextField("", text: $draft.amount, prompt: Text("0.00").foregroundColor(Theme.accent))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($focus, equals: .amount)
                    .frame(width: 120, height: 28)
                    .modifier(PaperBox())
            } else {
                Text(parseAmount(draft.amount).map { app.currency.format($0) } ?? draft.amount)
            }
        }
        .font(ReceiptFont.total)
    }
}

/// The outline that makes a field on the slip look like somewhere to type.
private struct PaperBox: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.rule, lineWidth: 1))
    }
}

struct DashedDivider: View {
    var body: some View {
        Line()
            .stroke(Theme.rule, style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
            .frame(height: 1)
            .padding(.vertical, 12)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
    }
}

/// Earlier values as one-tap chips.
///
/// With `filterAsTyped` they narrow to what matches the text so far and hide once the field holds
/// one exactly. Without it the most used ones always show, and the one in the field is filled in.
private struct SuggestionChips: View {
    let current: String
    let options: [String]
    var filterAsTyped = true
    let onPick: (String) -> Void

    private var matches: [String] {
        guard filterAsTyped else { return Array(options.prefix(8)) }
        let typed = current.trimmed
        if options.contains(where: { isChosen($0) }) { return [] }
        return Array(options.filter { typed.isEmpty || $0.localizedCaseInsensitiveContains(typed) }.prefix(8))
    }

    private func isChosen(_ option: String) -> Bool {
        option.caseInsensitiveCompare(current.trimmed) == .orderedSame
    }

    var body: some View {
        if !matches.isEmpty {
            FlowLayout(spacing: 8) {
                ForEach(matches, id: \.self) { option in
                    Button {
                        onPick(option)
                    } label: {
                        Text(option)
                            .font(ReceiptFont.small)
                            .foregroundStyle(isChosen(option) ? Theme.paper : Theme.accent)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 38)
                            .background(isChosen(option) ? Theme.accent : Color.clear, in: Capsule())
                            .overlay(Capsule().stroke(isChosen(option) ? Theme.accent : Theme.rule, lineWidth: 1))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isChosen(option) ? .isSelected : [])
                }
            }
            .padding(.top, 6)
        }
    }
}

/// Lays children out left to right and wraps onto new rows, like words in a paragraph.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let available = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let rows = arrange(subviews, width: available ?? .infinity)
        return CGSize(width: available ?? rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(subviews, width: bounds.width)
        for (subview, origin) in zip(subviews, rows.origins) {
            subview.place(
                at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                proposal: .unspecified
            )
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (origins: [CGPoint], width: CGFloat, height: CGFloat) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (origins, widest, y + rowHeight)
    }
}

/// A calendar in a half-height sheet. Writes the chosen day back as an ISO date.
private struct DatePickerSheet: View {
    @Binding var iso: String
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .padding(.horizontal)
                .navigationTitle("Date")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            iso = ISODay.string(fromLocal: date)
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .onAppear { date = ISODay.localDate(iso) ?? Date() }
    }
}
