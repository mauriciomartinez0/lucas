import Foundation
import PulsoCore
import SwiftData

/// PulsoCore's transaction. SwiftUI also has a `Transaction` type, so app code uses this alias.
typealias CoreTransaction = PulsoCore.Transaction

// SwiftData mirrors of PulsoCore's value types. Enums and money are stored as plain raw values
// (Int64 minor units + ISO code) so the schema never depends on Swift enum encoding.
// Records are mapped to PulsoCore values with `value`, and all logic runs on those values.

@Model
final class TransactionRecord {
    @Attribute(.unique) var id: UUID
    var amountMinor: Int64
    var currencyCode: String
    var kindRaw: String
    /// When the purchase/income happened.
    var date: Date
    var merchant: String?
    var note: String?
    var categoryID: String
    var sourceRaw: String
    var statusRaw: String
    var cardLast4: String?
    var rawTextEncrypted: Data?
    /// See `CoreTransaction.externalID`.
    var externalID: String?
    var createdAt: Date
    var updatedAt: Date
    /// Soft delete (undo toast, future sync tombstones). Deleted records are hidden from every query.
    var deletedAt: Date?
    /// Normalized tags separated by spaces. Optional columns below were added after the first
    /// version: `nil` means "none" or "Personal", so older stores open without a custom migration.
    var tagsText: String?
    var listID: String?
    var accountID: String?

    init(_ t: CoreTransaction) {
        id = t.id
        amountMinor = t.amount.minorUnits
        currencyCode = t.amount.currency.rawValue
        kindRaw = t.kind.rawValue
        date = t.date
        merchant = t.merchant
        note = t.note
        categoryID = t.categoryID.rawValue
        sourceRaw = t.source.rawValue
        statusRaw = t.status.rawValue
        cardLast4 = t.cardLast4
        rawTextEncrypted = t.rawTextEncrypted
        externalID = t.externalID
        createdAt = t.createdAt
        updatedAt = t.updatedAt
        deletedAt = nil
        tagsText = StoredTags.text(t.tags)
        listID = t.listID.rawValue
        accountID = t.accountID?.rawValue
    }

