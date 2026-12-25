import Foundation

/// One vertical bar of the home chart.
public struct CategoryBar: Sendable, Hashable, Identifiable {
    public let categoryID: CategoryID
    public let amount: Money
    /// Monthly limit (expenses only).
    public let limit: Money?
    /// `amount` relative to the largest amount or limit of the chart, 0...1.
    public let amountFraction: Double
    /// `limit` on the same scale.
    public let limitFraction: Double?

    public var id: CategoryID { categoryID }

    /// Whole percentage of the limit used, as in `BudgetProgress` ("116"); `nil` without a positive limit.
    public var percentOfLimit: Int? {
        guard let limit, limit.isPositive else { return nil }
        return BudgetProgress(spent: amount, limit: limit).percent
    }

    public var isOverLimit: Bool { limit.map { amount > $0 } ?? false }
}

/// Everything the top of the home screen shows for one list and month.
public struct HomeSummary: Sendable, Hashable {
    public let spent: Money
    public let income: Money
    /// Sum over the budgeted categories; `nil` without budgets.
    public let budget: BudgetProgress?
    public let expenseBars: [CategoryBar]
    public let incomeBars: [CategoryBar]

    /// `income - spent`; may be negative.
    public var balance: Money { income.saturatingSubtracting(spent) }

    public func bars(_ kind: TransactionKind) -> [CategoryBar] { kind == .expense ? expenseBars : incomeBars }

    /// `transactions` and `budgets` must belong to one list. Bars are ordered by amount, largest first;
    /// a budgeted category appears even without spend.
    public init(
        transactions: some Sequence<Transaction>,
        budgets: some Sequence<Budget>,
        month: Month,
        timeZone: TimeZone = .bogota,
        currency: Currency = .cop
    ) {
        let range = month.range(in: timeZone)
        let inMonth = transactions.filter { range.contains($0.date) && $0.amount.currency == currency }
        let statuses = Analytics.budgetStatuses(budgets: budgets, transactions: inMonth, in: month, timeZone: timeZone)
            .filter { $0.budget.monthlyLimit.currency == currency }
        let totals = Analytics.totals(inMonth, in: month, timeZone: timeZone, currency: currency)
        spent = totals.spent
        income = totals.income
        budget = statuses.isEmpty ? nil : Analytics.budgetTotal(statuses, currency: currency)

        func sums(_ kind: TransactionKind) -> [CategoryID: Money] {
            var result: [CategoryID: Money] = [:]
            for t in inMonth where t.kind == kind {
                result[t.categoryID] = (result[t.categoryID] ?? .zero(currency)).saturatingAdding(t.amount)
            }
            return result
        }
        var expenses = sums(.expense)
        let limits = Dictionary(uniqueKeysWithValues: statuses.map { ($0.budget.categoryID, $0.budget.monthlyLimit) })
        for id in limits.keys where expenses[id] == nil { expenses[id] = .zero(currency) }
        expenseBars = Self.makeBars(expenses, limits: limits)
        incomeBars = Self.makeBars(sums(.income), limits: [:])
    }

    private static func makeBars(_ amounts: [CategoryID: Money], limits: [CategoryID: Money]) -> [CategoryBar] {
        let largest = max(1, (amounts.values.map(\.minorUnits) + limits.values.map(\.minorUnits)).max() ?? 1)
        return amounts
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map { id, amount in
                CategoryBar(
                    categoryID: id,
                    amount: amount,
                    limit: limits[id],
                    amountFraction: Double(amount.minorUnits) / Double(largest),
                    limitFraction: limits[id].map { Double($0.minorUnits) / Double(largest) }
                )
            }
    }
}
