import PulsoCore
import SwiftData
import SwiftUI

/// Ajustes → Movimientos recurrentes, of every list.
struct RecurringView: View {
    @Query private var records: [RecurringRecord]
    @Query private var categoryRecords: [CategoryRecord]
    @Query(sort: \ListRecord.sortOrder) private var lists: [ListRecord]
    @State private var editing: RecurringRule?

    private struct Item: Identifiable {
        let rule: RecurringRule
        let next: Date
        var id: UUID { rule.id }
    }

    /// The next one to happen goes first.
    private var items: [Item] {
        let items = records.map { record -> Item in
            let rule = record.value
            return Item(rule: rule, next: Recurrence.nextDate(of: rule))
        }
        return items.sorted { a, b in
            a.next != b.next ? a.next < b.next : a.id.uuidString < b.id.uuidString
        }
    }

    var body: some View {
        let items = items
        SettingsPage(title: "Movimientos recurrentes") {
            ScrollView {
                if items.isEmpty {
                    EmptyState(
                        emoji: "🔁",
                        title: "Nada se repite todavía",
                        message: "Al registrar un movimiento, cambia “Una vez” por cada semana, mes o año."
                    )
                } else {
                    list(items)
                }
            }
        }
        .sheet(item: $editing) { RecurringEditorSheet(rule: $0) }
    }

    private func list(_ items: [Item]) -> some View {
        let categories = CategoryLookup(categoryRecords.map(\.value))
        return VStack(spacing: 22) {
            ForEach(items) { item in
                Button { editing = item.rule } label: {
                    RecurringRow(
                        rule: item.rule,
                        next: item.next,
                        category: categories[item.rule.categoryID],
                        listName: item.rule.listID == .personal ? nil : listName(item.rule.listID)
                    )
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityHint(Text("Edita o detén la repetición"))
            }
        }
        .padding(.horizontal, Theme.contentMargin)
        .padding(.vertical, 12)
    }

    private func listName(_ id: ListID) -> String {
        lists.first { $0.id == id.rawValue }?.name ?? SpendingList.personal.name
    }
}

private struct RecurringRow: View {
    let rule: RecurringRule
    let next: Date
    let category: SpendingCategory
    let listName: String?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 19))
        layout {
            EmojiCircle(category)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "repeat")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 22, height: 22)
                        .background(FloatingSurface(Circle()))
                        .offset(x: 3, y: 3)
                }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: rule.merchant ?? category.name)
                    .font(Theme.bodyBold)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                Text(verbatim: details)
                    .font(Theme.font(13, relativeTo: .footnote))
                    .foregroundStyle(Theme.inkSecondary)
            }
            .multilineTextAlignment(.leading)
            if !isLarge { Spacer(minLength: 0) }
            AmountPill(amount: rule.amount, kind: rule.kind, showsSign: rule.kind == .income)
                .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
    }

    /// "Cada mes · 25 ene 2027 · Empresa"
    private var details: String {
        [rule.frequency.displayName, SpanishDates.mediumDay(CalendarDay(containing: next)), listName]
            .compactMap(\.self).joined(separator: " · ")
    }

    private var spoken: String {
        let day = SpanishDates.longDay(CalendarDay(containing: next), today: CalendarDay(containing: .now))
        return [
            rule.merchant, category.name,
            rule.kind == .income ? String(localized: "Ingreso") : nil,
            MoneyFormatter.spokenString(rule.amount),
            rule.frequency.displayName,
            String(localized: "Siguiente: \(day)"),
            listName,
        ].compactMap(\.self).joined(separator: ", ")
    }
}

/// Changes what the rule creates from now on. Movements it already created stay as they are.
private struct RecurringEditorSheet: View {
    let rule: RecurringRule

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var records: [RecurringRecord]
    @Query(sort: \CategoryRecord.sortOrder) private var categoryRecords: [CategoryRecord]

    @State private var amount: Money
    @State private var frequency: RecurrenceFrequency
    @State private var categoryID: CategoryID
    @State private var isConfirmingStop = false

    init(rule: RecurringRule) {
        self.rule = rule
        _amount = State(initialValue: rule.amount)
        _frequency = State(initialValue: rule.frequency)
        _categoryID = State(initialValue: rule.categoryID)
    }

    var body: some View {
        let categories = categoryRecords.map(\.value)
        let category = CategoryLookup(categories)[categoryID]
        let next = Recurrence.nextDate(of: Recurrence.changing(rule, to: frequency, now: .now))

        EditorSheet(title: "Editar recurrente", canSave: amount.isPositive, onSave: save) {
            SettingsRow(
                emoji: category.emoji,
                tint: Theme.tint(category.colorHex),
                title: Text(verbatim: rule.merchant ?? category.name),
                subtitle: Text("Siguiente: \(SpanishDates.mediumDay(CalendarDay(containing: next)))")
            )
            .accessibilityElement(children: .combine)

            SettingsField(title: "Monto") { SettingsAmountField(label: "Monto", amount: $amount) }

            SettingsField(title: "Se repite") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], spacing: 8) {
                    ForEach(RecurrenceFrequency.allCases, id: \.self) { option in
                        choice(Text(verbatim: option.displayName), isSelected: option == frequency) { frequency = option }
                    }
                }
            }

            SettingsField(title: "Categoría") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], spacing: 8) {
                    // The current one stays available even if it is hidden.
                    ForEach(categories.filter { !$0.isHidden || $0.id == rule.categoryID }) { option in
                        choice(Text(verbatim: "\(option.emoji) \(option.name)"), isSelected: option.id == category.id) {
                            categoryID = option.id
                        }
                    }
                }
            }

            SettingsDeleteButton(title: "Dejar de repetir") { isConfirmingStop = true }
                .confirmationDialog("¿Dejar de repetir este movimiento?", isPresented: $isConfirmingStop, titleVisibility: .visible) {
                    Button("Dejar de repetir", role: .destructive, action: stop)
                    Button("Cancelar", role: .cancel) {}
                } message: {
                    Text("Los movimientos que ya se crearon se quedan.")
                }
        }
    }

    private func choice(_ label: Text, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label
                .font(Theme.font(14, .bold, relativeTo: .subheadline))
                .foregroundStyle(isSelected ? Theme.background : Theme.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: Theme.control)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(isSelected ? Theme.primaryButton : Theme.fill))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var record: RecurringRecord? { records.first { $0.id == rule.id } }

    private func save() {
        guard let record else { return dismiss() }
        // From the stored values: movements may have been created while the sheet was open.
        let updated = Recurrence.changing(record.value, to: frequency, now: .now)
        record.amountMinor = amount.minorUnits
        record.currencyCode = amount.currency.rawValue
        record.categoryID = categoryID.rawValue
        record.frequencyRaw = updated.frequency.rawValue
        record.start = updated.start
        record.lastCreated = updated.lastCreated
        record.updatedAt = .now
        guard StoreActions.save(context, app: app) else { return }
        app.play(.success)
        dismiss()
    }

    private func stop() {
        guard let record else { return dismiss() }
        context.delete(record)
        guard StoreActions.save(context, app: app) else { return }
        app.play(.impact(weight: .medium))
        dismiss()
    }
}
