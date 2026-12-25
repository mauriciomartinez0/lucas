import Foundation

// MARK: - Budget progress

/// Visual level of a budget bar (design spec §4.4).
public enum BudgetLevel: Sendable, Hashable {
    /// Below 80 %.
    case normal
    /// 80–99 %.
    case warning
    /// 100 % or more.
    case over
}

/// Spent vs. limit, with the derived values the budget rows show. Integer math only.
public struct BudgetProgress: Sendable, Hashable {
    public static let warningPercent: Int64 = 80

    public let spent: Money
    public let limit: Money

    public init(spent: Money, limit: Money) {
        self.spent = spent
        self.limit = limit
    }

    /// `limit - spent`; negative when over.
    public var remaining: Money { limit.saturatingSubtracting(spent) }

    /// Amount over the limit (zero when not over).
    public var overBy: Money {
        isOver ? (spent.saturatingSubtracting(limit)) : .zero(limit.currency)
    }

    /// Strictly more than the limit was spent.
    public var isOver: Bool { spent > limit }

    /// Whole percent used, rounded down, capped at 999. A zero limit is 0 % with no spend, else 999 %.
    public var percent: Int {
        guard limit.minorUnits > 0 else { return spent.minorUnits > 0 ? 999 : 0 }
        let (scaled, overflow) = max(spent.minorUnits, 0).multipliedReportingOverflow(by: 100)
        if overflow { return 999 }
        return Int(min(scaled / limit.minorUnits, 999))
    }

    /// Bar fill in 0...1 (clamped at 100 %).
    public var barFraction: Double {
        guard limit.minorUnits > 0 else { return spent.minorUnits > 0 ? 1 : 0 }
        return min(max(Double(spent.minorUnits) / Double(limit.minorUnits), 0), 1)
    }

    public var level: BudgetLevel {
        if limit.minorUnits <= 0 { return spent.minorUnits > 0 ? .over : .normal }
        if spent >= limit { return .over }
        let (scaled, overflow) = max(spent.minorUnits, 0).multipliedReportingOverflow(by: 100)
        let (threshold, overflow2) = limit.minorUnits.multipliedReportingOverflow(by: Self.warningPercent)
        if overflow || overflow2 { return .warning }
        return scaled >= threshold ? .warning : .normal
    }
}

extension BudgetStatus {
    public var progress: BudgetProgress { BudgetProgress(spent: spent, limit: budget.monthlyLimit) }
}

// MARK: - Budget changes

/// What to persist when the user sets a category's monthly budget.
public enum BudgetChange: Sendable, Hashable {
    /// Insert a new budget (it applies from its `startMonth` forward).
    case insert(Budget)
    /// Update the amount of an existing budget that already starts this month.
    case update(id: UUID, monthlyLimit: Money)
}

public enum BudgetPlanning {
    /// Budgets apply from the current month forward (design spec §4.4, PulsoCore README):
    /// a change never rewrites past months. If the category's latest budget already starts in
    /// `currentMonth`, its amount is updated; otherwise a new budget starting `currentMonth` is inserted.
    public static func change(
        categoryID: CategoryID,
        monthlyLimit: Money,
        existing: some Sequence<Budget>,
        currentMonth: Month,
        newID: UUID = UUID()
    ) -> BudgetChange {
        if let sameMonth = existing.first(where: { $0.categoryID == categoryID && $0.startMonth == currentMonth }) {
            return .update(id: sameMonth.id, monthlyLimit: monthlyLimit)
        }
        return .insert(Budget(id: newID, categoryID: categoryID, monthlyLimit: monthlyLimit, startMonth: currentMonth))
    }

    /// "Igual al mes pasado": last month's spend rounded up to a multiple of `step` (default $10.000).
    /// `nil` when nothing was spent.
    public static func suggestedLimit(lastMonthSpent: Money, step: Money = Money(minorUnits: 10_000 * 100)) -> Money? {
        guard lastMonthSpent.isPositive, step.isPositive else { return nil }
        let units = lastMonthSpent.minorUnits
        let stepUnits = step.minorUnits
        guard units <= Int64.max - stepUnits else { return nil }
        let (rounded, overflow) = ((units + stepUnits - 1) / stepUnits).multipliedReportingOverflow(by: stepUnits)
        guard !overflow else { return nil }
        return Money(minorUnits: rounded, currency: lastMonthSpent.currency)
    }
}

// MARK: - Analytics additions

extension Analytics {
    /// Sum of limits and spend over several budget statuses (the "Total" row).
    /// Statuses in other currencies than `currency` are ignored.
    public static func budgetTotal(_ statuses: some Sequence<BudgetStatus>, currency: Currency = .cop) -> BudgetProgress {
        var spent = Money.zero(currency)
        var limit = Money.zero(currency)
        for status in statuses where status.budget.monthlyLimit.currency == currency {
            spent = spent.saturatingAdding(status.spent)
            limit = limit.saturatingAdding(status.budget.monthlyLimit)
        }
        return BudgetProgress(spent: spent, limit: limit)
    }

    /// Distinct months that contain at least one transaction, newest first.
    public static func monthsWithData(_ transactions: some Sequence<Transaction>, timeZone: TimeZone = .bogota) -> [Month] {
        Set(transactions.map { Month(containing: $0.date, timeZone: timeZone) }).sorted(by: >)
    }
}
