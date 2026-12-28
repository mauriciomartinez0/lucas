import Foundation

/// Everything the user keeps in the app: what "Exportar" writes to a file and "Importar" reads from it.
///
/// Files people saved must open in every later version; `AppBackupTests` holds one. A field added to an
/// exported type has to be optional, or `currentVersion` goes up and `init(fileData:)` converts older files.
public struct AppBackup: Sendable, Hashable, Codable {
    public enum ReadError: Error {
        case notABackup
        /// Written by a later version of the app.
        case newerVersion
    }

    public var lists: [SpendingList]
    public var accounts: [Account]
    public var categories: [SpendingCategory]
    public var transactions: [Transaction]
    public var transfers: [AccountTransfer]
    public var budgets: [Budget]
    public var recurring: [RecurringRule]

    public init(
        lists: [SpendingList] = [.personal], accounts: [Account] = [], categories: [SpendingCategory] = DefaultCategories.all,
        transactions: [Transaction] = [], transfers: [AccountTransfer] = [], budgets: [Budget] = [],
        recurring: [RecurringRule] = []
    ) {
        self.lists = lists
        self.accounts = accounts
        self.categories = categories
        self.transactions = transactions
        self.transfers = transfers
        self.budgets = budgets
        self.recurring = recurring
    }

    // MARK: File

    private static let currentVersion = 1
    /// Like the `pulso://` scheme, it does not change with the app's name.
    private static let format = "pulso-backup"

    private struct Header: Codable {
        var format: String
        var version: Int
    }

    private struct File: Codable {
        var format: String
        var version: Int
        var data: AppBackup
    }

    public func fileData() throws -> Data {
        var data = self
        // Only the iPhone that encrypted it could read it.
        for index in data.transactions.indices { data.transactions[index].rawTextEncrypted = nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        // Dates keep the default format, seconds with all their decimals: balances depend on which of two
        // close moments came first (`AccountLedger`).
        return try encoder.encode(File(format: Self.format, version: Self.currentVersion, data: data))
    }

    /// Throws `ReadError`.
    public init(fileData: Data) throws {
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: fileData), header.format == Self.format else {
            throw ReadError.notABackup
        }
        guard header.version <= Self.currentVersion else { throw ReadError.newerVersion }
        guard let file = try? decoder.decode(File.self, from: fileData) else { throw ReadError.notABackup }
        self = file.data
    }

    // MARK: Import

