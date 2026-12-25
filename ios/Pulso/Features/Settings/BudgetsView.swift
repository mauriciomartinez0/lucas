import PulsoCore
import SwiftData
import SwiftUI

/// Ajustes → Presupuestos: monthly limits of the list and month on the home screen.
struct BudgetsView: View {
    private struct Editor: Identifiable {
        let category: SpendingCategory
        var id: CategoryID { category.id }
    }

    @Environment(AppModel.self) private var app
    @Query(filter: RecordQueries.activeTransactions) private var records: [TransactionRecord]
    @Query(sort: \CategoryRecord.sortOrder) private var categoryRecords: [CategoryRecord]
    @Query(filter: RecordQueries.activeBudgets) private var budgetRecords: [BudgetRecord]
    @Query(sort: \ListRecord.sortOrder) private var lists: [ListRecord]
    @State private var editor: Editor?

    var body: some View {
        let list = lists.first { $0.id == app.listID.rawValue }?.value ?? .personal
        // Limits are set from the current month on, whatever month the home screen shows.
        let month = Month(containing: .now)
        let transactions = records.lazy.map(\.value).filter { $0.listID == list.id }
        let categories = categoryRecords.map(\.value)
        let lookup = CategoryLookup(categories)
        let statuses = Analytics.budgetStatuses(
            budgets: budgetRecords.compactMap(\.value).filter { $0.listID == list.id },
            transactions: transactions,
            in: month
        ).sorted {
            $0.progress.percent != $1.progress.percent
                ? $0.progress.percent > $1.progress.percent
                : $0.budget.categoryID < $1.budget.categoryID
        }
        let budgeted = Set(statuses.map(\.budget.categoryID))
        let spent = Analytics.spendByCategory(transactions, in: month)
        let others = CategoryOrdering.sorted(categories.filter { !$0.isHidden && !budgeted.contains($0.id) })

        SettingsPage(title: "Presupuestos") {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text(verbatim: "\(list.emoji) \(list.name) · \(SpanishDates.monthYear(month))")
                        .font(Theme.font(14, .semibold, relativeTo: .subheadline))
                        .foregroundStyle(Theme.inkSecondary)

                    if statuses.isEmpty {
                        Text("Ponle un límite mensual a una categoría y mira cuánto te queda.")
                            .font(Theme.body)
                            .foregroundStyle(Theme.inkSecondary)
                    } else {
                        total(Analytics.budgetTotal(statuses))
                        ForEach(statuses, id: \.budget.id) { status in
                            let category = lookup[status.budget.categoryID]
                            Button { editor = Editor(category: category) } label: {
                                BudgetRow(category: category, progress: status.progress)
                            }
                            .buttonStyle(PressScaleStyle())
                        }
                    }

                    if !others.isEmpty {
                        Text("Sin presupuesto")
                            .font(Theme.font(18, .bold))
                            .foregroundStyle(Theme.ink)
                            .accessibilityAddTraits(.isHeader)
                            .padding(.top, 6)
                        ForEach(others) { category in
                            unbudgetedRow(category, spent: spent[category.id])
                        }
                    }
                }
                .padding(.horizontal, Theme.contentMargin)
                .padding(.bottom, 24)
            }
        }
        .sheet(item: $editor) { BudgetEditorSheet(category: $0.category, list: list) }
    }

    private func total(_ progress: BudgetProgress) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(progress.isOver ? "Te pasaste por" : "Te quedan")
                .font(Theme.font(13, relativeTo: .footnote))
                .foregroundStyle(Theme.inkSecondary)
            Text(verbatim: MoneyFormatter.spacedString(progress.isOver ? progress.overBy : progress.remaining))
                .font(Theme.font(30, .extraBold, relativeTo: .title))
                .foregroundStyle(progress.isOver ? Theme.negativeText : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            BudgetBar(progress: progress, tint: Theme.ink, track: Theme.surface)
            Text("\(MoneyFormatter.spacedString(progress.spent)) de \(MoneyFormatter.spacedString(progress.limit))")
                .font(Theme.font(13, relativeTo: .footnote))
                .foregroundStyle(Theme.inkSecondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.fill))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: BudgetSpeech.text(String(localized: "Total"), progress)))
    }

    private func unbudgetedRow(_ category: SpendingCategory, spent: Money?) -> some View {
        Button { editor = Editor(category: category) } label: {
            SettingsRow(
                emoji: category.emoji,
                tint: Theme.tint(category.colorHex),
                title: Text(verbatim: category.name),
                subtitle: spent.map { Text("Llevas \(MoneyFormatter.spacedString($0))") }
            ) {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 32, height: 32)
                    .overlay(Circle().strokeBorder(Theme.outline, lineWidth: 1))
            }
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(Text("Definir presupuesto para \(category.name)"))
    }
}

private enum BudgetSpeech {
    static func text(_ name: String, _ progress: BudgetProgress) -> String {
        let use = String(localized: "\(MoneyFormatter.spokenString(progress.spent)) de \(MoneyFormatter.spokenString(progress.limit))")
        let rest = progress.isOver
            ? String(localized: "te pasaste por \(MoneyFormatter.spokenString(progress.overBy))")
            : String(localized: "te quedan \(MoneyFormatter.spokenString(progress.remaining))")
        return [name, use, rest].joined(separator: ", ")
    }
}

