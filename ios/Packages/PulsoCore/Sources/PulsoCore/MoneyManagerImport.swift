import Foundation

/// What a backup of Money Manager (Realbyte) for iPhone contains, as its database stores it.
/// Rows the user deleted there are left out, except accounts: transfers may still name them.
public struct MoneyManagerBackup: Sendable {
    public struct Account: Sendable {
        public var id: String
        public var name: String
        /// Kind of account; see `MoneyManagerImport.emoji(forGroup:)`.
        public var groupID: String
        public var isDeleted: Bool

        public init(id: String, name: String, groupID: String, isDeleted: Bool) {
            self.id = id
            self.name = name
            self.groupID = groupID
            self.isDeleted = isDeleted
        }
    }

    public struct Category: Sendable {
        public var id: String
        /// May start with an emoji: "🍜 Comida".
        public var name: String
        public var parentID: String?

        public init(id: String, name: String, parentID: String?) {
            self.id = id
            self.name = name
            self.parentID = parentID
        }
    }

    public struct Entry: Sendable {
        public var id: String
        /// "0" income, "1" expense, "3" and "4" the two sides of a transfer (out and in).
        public var type: String
        public var amount: Double
        public var currencyCode: String
        public var date: Date
        public var title: String
        public var note: String
        public var accountID: String
        public var categoryID: String
        /// Transfers only: the other account, and what both sides have in common.
        public var otherAccountID: String
        public var transferID: String

        public init(
            id: String, type: String, amount: Double, currencyCode: String = "COP", date: Date, title: String = "",
            note: String = "", accountID: String, categoryID: String = "", otherAccountID: String = "", transferID: String = ""
        ) {
            self.id = id
            self.type = type
            self.amount = amount
            self.currencyCode = currencyCode
            self.date = date
            self.title = title
            self.note = note
            self.accountID = accountID
            self.categoryID = categoryID
            self.otherAccountID = otherAccountID
            self.transferID = transferID
        }
    }

    public var accounts: [Account]
    public var categories: [Category]
    public var entries: [Entry]

    public init(accounts: [Account], categories: [Category], entries: [Entry]) {
        self.accounts = accounts
        self.categories = categories
        self.entries = entries
    }
}

/// What importing a backup would change. Nothing is stored until the user accepts it.
public struct ImportPlan: Sendable {
    /// New accounts, or ones from an earlier import whose first balance changed.
    public var accounts: [Account] = []
    public var categories: [SpendingCategory] = []
    public var added: [Transaction] = []
    /// Movements the app already had: same `id`, with the backup's values.
    public var completed: [Transaction] = []
    public var transfers: [AccountTransfer] = []
    /// Movements and transfers stored by an earlier import.
    public var alreadyImported = 0
    /// Rows that can't be stored: another currency, or no valid amount.
    public var skipped = 0
    /// How each account of the backup ends up.
    public var balances: [AccountBalance] = []

    public var isEmpty: Bool {
        accounts.isEmpty && categories.isEmpty && added.isEmpty && completed.isEmpty && transfers.isEmpty
    }

    /// First and last day of what is imported.
    public var dates: ClosedRange<Date>? {
        let dates = (added + completed).map(\.date) + transfers.map(\.date)
        guard let first = dates.min(), let last = dates.max() else { return nil }
        return first...last
    }
}

public enum MoneyManagerImport {
    /// What the app already stores. `transactions` includes the ones just deleted, so that importing again
    /// does not bring them back.
    public struct Existing: Sendable {
        public var accounts: [Account]
        public var categories: [SpendingCategory]
        public var transactions: [Transaction]
        public var deleted: Set<UUID>
        public var transfers: [AccountTransfer]

        public init(
            accounts: [Account] = [], categories: [SpendingCategory] = DefaultCategories.all,
            transactions: [Transaction] = [], deleted: Set<UUID> = [], transfers: [AccountTransfer] = []
        ) {
            self.accounts = accounts
            self.categories = categories
            self.transactions = transactions
            self.deleted = deleted
            self.transfers = transfers
        }
    }

    /// Category of the rows Money Manager adds when the user corrects a balance. They are neither expenses
    /// nor income, so they become part of the account's first balance.
    private static let adjustmentCategory = "-4"
    private static let prefix = "mm-"

