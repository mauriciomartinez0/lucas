import Foundation

/// What importing a file would change. Nothing is stored until the user accepts it.
public struct ImportPlan: Sendable {
    public enum Source: Sendable { case moneyManager, appBackup }

    public var source: Source
    /// New lists, and Personal when the file has it with changes.
    public var lists: [SpendingList] = []
    /// New accounts, or ones from an earlier import whose first balance changed.
    public var accounts: [Account] = []
    /// New categories, and default ones the file has with changes.
    public var categories: [SpendingCategory] = []
    public var added: [Transaction] = []
    /// Movements the app already had: same `id`, with the file's values.
    public var completed: [Transaction] = []
    public var transfers: [AccountTransfer] = []
    public var budgets: [Budget] = []
    public var recurring: [RecurringRule] = []
    /// Movements and transfers that stay as they are, because an earlier import or the app has them.
    public var alreadyImported = 0
    /// Movements and transfers that can't be stored: another currency, or no valid amount.
    public var skipped = 0
    /// How each account of the file ends up.
    public var balances: [AccountBalance] = []

    public init(source: Source) { self.source = source }

    public var isEmpty: Bool {
        lists.isEmpty && accounts.isEmpty && categories.isEmpty && added.isEmpty && completed.isEmpty
            && transfers.isEmpty && budgets.isEmpty && recurring.isEmpty
    }

    /// First and last day of what is imported.
    public var dates: ClosedRange<Date>? {
        let dates = (added + completed).map(\.date) + transfers.map(\.date)
        guard let first = dates.min(), let last = dates.max() else { return nil }
        return first...last
    }
}
