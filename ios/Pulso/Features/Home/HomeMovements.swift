import PulsoCore
import SwiftUI

/// Movements grouped by day, each day under a date pill and its total.
struct HomeMovements: View {
    let content: HomeContent
    let edit: (UUID) -> Void
    let delete: (UUID) -> Void

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // Read so the days are named again when the app comes back, maybe on another day.
        let _ = scenePhase
        let today = CalendarDay(containing: .now)
        LazyVStack(spacing: 0) {
            ForEach(content.groups, id: \.day) { group in
                dayHeader(group, today: today)
                    .padding(.top, group.day == content.groups.first?.day ? 0 : 18)
                    .padding(.bottom, 8)
                ForEach(group.transactions) { transaction in
                    row(transaction)
                }
            }
        }
    }

    // MARK: Day

    private func dayHeader(_ group: DayGroup, today: CalendarDay) -> some View {
        let total = content.isAdvanced ? group.income.saturatingSubtracting(group.spent) : group.spent
        let day = pill(SpanishDates.dayPill(group.day, today: today))
        let amount = pill(MoneyFormatter.spacedString(total))
        return ViewThatFits(in: .horizontal) {
            HStack {
                day
                Spacer(minLength: 8)
                amount
            }
            VStack(alignment: .leading, spacing: 4) {
                day
                amount
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Theme.margin)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim:
            SpanishDates.dayHeader(group.day, today: today) + ", " + MoneyFormatter.spokenString(total)
        ))
        .accessibilityAddTraits(.isHeader)
    }

    private func pill(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Theme.caption)
            .foregroundStyle(Theme.inkSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 8)
            .frame(minHeight: 22)
            .background(FloatingSurface(Capsule()))
    }

    // MARK: Row

    private func row(_ transaction: CoreTransaction) -> some View {
        Button { edit(transaction.id) } label: {
            MovementRow(
                category: content.categories[transaction.categoryID],
                title: transaction.merchant,
                tags: transaction.tags,
                amount: transaction.amount,
                kind: transaction.kind,
                showsSign: content.isAdvanced,
                isRecurring: transaction.isRecurring,
                accountName: content.accountName(transaction.accountID)
            )
            .padding(.vertical, 8)
            .padding(.horizontal, Theme.contentMargin)
            .frame(minHeight: 90)
        }
        .buttonStyle(PressScaleStyle())
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 28, style: .continuous))
        .contextMenu {
            Button { edit(transaction.id) } label: { Label("Editar", systemImage: "pencil") }
            Button(role: .destructive) { delete(transaction.id) } label: { Label("Eliminar", systemImage: "trash") }
        }
        .accessibilityHint(Text("Edita el movimiento"))
        .accessibilityAction(named: Text("Eliminar")) { delete(transaction.id) }
    }
}