    public static func plan(_ backup: MoneyManagerBackup, existing: Existing, timeZone: TimeZone = .bogota) -> ImportPlan {
        var plan = ImportPlan()
        let rows = backup.entries.compactMap { entry -> Row? in
            guard let row = Row(entry) else {
                // Both sides of a transfer are one thing for the user.
                if entry.type != "4" { plan.skipped += 1 }
                return nil
            }
            return row
        }

        let accountIDs = planAccounts(backup, rows: rows, existing: existing, into: &plan, timeZone: timeZone)
        let categoryIDs = planCategories(backup, rows: rows, existing: existing, into: &plan)
        planMovements(rows, accountIDs: accountIDs, categoryIDs: categoryIDs, existing: existing, into: &plan, timeZone: timeZone)
        planTransfers(rows, accountIDs: accountIDs, existing: existing, into: &plan)

        let updated = Set(plan.accounts.map(\.id))
        let completed = Set(plan.completed.map(\.id))
        let involved = Set(accountIDs.values)
        plan.balances = AccountLedger.balances(
            of: (existing.accounts.filter { !updated.contains($0.id) } + plan.accounts)
                .filter { involved.contains($0.id) }
                .sorted { $0.sortOrder < $1.sortOrder },
            transactions: existing.transactions.filter { !existing.deleted.contains($0.id) && !completed.contains($0.id) }
                + plan.added + plan.completed,
            transfers: existing.transfers + plan.transfers,
            timeZone: timeZone
        )
        return plan
    }

    /// A row with a usable amount.
    private struct Row {
        let entry: MoneyManagerBackup.Entry
        let amount: Money

        init?(_ entry: MoneyManagerBackup.Entry) {
            guard entry.currencyCode == Currency.cop.rawValue, ["0", "1", "3", "4"].contains(entry.type),
                  entry.amount.isFinite, abs(entry.amount) < 1e15 else { return nil }
            let amount = Money(minorUnits: Int64((entry.amount * 100).rounded()))
            guard amount.isPositive, amount <= ManualEntryDraft.maxAmount else { return nil }
            self.entry = entry
            self.amount = amount
        }

        var isMovement: Bool { entry.type == "0" || entry.type == "1" }
        var isAdjustment: Bool { isMovement && entry.categoryID == adjustmentCategory }
        var kind: TransactionKind { entry.type == "0" ? .income : .expense }
        var externalID: String { prefix + entry.id.lowercased() }
    }

    // MARK: Accounts

