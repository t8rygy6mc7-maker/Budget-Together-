import SwiftUI

struct LimitEditorSelection: Identifiable {
    let id = UUID()
    var bucketID: String?
}

struct BudgetLimitEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var focused: String?
    @State private var edits: [String: String] = [:]
    let selection: LimitEditorSelection

    private var categories: [Bucket] {
        model.expenseCategories + model.hiddenCategories(for: .expense).filter {
            (model.caps[$0.id] ?? 0) > 0 || (model.month.totals[$0.id] ?? 0) > 0
        }
    }

    private var valid: Bool {
        edits.values.allSatisfy { Fmt.limit(from: $0) != nil }
    }

    var body: some View {
        ModalPage(title: "Edit limits", subtitle: "\(model.monthTitle)") {
            VStack(alignment: .leading, spacing: Space.md) {
                Text("Later months use these limits until you change them. Clear an amount to remove a limit.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.sub)
                VStack(spacing: 0) {
                    ForEach(categories) { bucket in
                        field(bucket)
                        if bucket.id != categories.last?.id { Divider() }
                    }
                }
                .padding(.horizontal, Space.md)
                .card()
            }
            .toolbar {
                ConfirmItem(isEnabled: valid) { save() }
            }
            .onAppear { focused = selection.bucketID }
        }
        .onChange(of: model.monthKey) { dismiss() }
        .onChange(of: model.currentHouseholdID) { dismiss() }
    }

    private func field(_ bucket: Bucket) -> some View {
        let amount = model.caps[bucket.id] ?? 0
        let text = Binding(
            get: { edits[bucket.id] ?? (amount > 0 ? Fmt.plain(amount) : "") },
            set: { edits[bucket.id] = $0 }
        )
        return VStack(alignment: .leading, spacing: 5) {
            AdaptiveRow {
                CategoryTile(bucket: bucket)
                Text(bucket.label)
                if bucket.isHidden {
                    Image(systemName: "eye.slash").accessibilityLabel("Hidden")
                }
            } figures: {
                HStack(spacing: 4) {
                    Text(Fmt.currencySymbol).foregroundStyle(Palette.sub)
                    TextField("0", text: text)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .focused($focused, equals: bucket.id)
                        .accessibilityLabel("\(bucket.label) budget")
                }
                .padding(.horizontal, 10)
                .frame(width: typeSize.prefersStackedLayout ? nil : 120)
                .frame(minHeight: 44)
                .fieldBackground(radius: Radius.tile)
            }
            if Fmt.limit(from: text.wrappedValue) == nil {
                Text("Enter an amount or clear the field.")
                    .font(.footnote).foregroundStyle(Palette.overText)
            }
        }
        .padding(.vertical, 8)
    }

    private func save() {
        // Only write touched fields. Other edits may have arrived from a
        // household member while this sheet was open.
        for bucket in categories {
            guard let text = edits[bucket.id], let limit = Fmt.limit(from: text),
                  limit != (model.caps[bucket.id] ?? 0) else { continue }
            model.setCap(bucket.id, to: limit)
        }
        model.reload()
        Haptics.saved()
        dismiss()
    }
}
