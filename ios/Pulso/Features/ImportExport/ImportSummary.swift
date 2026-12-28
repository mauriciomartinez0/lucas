import PulsoCore
import SwiftUI

/// What importing a file would change, before the user accepts it.
struct ImportSummary: View {
    let plan: ImportPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            card
            VStack(spacing: 20) {
                if !plan.completed.isEmpty {
                    SettingsRow(
                        emoji: "🔗",
                        title: Text("\(plan.completed.count) ya estaban en la app"),
                        subtitle: Text("No se repiten: quedan con el título, el monto, la categoría y la cuenta de Money Manager.")
                    )
                }
                if !plan.transfers.isEmpty {
                    SettingsRow(
                        emoji: "🔄",
                        title: plan.transfers.count == 1 ? Text("1 traslado") : Text("\(plan.transfers.count) traslados"),
                        subtitle: Text("Entre tus cuentas. No son gastos ni ingresos.")
                    )
                }
                if !newCategories.isEmpty {
                    SettingsRow(
                        emoji: "🗂️",
                        title: newCategories.count == 1 ? Text("1 categoría nueva") : Text("\(newCategories.count) categorías nuevas"),
                        subtitle: Text(verbatim: newCategories.map(\.name).joined(separator: ", "))
                    )
                }
                if newCategories.count < plan.categories.count {
                    SettingsRow(
                        emoji: "🎨",
                        title: Text("Tus cambios a las categorías"),
                        subtitle: Text("Nombre, emoji, color, orden y cuáles están ocultas.")
                    )
                }
                if !plan.lists.isEmpty {
                    SettingsRow(
                        emoji: "📋",
                        title: plan.lists.count == 1 ? Text("1 lista") : Text("\(plan.lists.count) listas"),
                        subtitle: Text(verbatim: plan.lists.map(\.name).joined(separator: ", "))
                    )
                }
                if !plan.budgets.isEmpty {
                    SettingsRow(
                        emoji: "🎯",
                        title: plan.budgets.count == 1 ? Text("1 presupuesto") : Text("\(plan.budgets.count) presupuestos"),
                        subtitle: Text("Se ven con el modo avanzado.")
                    )
                }
                if !plan.recurring.isEmpty {
                    SettingsRow(
                        emoji: "🔁",
                        title: plan.recurring.count == 1 ? Text("1 recurrente") : Text("\(plan.recurring.count) recurrentes"),
                        subtitle: Text("Se crean solos cuando toca, también los pendientes desde esta copia.")
                    )
                }
                if plan.alreadyImported > 0 {
                    SettingsRow(
                        emoji: "✅",
                        title: Text("\(plan.alreadyImported) ya los tienes"),
                        subtitle: Text("Se quedan como están.")
                    )
                }
                if plan.skipped > 0 {
                    SettingsRow(
                        emoji: "⚠️",
                        title: plan.skipped == 1 ? Text("1 no se puede traer") : Text("\(plan.skipped) no se pueden traer"),
                        subtitle: Text("Están en otra moneda o no tienen un monto válido.")
                    )
                }
            }
            if !plan.balances.isEmpty {
                SettingsField(title: "Así quedan tus cuentas") {
                    VStack(spacing: 20) {
                        ForEach(plan.balances) { AccountRow(item: $0, showsChevron: false) }
                    }
                    if plan.source == .moneyManager {
                        Text("Las correcciones de saldo que hiciste en Money Manager van en el saldo inicial, no como gastos.")
                            .font(Theme.font(13, relativeTo: .footnote))
                            .foregroundStyle(Theme.inkSecondary)
                    }
                }
            }
        }
    }

    /// The others are default ones the user changed.
    private var newCategories: [SpendingCategory] { plan.categories.filter { !$0.isDefault } }

    private var card: some View {
        let count = plan.added.count + plan.completed.count
        return VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: MovementCount.text(count))
                .font(Theme.font(30, .extraBold, relativeTo: .title))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let dates = plan.dates {
                Text("Del \(day(dates.lowerBound)) al \(day(dates.upperBound))")
                    .font(Theme.font(13, relativeTo: .footnote))
                    .foregroundStyle(Theme.inkSecondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.fill))
        .accessibilityElement(children: .combine)
    }

    private func day(_ date: Date) -> String { SpanishDates.mediumDay(CalendarDay(containing: date)) }
}