    var value: CoreTransaction {
        CoreTransaction(
            id: id,
            amount: Money(minorUnits: amountMinor, currency: Currency(rawValue: currencyCode) ?? .cop),
            kind: TransactionKind(rawValue: kindRaw) ?? .expense,
            date: date,
            merchant: merchant,
            note: note,
            categoryID: CategoryID(rawValue: categoryID),
            source: TransactionSource(rawValue: sourceRaw) ?? .manual,
            status: TransactionStatus(rawValue: statusRaw) ?? .confirmed,
            cardLast4: cardLast4,
            rawTextEncrypted: rawTextEncrypted,
            externalID: externalID,
            tags: StoredTags.tags(tagsText),
            listID: StoredList.id(listID),
            accountID: accountID.map(AccountID.init(rawValue:)),
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    /// Copies the editable fields of `t` (not `id`, `createdAt` or `deletedAt`).
    func apply(_ t: CoreTransaction, now: Date) {
        amountMinor = t.amount.minorUnits
        currencyCode = t.amount.currency.rawValue
        kindRaw = t.kind.rawValue
        date = t.date
        merchant = t.merchant
        note = t.note
        categoryID = t.categoryID.rawValue
        sourceRaw = t.source.rawValue
        statusRaw = t.status.rawValue
        cardLast4 = t.cardLast4
        tagsText = StoredTags.text(t.tags)
        listID = t.listID.rawValue
        accountID = t.accountID?.rawValue
        updatedAt = now
    }
}

@Model
final class CategoryRecord {
    /// `default.*` for seeded categories, a lowercase UUID for custom ones.
    @Attribute(.unique) var id: String
    var name: String
    /// SF Symbol used before the emoji redesign. Kept so the store needs no custom migration.
    var symbolName: String
    var colorHex: String
    var isDefault: Bool
    var isHidden: Bool
    var sortOrder: Int
    var updatedAt: Date
    /// `nil` only in records from before the emoji redesign, until `StoreSeeder` restyles them.
    var emoji: String?

    init(_ c: SpendingCategory, now: Date = .now) {
        id = c.id.rawValue
        name = c.name
        symbolName = ""
        emoji = c.emoji
        colorHex = c.colorHex
        isDefault = c.isDefault
        isHidden = c.isHidden
        sortOrder = c.sortOrder
        updatedAt = now
    }

    var value: SpendingCategory {
        SpendingCategory(
            id: CategoryID(rawValue: id),
            name: name,
            emoji: emoji ?? LegacyCategoryStyle.emoji(categoryID: CategoryID(rawValue: id), symbolName: symbolName),
            colorHex: colorHex,
            isDefault: isDefault,
            isHidden: isHidden,
            sortOrder: sortOrder
        )
    }
}

@Model
final class BudgetRecord {
    @Attribute(.unique) var id: UUID
    var categoryID: String
    var limitMinor: Int64
    var currencyCode: String
    var startYear: Int
    var startMonth: Int
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var listID: String?

    init(_ b: Budget, now: Date = .now) {
        id = b.id
        categoryID = b.categoryID.rawValue
        limitMinor = b.monthlyLimit.minorUnits
        currencyCode = b.monthlyLimit.currency.rawValue
        startYear = b.startMonth.year
        startMonth = b.startMonth.month
        createdAt = now
        updatedAt = now
        deletedAt = nil
        listID = b.listID.rawValue
    }

    /// `nil` only if the stored month is corrupt.
    var value: Budget? {
        guard let month = Month(year: startYear, month: startMonth) else { return nil }
        return Budget(
            id: id,
            categoryID: CategoryID(rawValue: categoryID),
            monthlyLimit: Money(minorUnits: limitMinor, currency: Currency(rawValue: currencyCode) ?? .cop),
            startMonth: month,
            listID: StoredList.id(listID)
        )
    }
}

@Model
final class ListRecord {
    @Attribute(.unique) var id: String
    var name: String
    var emoji: String
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date

    init(_ list: SpendingList, now: Date = .now) {
        id = list.id.rawValue
        name = list.name
        emoji = list.emoji
        sortOrder = list.sortOrder
        createdAt = now
        updatedAt = now
    }

    var value: SpendingList {
        SpendingList(id: ListID(rawValue: id), name: name, emoji: emoji, sortOrder: sortOrder)
    }
}

@Model
final class RecurringRecord {
    @Attribute(.unique) var id: UUID
    var amountMinor: Int64
    var currencyCode: String
    var kindRaw: String
    var merchant: String?
    var categoryID: String
    var tagsText: String?
    var listID: String
    var frequencyRaw: String
    var start: Date
    var lastCreated: Date
    var createdAt: Date
    var updatedAt: Date
    var accountID: String?

    init(_ r: RecurringRule, now: Date = .now) {
        id = r.id
        amountMinor = r.amount.minorUnits
        currencyCode = r.amount.currency.rawValue
        kindRaw = r.kind.rawValue
        merchant = r.merchant
        categoryID = r.categoryID.rawValue
        tagsText = StoredTags.text(r.tags)
        listID = r.listID.rawValue
        frequencyRaw = r.frequency.rawValue
        start = r.start
        lastCreated = r.lastCreated
        accountID = r.accountID?.rawValue
        createdAt = now
        updatedAt = now
    }

    var value: RecurringRule {
        RecurringRule(
            id: id,
            amount: Money(minorUnits: amountMinor, currency: Currency(rawValue: currencyCode) ?? .cop),
            kind: TransactionKind(rawValue: kindRaw) ?? .expense,
            merchant: merchant,
            categoryID: CategoryID(rawValue: categoryID),
            tags: StoredTags.tags(tagsText),
            listID: ListID(rawValue: listID),
            accountID: accountID.map(AccountID.init(rawValue:)),
            frequency: RecurrenceFrequency(rawValue: frequencyRaw) ?? .monthly,
            start: start,
            lastCreated: lastCreated
        )
    }
}

@Model
final class AccountRecord {
    @Attribute(.unique) var id: String
    var name: String
    var emoji: String
    /// See `Account.knownBalance`.
    var balanceMinor: Int64
    var currencyCode: String
    var balanceDate: Date
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date

    init(_ account: Account, now: Date = .now) {
        id = account.id.rawValue
        name = account.name
        emoji = account.emoji
        balanceMinor = account.knownBalance.minorUnits
        currencyCode = account.knownBalance.currency.rawValue
        balanceDate = account.balanceDate
        sortOrder = account.sortOrder
        createdAt = now
        updatedAt = now
    }

    var value: Account {
        Account(
            id: AccountID(rawValue: id),
            name: name,
            emoji: emoji,
            knownBalance: Money(minorUnits: balanceMinor, currency: Currency(rawValue: currencyCode) ?? .cop),
            balanceDate: balanceDate,
            sortOrder: sortOrder
        )
    }
}

@Model
final class TransferRecord {
    @Attribute(.unique) var id: UUID
    var amountMinor: Int64
    var currencyCode: String
    /// Either account may have been deleted since.
    var fromID: String
    var toID: String
    var date: Date
    var createdAt: Date
    var updatedAt: Date
    var note: String?

    init(_ t: AccountTransfer, now: Date = .now) {
        id = t.id
        amountMinor = t.amount.minorUnits
        currencyCode = t.amount.currency.rawValue
        fromID = t.from.rawValue
        toID = t.to.rawValue
        date = t.date
        note = t.note
        createdAt = t.createdAt
        updatedAt = now
    }

    var value: AccountTransfer {
        AccountTransfer(
            id: id,
            amount: Money(minorUnits: amountMinor, currency: Currency(rawValue: currencyCode) ?? .cop),
            from: AccountID(rawValue: fromID),
            to: AccountID(rawValue: toID),
            date: date,
            note: note,
            createdAt: createdAt
        )
    }
}

// MARK: - Connection with Bitácora

// BitacoraLink works on `Link` and `LinkState`; only the app, not the widget, reads these two.

/// What is known about one record of the server. It lives in the same store as the movements, so both are always
/// saved, restored and erased together.
@Model
final class LinkRecord {
    /// "expenses|<remote ID>"
    @Attribute(.unique) var key: String
    var tableRaw: String
    var remoteID: String
    var localID: String?
    var hlc: String
    /// Deleted on the server. SwiftData has its own `isDeleted`.
    var isGone: Bool
    /// JSON.
    var content: Data
    var base: Data?

    init(key: String, tableRaw: String, remoteID: String, localID: String?, hlc: String, isGone: Bool, content: Data, base: Data?) {
        self.key = key
        self.tableRaw = tableRaw
        self.remoteID = remoteID
        self.localID = localID
        self.hlc = hlc
        self.isGone = isGone
        self.content = content
        self.base = base
    }
}

/// The account this app is connected to. At most one.
@Model
final class LinkStateRecord {
    @Attribute(.unique) var userID: String
    var device: String
    var cursor: String?
    var lastSyncAt: Date?

    init(userID: String, device: String) {
        self.userID = userID
        self.device = device
    }
}

// MARK: - Column formats

enum StoredTags {
    static func text(_ tags: [String]) -> String? { tags.isEmpty ? nil : tags.joined(separator: " ") }
    static func tags(_ text: String?) -> [String] { text?.split(separator: " ").map(String.init) ?? [] }
}

enum StoredList {
    static func id(_ raw: String?) -> ListID { raw.map(ListID.init(rawValue:)) ?? .personal }
}

// MARK: - Tables of the paused bank automation

// The app no longer writes them. They stay in the schema so existing stores open without a custom
// migration; `StoreSeeder.removeAutomationData` empties them.

@Model
final class PendingMessage {
    @Attribute(.unique) var id: UUID
    var receivedAt: Date
    var sender: String?

    init(id: UUID, receivedAt: Date) {
        self.id = id
        self.receivedAt = receivedAt
    }
}

@Model
final class SyncStateRecord {
    @Attribute(.unique) var id: String
    var account: String?
    var parserVersion: Int?
    var cursor: Date?
    var resumePoint: Date?
    var lastSyncAt: Date?
    private var issuesData: Data?

    init(id: String) {
        self.id = id
    }
}

// MARK: - Fetch helpers

enum RecordQueries {
    static var activeTransactions: Predicate<TransactionRecord> {
        #Predicate<TransactionRecord> { $0.deletedAt == nil }
    }

    static var activeBudgets: Predicate<BudgetRecord> {
        #Predicate<BudgetRecord> { $0.deletedAt == nil }
    }
}

/// Resolves category IDs to categories, falling back to the default (or "Otros") for unknown IDs.
struct CategoryLookup {
    let byID: [CategoryID: SpendingCategory]

    init(_ categories: some Sequence<SpendingCategory>) {
        var map: [CategoryID: SpendingCategory] = [:]
        for category in categories { map[category.id] = category }
        byID = map
    }

    subscript(id: CategoryID) -> SpendingCategory {
        byID[id]
            ?? DefaultCategories.category(for: id)
            ?? byID[DefaultCategories.otherID]
            ?? DefaultCategories.category(for: DefaultCategories.otherID)!
    }
}