    /// Returns the app's account for each account of the backup that is still in use.
    private static func planAccounts(
        _ backup: MoneyManagerBackup, rows: [Row], existing: Existing, into plan: inout ImportPlan, timeZone: TimeZone
    ) -> [String: AccountID] {
        guard let first = rows.map(\.entry.date).min() else { return [:] }
        // Every row must count from the first balance, which includes the whole of its own day.
        let balanceDate = CalendarDay(containing: first, timeZone: timeZone).start(in: timeZone).addingTimeInterval(-1)
        var adjustments: [String: Money] = [:]
        for row in rows where row.isAdjustment {
            let before = adjustments[row.entry.accountID] ?? .zero()
            adjustments[row.entry.accountID] = row.kind == .income
                ? before.saturatingAdding(row.amount) : before.saturatingSubtracting(row.amount)
        }
        let used = Set(rows.map(\.entry.accountID))
        var ids: [String: AccountID] = [:]
        var sortOrder = (existing.accounts.map(\.sortOrder).max() ?? -1) + 1

        for source in backup.accounts where !source.isDeleted && used.contains(source.id) {
            let id = AccountID(rawValue: prefix + source.id.lowercased())
            let opening = adjustments[source.id] ?? .zero()
            if var account = existing.accounts.first(where: { $0.id == id }) {
                ids[source.id] = id
                // Later than the first row, the balance is one the user typed here.
                if account.balanceDate < first, account.knownBalance != opening || account.balanceDate != balanceDate {
                    account.knownBalance = opening
                    account.balanceDate = balanceDate
                    plan.accounts.append(account)
                }
                continue
            }
            let name = String(source.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Account.maxNameLength))
            // The balance the user typed in the app already includes what happened before.
            if let account = existing.accounts.first(where: { key($0.name) == key(name) }) {
                ids[source.id] = account.id
                continue
            }
            plan.accounts.append(Account(
                id: id, name: Account.validName(name) ?? "Cuenta", emoji: emoji(forGroup: source.groupID),
                knownBalance: opening, balanceDate: balanceDate, sortOrder: sortOrder
            ))
            ids[source.id] = id
            sortOrder += 1
        }
        return ids
    }

    /// Money Manager's fixed groups: 1 accounts, 2 credit cards, 3 debit cards, 4 savings, 11 cash.
    private static func emoji(forGroup id: String) -> String {
        switch id {
        case "1": "🏦"
        case "2", "3": "💳"
        case "4": "🐷"
        case "11": "💵"
        default: "💰"
        }
    }

    // MARK: Categories

    /// Categories of Money Manager that the app has under another name.
    private static let sameCategory: [String: CategoryID] = [
        "otro": DefaultCategories.otherID,
        "mantenimiento del hogar": DefaultCategories.homeID,
    ]

    private static let categoryEmoji: [String: String] = [
        "cuota": "🧾", "favor": "🤝", "prestamo": "🏦", "youtube": "📺", "trago": "🍺", "dona": "🍩",
    ]

    /// Returns the app's category for each one of the backup that has movements. Money Manager keeps separate
    /// categories for income and expenses; here "Favor" and "favor" are the same one.
    private static func planCategories(
        _ backup: MoneyManagerBackup, rows: [Row], existing: Existing, into plan: inout ImportPlan
    ) -> [String: CategoryID] {
        let byID = Dictionary(backup.categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // Subcategories count as their parent.
        func root(_ id: String) -> MoneyManagerBackup.Category? {
            guard let category = byID[id] else { return nil }
            return category.parentID.flatMap { byID[$0] } ?? category
        }
        let used = Set(rows.filter { $0.isMovement && !$0.isAdjustment }.compactMap { root($0.entry.categoryID)?.id })
        var known = Dictionary(existing.categories.map { (key($0.name), $0.id) }, uniquingKeysWith: { first, _ in first })
        let knownIDs = Set(existing.categories.map(\.id))
        var sortOrder = (existing.categories.map(\.sortOrder).max() ?? -1) + 1
        var ids: [String: CategoryID] = [:]

        for source in backup.categories where used.contains(source.id) {
            let sourceKey = key(source.name)
            let id = CategoryID(rawValue: prefix + source.id.lowercased())
            if knownIDs.contains(id) {
                // Imported before, and perhaps renamed since.
                known[sourceKey] = id
            } else if known[sourceKey] == nil {
                if let same = sameCategory[sourceKey] {
                    known[sourceKey] = same
                } else {
                    let swatches = CategoryStyleOptions.swatches
                    plan.categories.append(SpendingCategory(
                        id: id,
                        name: categoryName(source.name),
                        emoji: emoji(forCategory: source.name),
                        colorHex: swatches[sortOrder % swatches.count].hex,
                        sortOrder: sortOrder
                    ))
                    known[sourceKey] = id
                    sortOrder += 1
                }
            }
            ids[source.id] = known[sourceKey]
        }
        for category in backup.categories where ids[category.id] == nil {
            ids[category.id] = root(category.id).flatMap { ids[$0.id] }
        }
        return ids
    }

    /// "🍜 Comida" → "Comida", "préstamo" → "Préstamo".
    private static func categoryName(_ raw: String) -> String {
        let text = raw.drop { !$0.isLetter && !$0.isNumber }.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = String((text.prefix(1).uppercased() + text.dropFirst()).prefix(CategoryNameValidation.maxLength))
        return name.isEmpty ? "Sin nombre" : name
    }

    private static func emoji(forCategory raw: String) -> String {
        // Some old emoji are plain symbols unless they carry the variation selector.
        let symbol = raw.prefix { !$0.isLetter && !$0.isNumber }.trimmingCharacters(in: .whitespacesAndNewlines)
        return CategoryStyleOptions.singleEmoji(in: raw) ?? CategoryStyleOptions.singleEmoji(in: symbol + "\u{FE0F}")
            ?? categoryEmoji[key(raw)] ?? "🏷️"
    }

    private static func key(_ name: String) -> String { Dedupe.normalizeMerchant(name) ?? name.lowercased() }

    // MARK: Movements

    private static func planMovements(
        _ rows: [Row], accountIDs: [String: AccountID], categoryIDs: [String: CategoryID],
        existing: Existing, into plan: inout ImportPlan, timeZone: TimeZone
    ) {
        let imported = Set(existing.transactions.compactMap(\.externalID))
        var new: [Row] = []
        for row in rows where row.isMovement && !row.isAdjustment {
            if imported.contains(row.externalID) { plan.alreadyImported += 1 } else { new.append(row) }
        }
        let matches = matches(new, in: existing, timeZone: timeZone)

        for (index, row) in new.enumerated() {
            let title = row.entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let note = row.entry.note.trimmingCharacters(in: .whitespacesAndNewlines)
            var transaction = matches[index] ?? Transaction(amount: row.amount, date: row.entry.date)
            // The name the bank gave it, which the backup doesn't have.
            let bankName = transaction.merchant
            transaction.amount = row.amount
            transaction.kind = row.kind
            transaction.date = row.entry.date
            transaction.categoryID = categoryIDs[row.entry.categoryID] ?? DefaultCategories.otherID
            transaction.accountID = accountIDs[row.entry.accountID]
            transaction.externalID = row.externalID
            transaction.status = .confirmed
            if !title.isEmpty { transaction.merchant = title }
            if !note.isEmpty {
                transaction.note = note
            } else if transaction.note == nil, let bankName, bankName != transaction.merchant {
                transaction.note = bankName
            }
            if matches[index] == nil { plan.added.append(transaction) } else { plan.completed.append(transaction) }
        }
    }

    /// The movement the app already has for some of the new rows, by index. Each is used once, closest first.
    private static func matches(_ rows: [Row], in existing: Existing, timeZone: TimeZone) -> [Int: Transaction] {
        var pairs: [(distance: TimeInterval, row: Int, movement: Int)] = []
        let movements = existing.transactions.filter {
            !existing.deleted.contains($0.id) && !($0.externalID?.hasPrefix(prefix) ?? false)
        }
        for (movementIndex, movement) in movements.enumerated() {
            for (rowIndex, row) in rows.enumerated()
            where row.kind == movement.kind && isSame(row, movement, timeZone: timeZone) {
                pairs.append((abs(row.entry.date.timeIntervalSince(movement.date)), rowIndex, movementIndex))
            }
        }
        var result: [Int: Transaction] = [:]
        var taken = Set<Int>()
        for pair in pairs.sorted(by: { ($0.distance, $0.row, $0.movement) < ($1.distance, $1.row, $1.movement) })
        where result[pair.row] == nil && taken.insert(pair.movement).inserted {
            result[pair.row] = movements[pair.movement]
        }
        return result
    }

    private static func isSame(_ row: Row, _ movement: Transaction, timeZone: TimeZone) -> Bool {
        guard abs(row.entry.date.timeIntervalSince(movement.date)) <= 86_400 else { return false }
        guard movement.source == .email else {
            return row.amount == movement.amount
                && CalendarDay(containing: row.entry.date, timeZone: timeZone) == CalendarDay(containing: movement.date, timeZone: timeZone)
        }
        // Bank messages have the exact amount and time; people round "48.350" to "48.000" and write it later.
        if row.amount == movement.amount { return true }
        let thousand: Int64 = 100_000
        return row.amount.minorUnits % thousand == 0
            && movement.amount.minorUnits >= 10 * thousand
            && abs(row.amount.minorUnits - movement.amount.minorUnits) < thousand
    }

    // MARK: Transfers

    private static func planTransfers(
        _ rows: [Row], accountIDs: [String: AccountID], existing: Existing, into plan: inout ImportPlan
    ) {
        let imported = Set(existing.transfers.map(\.id))
        for row in rows where row.entry.type == "3" {
            // A transfer with an account deleted in Money Manager is still part of the other one's balance.
            func account(_ id: String) -> AccountID { accountIDs[id] ?? AccountID(rawValue: prefix + id.lowercased()) }
            let title = row.entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let id = UUID(uuidString: row.entry.transferID),
                  accountIDs[row.entry.accountID] != nil || accountIDs[row.entry.otherAccountID] != nil else {
                plan.skipped += 1
                continue
            }
            let transfer = AccountTransfer(
                id: id, amount: row.amount, from: account(row.entry.accountID), to: account(row.entry.otherAccountID),
                date: row.entry.date, note: title.isEmpty ? nil : title
            )
            if imported.contains(id) {
                plan.alreadyImported += 1
            } else if transfer.isValid {
                plan.transfers.append(transfer)
            } else {
                plan.skipped += 1
            }
        }
    }
}