private struct BudgetBar: View {
    let progress: BudgetProgress
    let tint: Color
    var track: Color = Theme.fill

    var body: some View {
        Capsule()
            .fill(track)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(progress.isOver ? Theme.coral : tint)
                        .frame(width: max(8, proxy.size.width * progress.barFraction))
                        .opacity(progress.barFraction > 0 ? 1 : 0)
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
    }
}

private struct BudgetRow: View {
    let category: SpendingCategory
    let progress: BudgetProgress
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 19))
        layout {
            EmojiCircle(category)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: category.name).font(Theme.bodyBold).foregroundStyle(Theme.ink)
                    Spacer(minLength: 8)
                    Text(verbatim: "\(progress.percent)%").font(Theme.bodyBold).foregroundStyle(Theme.ink)
                }
                // The bar uses ink: pastel tints are too faint to read a proportion on white.
                BudgetBar(progress: progress, tint: Theme.ink)
                HStack(alignment: .firstTextBaseline) {
                    Text("\(MoneyFormatter.spacedString(progress.spent)) de \(MoneyFormatter.spacedString(progress.limit))")
                    if progress.isOver {
                        Spacer(minLength: 8)
                        Text("+\(MoneyFormatter.spacedString(progress.overBy))").foregroundStyle(Theme.negativeText)
                    }
                }
                .font(Theme.font(13, relativeTo: .footnote))
                .foregroundStyle(Theme.inkSecondary)
            }
            .multilineTextAlignment(.leading)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: BudgetSpeech.text(category.name, progress)))
        .accessibilityHint(Text("Edita el presupuesto"))
    }
}

/// Sets one category's limit in one list, from the current month forward (`BudgetPlanning`).
private struct BudgetEditorSheet: View {
    let category: SpendingCategory
    let list: SpendingList

    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: RecordQueries.activeTransactions) private var records: [TransactionRecord]
    @Query(filter: RecordQueries.activeBudgets) private var budgetRecords: [BudgetRecord]

    @State private var amount = Money.zero()
    @State private var didSetUp = false
    @State private var isConfirmingDelete = false

    /// Only this list's budgets: each list has its own.
    private var budgets: [Budget] {
        budgetRecords.compactMap(\.value).filter { $0.listID == list.id }
    }

    var body: some View {
        let currentMonth = Month(containing: .now)
        let current = Analytics.effectiveBudgets(budgets, in: currentMonth).first { $0.categoryID == category.id }
        let lastMonthSpent = Analytics.spendByCategory(
            records.lazy.map(\.value).filter { $0.listID == list.id },
            in: currentMonth.previous
        )[category.id] ?? .zero()

        EditorSheet(
            title: current == nil ? "Nuevo presupuesto" : "Editar presupuesto",
            canSave: amount.isPositive,
            onSave: { save(currentMonth: currentMonth) }
        ) {
            SettingsRow(
                emoji: category.emoji,
                tint: Theme.tint(category.colorHex),
                title: Text(verbatim: category.name),
                subtitle: Text("Desde \(SpanishDates.monthName(currentMonth.month)) en adelante")
            )
            .accessibilityElement(children: .combine)
            SettingsField(title: "Límite mensual") {
                SettingsAmountField(label: "Límite mensual", amount: $amount)
                if let suggestion = BudgetPlanning.suggestedLimit(lastMonthSpent: lastMonthSpent) {
                    Button { amount = suggestion } label: {
                        Text("Igual al mes pasado")
                            .font(Theme.font(14, .bold, relativeTo: .subheadline))
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Theme.fill))
                            .frame(minHeight: Theme.control)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressScaleStyle())
                    .accessibilityHint(Text(verbatim: MoneyFormatter.spokenString(suggestion)))
                    Text("Gastaste \(MoneyFormatter.spacedString(lastMonthSpent)) en \(category.name) el mes pasado.")
                        .font(Theme.font(13, relativeTo: .footnote))
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
            if current != nil {
                SettingsDeleteButton(title: "Eliminar presupuesto") { isConfirmingDelete = true }
                    .confirmationDialog(
                        Text("¿Eliminar el presupuesto de \(category.name)?"),
                        isPresented: $isConfirmingDelete,
                        titleVisibility: .visible
                    ) {
                        Button("Eliminar presupuesto", role: .destructive) {
                            dismiss()
                            StoreActions.deleteBudget(of: category.id, in: list.id, context: context, app: app, toasts: toasts)
                        }
                        Button("Cancelar", role: .cancel) {}
                    } message: {
                        Text("Tus movimientos no se borran.")
                    }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            guard !didSetUp else { return }
            didSetUp = true
            if let current { amount = current.monthlyLimit }
        }
    }

    private func save(currentMonth: Month) {
        switch BudgetPlanning.change(
            categoryID: category.id,
            monthlyLimit: amount,
            existing: budgets,
            currentMonth: currentMonth
        ) {
        case .insert(var budget):
            budget.listID = list.id
            context.insert(BudgetRecord(budget))
        case .update(let id, let limit):
            guard let record = budgetRecords.first(where: { $0.id == id }) else { return }
            record.limitMinor = limit.minorUnits
            record.currencyCode = limit.currency.rawValue
            record.updatedAt = .now
        }
        guard StoreActions.save(context, app: app) else { return }
        app.play(.success)
        dismiss()
    }
}