    /// Adds what `stored` lacks. What the app already has stays as it is, so importing the same file again
    /// changes nothing. In a new app, the result is a copy of the one that wrote the file.
    public func importPlan(into stored: AppBackup, timeZone: TimeZone = .bogota) -> ImportPlan {
        var plan = ImportPlan(source: .appBackup)
        let mergedLists = Self.merge(lists, into: stored.lists, initial: [.personal], name: \.name, order: \.sortOrder)
        let mergedAccounts = Self.merge(accounts, into: stored.accounts, name: \.name, order: \.sortOrder)
        let mergedCategories = Self.merge(
            categories, into: stored.categories, initial: DefaultCategories.all, name: \.name, order: \.sortOrder
        )
        plan.lists = mergedLists.new
        plan.accounts = mergedAccounts.new
        plan.categories = mergedCategories.new

        // Anything in a list that does not exist would be invisible.
        func list(_ id: ListID) -> ListID { mergedLists.ids[id] ?? .personal }
        // Deleted accounts and categories have no other one to go to; the app knows what to show for them.
        func account(_ id: AccountID) -> AccountID { mergedAccounts.ids[id] ?? id }
        func category(_ id: CategoryID) -> CategoryID { mergedCategories.ids[id] ?? id }

        var transactionIDs = Set(stored.transactions.map(\.id))
        let externalIDs = Set(stored.transactions.compactMap(\.externalID))
        for var transaction in transactions {
            guard Self.isValid(transaction.amount) else {
                plan.skipped += 1
                continue
            }
            // The same movement has another ID when both apps got it from Money Manager.
            let isKnown = transaction.externalID.map(externalIDs.contains) ?? false
            guard transactionIDs.insert(transaction.id).inserted, !isKnown else {
                plan.alreadyImported += 1
                continue
            }
            transaction.listID = list(transaction.listID)
            transaction.accountID = transaction.accountID.map(account)
            transaction.categoryID = category(transaction.categoryID)
            plan.added.append(transaction)
        }

        var transferIDs = Set(stored.transfers.map(\.id))
        for var transfer in transfers {
            transfer.from = account(transfer.from)
            transfer.to = account(transfer.to)
            if !transfer.isValid {
                plan.skipped += 1
            } else if transferIDs.insert(transfer.id).inserted {
                plan.transfers.append(transfer)
            } else {
                plan.alreadyImported += 1
            }
        }

        for var budget in budgets where !budget.monthlyLimit.isNegative {
            budget.listID = list(budget.listID)
            budget.categoryID = category(budget.categoryID)
            // Only one limit per category and month.
            let isKnown = (stored.budgets + plan.budgets).contains {
                $0.id == budget.id
                    || ($0.listID == budget.listID && $0.categoryID == budget.categoryID && $0.startMonth == budget.startMonth)
            }
            if !isKnown { plan.budgets.append(budget) }
        }

        var ruleIDs = Set(stored.recurring.map(\.id))
        for var rule in recurring where Self.isValid(rule.amount) && ruleIDs.insert(rule.id).inserted {
            rule.listID = list(rule.listID)
            rule.accountID = rule.accountID.map(account)
            rule.categoryID = category(rule.categoryID)
            // The app may keep later movements of a rule deleted there; they must not be created again.
            if let day = Recurrence.lastDay(of: rule.id, in: externalIDs) {
                let end = day.adding(days: 1, timeZone: timeZone).start(in: timeZone).addingTimeInterval(-1)
                rule.lastCreated = max(rule.lastCreated, end)
            }
            plan.recurring.append(rule)
        }

        let involved = Set(mergedAccounts.ids.values)
        plan.balances = AccountLedger.balances(
            of: (stored.accounts + plan.accounts).filter { involved.contains($0.id) }.sorted { $0.sortOrder < $1.sortOrder },
            transactions: stored.transactions + plan.added,
            transfers: stored.transfers + plan.transfers,
            timeZone: timeZone
        )
        return plan
    }

    private static func isValid(_ amount: Money) -> Bool { amount.isPositive && amount <= ManualEntryDraft.maxAmount }

    /// What to store of `items`, and the ID each one has in the app. The ones the user created with the same
    /// name in both places are the same one. `initial` are the ones every new app has: while the user has not
    /// changed them here, the file's version replaces them.
    private static func merge<Item: Identifiable & Hashable>(
        _ items: [Item], into stored: [Item], initial: [Item] = [], name: KeyPath<Item, String>, order: WritableKeyPath<Item, Int>
    ) -> (new: [Item], ids: [Item.ID: Item.ID]) {
        let untouched = Dictionary(stored.filter(initial.contains).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let kept = stored.filter { untouched[$0.id] == nil }
        let keptIDs = Set(kept.map(\.id))
        let byName = Dictionary(kept.map { (key($0[keyPath: name]), $0.id) }, uniquingKeysWith: { first, _ in first })
        var orders = Set(kept.map { $0[keyPath: order] })
        var new: [Item] = []
        var ids: [Item.ID: Item.ID] = [:]

        for var item in items.sorted(by: { $0[keyPath: order] < $1[keyPath: order] }) where ids[item.id] == nil {
            ids[item.id] = item.id
            if keptIDs.contains(item.id) || untouched[item.id] == item { continue }
            if untouched[item.id] == nil {
                if let same = byName[key(item[keyPath: name])] {
                    ids[item.id] = same
                    continue
                }
                if orders.contains(item[keyPath: order]) { item[keyPath: order] = (orders.max() ?? -1) + 1 }
            }
            orders.insert(item[keyPath: order])
            new.append(item)
        }
        return (new, ids)
    }

    private static func key(_ name: String) -> String { Dedupe.normalizeMerchant(name) ?? name.lowercased() }
}
