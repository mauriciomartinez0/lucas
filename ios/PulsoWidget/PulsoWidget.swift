import PulsoCore
import SwiftData
import SwiftUI
import WidgetKit

/// This month in the Personal list (docs/design/SPEC.md §3.7).
struct MonthEntry: TimelineEntry {
    /// A category with what is left of its budget or, without budgets, what was spent.
    struct Item: Hashable, Identifiable {
        let id: CategoryID
        let emoji: String
        let name: String
        let amount: Money
    }

    let date: Date
    var spent: Money = .zero()
    /// Sum over the budgeted categories; `nil` without budgets.
    var budget: BudgetProgress?
    /// With budgets, the ones with least left first; without them, the largest first.
    var items: [Item] = []
    /// The store could not be opened: no amounts are shown.
    var isUnavailable = false

    static let maxItems = 6

    static func sample(date: Date = .now) -> MonthEntry {
        func pesos(_ value: Int64) -> Money { Money(minorUnits: value * 100) }
        let left: [(CategoryID, Int64)] = [
            (DefaultCategories.entertainmentID, -17_000), (DefaultCategories.utilitiesID, -15_000),
            (DefaultCategories.restaurantsID, 20_000), (DefaultCategories.shoppingID, 22_000),
            (DefaultCategories.transportID, 64_000), (DefaultCategories.healthID, 76_000),
        ]
        return MonthEntry(
            date: date,
            spent: pesos(1_049_000),
            budget: BudgetProgress(spent: pesos(1_049_000), limit: pesos(1_199_000)),
            items: left.compactMap { id, amount in
                DefaultCategories.category(for: id).map { Item(id: id, emoji: $0.emoji, name: $0.name, amount: pesos(amount)) }
            }
        )
    }
}

struct MonthProvider: TimelineProvider {
    func placeholder(in context: Context) -> MonthEntry { .sample() }

    func getSnapshot(in context: Context, completion: @escaping (MonthEntry) -> Void) {
        completion(context.isPreview ? .sample() : Self.load(now: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MonthEntry>) -> Void) {
        let now = Date.now
        let entry = Self.load(now: now)
        // Refresh at the next local midnight; the app also reloads after every save.
        let nextMidnight = CalendarDay(containing: now).adding(days: 1).start()
        let refresh = entry.isUnavailable ? min(now.addingTimeInterval(15 * 60), nextMidnight) : nextMidnight
        completion(Timeline(entries: [entry], policy: .after(refresh)))
    }

    static func load(now: Date) -> MonthEntry {
        // A fresh container per load: the app may have replaced the store files ("Borrar todos los datos").
        guard SharedStore.storeExists, SharedStore.isPrepared, let container = try? SharedStore.makeContainer() else {
            return MonthEntry(date: now, isUnavailable: true)
        }
        let context = ModelContext(container)
        let month = Month(containing: now)
        let since = month.range().lowerBound
        guard
            let records = try? context.fetch(FetchDescriptor<TransactionRecord>(
                predicate: #Predicate { $0.deletedAt == nil && $0.date >= since }
            )),
            let categoryRecords = try? context.fetch(FetchDescriptor<CategoryRecord>()),
            let budgetRecords = try? context.fetch(FetchDescriptor<BudgetRecord>(predicate: RecordQueries.activeBudgets))
        else { return MonthEntry(date: now, isUnavailable: true) }

        let categories = CategoryLookup(categoryRecords.map(\.value))
        let transactions = records.map(\.value).filter { $0.listID == .personal }
        let budgets = budgetRecords.compactMap(\.value).filter { $0.listID == .personal }
        let summary = HomeSummary(transactions: transactions, budgets: budgets, month: month)

        let hasBudgets = summary.budget != nil
        var amounts: [(id: CategoryID, amount: Money)] = []
        for bar in summary.expenseBars {
            if !hasBudgets {
                amounts.append((bar.categoryID, bar.amount))
            } else if let limit = bar.limit {
                amounts.append((bar.categoryID, BudgetProgress(spent: bar.amount, limit: limit).remaining))
            }
        }
        if hasBudgets { amounts.sort { ($0.amount, $0.id) < ($1.amount, $1.id) } }
        return MonthEntry(
            date: now,
            spent: summary.spent,
            budget: summary.budget,
            items: amounts.prefix(MonthEntry.maxItems).map { item in
                let category = categories[item.id]
                return MonthEntry.Item(id: item.id, emoji: category.emoji, name: category.name, amount: item.amount)
            }
        )
    }
}

struct MonthWidgetView: View {
    let entry: MonthEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        Group {
            if entry.isUnavailable {
                unavailable
            } else if family == .systemMedium {
                if let budget = entry.budget { budgetLeft(budget) } else { monthSpend }
            } else {
                small
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // The widget has a fixed size: larger text would only be cut off.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .environment(\.colorScheme, .dark)
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(hex: 0x232325), Color(hex: 0x121213)], startPoint: .top, endPoint: .bottom)
        }
        .widgetURL(URL(string: isEmpty ? "pulso://voz" : "pulso://inicio"))
    }

    private var isEmpty: Bool { !entry.isUnavailable && entry.spent.isZero && entry.budget == nil }

    // MARK: Layouts

    /// Medium with budgets: "¿Cuánto queda?", the total left and one column per category.
    private func budgetLeft(_ budget: BudgetProgress) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    caption("Presupuesto")
                    Text("¿Cuánto queda?")
                        .font(Theme.font(20, .bold, relativeTo: .title3))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 0) {
                    caption("Total")
                    amount(budget.remaining, size: 20)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: leftText(budget.remaining)))
                .privacySensitive()
            }
            Spacer(minLength: 8)
            columns
        }
    }

    /// Medium without budgets: the month's spend, its largest categories and the microphone.
    private var monthSpend: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                spentBlock(size: 26)
                Spacer(minLength: 12)
                Link(destination: URL(string: "pulso://voz")!) {
                    Image(systemName: "mic")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Theme.coral))
                }
                .accessibilityLabel(Text("Dictar un movimiento"))
            }
            Spacer(minLength: 8)
            if entry.items.isEmpty {
                hint
            } else {
                columns
            }
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: Brand.name)
                .font(Theme.captionBold)
                .foregroundStyle(Theme.inkSecondary)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            spentBlock(size: 26)
            if isEmpty {
                hint
            } else if let budget = entry.budget {
                Text(verbatim: budget.isOver
                    ? String(localized: "\(short(budget.remaining)) sobre presupuesto")
                    : String(localized: "\(short(budget.remaining)) por gastar"))
                    .font(Theme.caption)
                    .foregroundStyle(budget.isOver ? Theme.negativeText : Theme.inkSecondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .accessibilityLabel(Text(verbatim: leftText(budget.remaining)))
                    .privacySensitive()
            }
        }
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: Brand.name)
                .font(Theme.captionBold)
                .foregroundStyle(Theme.inkSecondary)
            Spacer(minLength: 0)
            Text("Abre \(Brand.name) para ver tus datos")
                .font(Theme.font(14, .semibold))
                .foregroundStyle(Theme.ink)
        }
    }

    // MARK: Pieces

    private var hint: some View {
        Text("Toca para dictar tu primer gasto")
            .font(Theme.caption)
            .foregroundStyle(Theme.inkSecondary)
            .lineLimit(2)
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(Theme.caption)
            .foregroundStyle(Theme.inkSecondary)
            .lineLimit(1)
    }

    private func spentBlock(size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            caption("Gastado este mes")
            amount(entry.spent, size: size)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Gastado este mes, \(MoneyFormatter.spokenString(entry.spent))"))
        .privacySensitive()
    }

    private func amount(_ money: Money, size: CGFloat) -> some View {
        Text(verbatim: MoneyFormatter.spacedString(money))
            .font(Theme.font(size, .extraBold, relativeTo: .title2))
            .foregroundStyle(money.minorUnits < 0 ? Theme.negativeText : Theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .widgetAccentable()
            .privacySensitive()
    }

    private var columns: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(entry.items) { item in
                VStack(spacing: 3) {
                    if renderingMode == .fullColor {
                        Text(verbatim: item.emoji).font(.system(size: 21))
                    } else {
                        // Tinted home screens flatten emoji to a silhouette.
                        Text(verbatim: item.name).font(Theme.font(10, .semibold, relativeTo: .caption2)).lineLimit(1)
                    }
                    Text(verbatim: MoneyFormatter.barString(item.amount))
                        .font(Theme.font(13, .bold, relativeTo: .caption))
                        .foregroundStyle(item.amount.minorUnits < 0 ? Theme.negativeText : Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .widgetAccentable()
                        .privacySensitive()
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: item.name + ", "
                    + (entry.budget == nil ? MoneyFormatter.spokenString(item.amount) : leftText(item.amount))))
                .privacySensitive()
            }
        }
    }

    /// "$ 40.000" without sign; the text around it says whether it is left or over.
    private func short(_ money: Money) -> String {
        MoneyFormatter.spacedString(Money(minorUnits: abs(money.minorUnits), currency: money.currency))
    }

    private func leftText(_ money: Money) -> String {
        let spoken = MoneyFormatter.spokenString(Money(minorUnits: abs(money.minorUnits), currency: money.currency))
        return money.minorUnits < 0
            ? String(localized: "\(spoken) sobre presupuesto")
            : String(localized: "Quedan \(spoken)")
    }
}

struct MonthWidget: Widget {
    var body: some WidgetConfiguration {
        // The kind identifies widgets already on the home screen: never change it.
        StaticConfiguration(kind: "PulsoMonthSpendWidget", provider: MonthProvider()) { entry in
            MonthWidgetView(entry: entry)
        }
        .configurationDisplayName("Presupuesto del mes")
        .description("Cuánto te queda en cada categoría o, sin presupuestos, cuánto llevas gastado.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct PulsoWidgetBundle: WidgetBundle {
    var body: some Widget {
        MonthWidget()
    }
}
