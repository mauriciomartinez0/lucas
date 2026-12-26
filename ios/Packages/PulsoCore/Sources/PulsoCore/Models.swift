import Foundation

/// Identifier of a category. Default categories use stable strings ("default.mercado");
/// user-created categories use a lowercase UUID string. Stable IDs keep seeding and sync deterministic.
public struct CategoryID: RawRepresentable, Sendable, Hashable, Codable, Comparable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }

    /// A fresh ID for a user-created category.
    public static func newCustom() -> CategoryID {
        CategoryID(rawValue: UUID().uuidString.lowercased())
    }

    public static func < (lhs: CategoryID, rhs: CategoryID) -> Bool { lhs.rawValue < rhs.rawValue }

    public init(from decoder: any Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum TransactionKind: String, Sendable, Hashable, Codable, CaseIterable {
    case expense
    case income
}

public enum TransactionSource: String, Sendable, Hashable, Codable, CaseIterable {
    case manual
    case message
    case wallet
    case share
    case email
    case statement
    /// Dictated in the voice screen.
    case voice
    /// Created from a recurring rule.
    case recurring
}

public enum TransactionStatus: String, Sendable, Hashable, Codable, CaseIterable {
    case confirmed
    case needsReview
}

/// Canonical transaction shape; the SwiftData model in PulsoStore mirrors it.
///
/// `amount` is always a positive magnitude; `kind` carries the direction.
public struct Transaction: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var amount: Money
    public var kind: TransactionKind
    /// The instant the purchase/income happened (not when it was recorded).
    public var date: Date
    public var merchant: String?
    public var note: String?
    public var categoryID: CategoryID
    public var source: TransactionSource
    public var status: TransactionStatus
    /// Last four digits of the card/account when known (from a bank message). Used by dedupe.
    public var cardLast4: String?
    /// Placeholder for the opt-in encrypted raw message (ADR assumptions #11). Encryption lives in the app.
    public var rawTextEncrypted: Data?
    /// Stable ID in the source system, so nothing is stored twice. Recurring movements use
    /// `Recurrence.externalID(ruleID:day:)`.
    public var externalID: String?
    /// Normalized with `Tags.normalize` ("cine", without "#"), in the order the user typed them.
    public var tags: [String]
    public var listID: ListID
    /// Where the money came from or went to; `nil` when the user doesn't say.
    public var accountID: AccountID?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        amount: Money,
        kind: TransactionKind = .expense,
        date: Date,
        merchant: String? = nil,
        note: String? = nil,
        categoryID: CategoryID = DefaultCategories.otherID,
        source: TransactionSource = .manual,
        status: TransactionStatus = .confirmed,
        cardLast4: String? = nil,
        rawTextEncrypted: Data? = nil,
        externalID: String? = nil,
        tags: [String] = [],
        listID: ListID = .personal,
        accountID: AccountID? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.amount = amount
        self.kind = kind
        self.date = date
        self.merchant = merchant
        self.note = note
        self.categoryID = categoryID
        self.source = source
        self.status = status
        self.cardLast4 = cardLast4
        self.rawTextEncrypted = rawTextEncrypted
        self.externalID = externalID
        self.tags = tags
        self.listID = listID
        self.accountID = accountID
        self.createdAt = createdAt ?? date
        self.updatedAt = updatedAt ?? createdAt ?? date
    }
}

public struct SpendingCategory: Sendable, Hashable, Codable, Identifiable {
    public var id: CategoryID
    public var name: String
    /// A single emoji.
    public var emoji: String
    /// Pastel tint, "#RRGGBB". Dark ink text is always readable on it.
    public var colorHex: String
    public var isDefault: Bool
    public var isHidden: Bool
    public var sortOrder: Int

    public init(
        id: CategoryID,
        name: String,
        emoji: String,
        colorHex: String,
        isDefault: Bool = false,
        isHidden: Bool = false,
        sortOrder: Int
    ) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.colorHex = colorHex
        self.isDefault = isDefault
        self.isHidden = isHidden
        self.sortOrder = sortOrder
    }
}

/// A monthly spending limit for a category, effective from `startMonth` until a budget
/// for the same category with a later `startMonth` replaces it.
public struct Budget: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var categoryID: CategoryID
    public var monthlyLimit: Money
    public var startMonth: Month
    /// Each list has its own budgets. `Analytics` does not look at lists: pass one list's budgets.
    public var listID: ListID

    public init(
        id: UUID = UUID(),
        categoryID: CategoryID,
        monthlyLimit: Money,
        startMonth: Month,
        listID: ListID = .personal
    ) {
        self.id = id
        self.categoryID = categoryID
        self.monthlyLimit = monthlyLimit
        self.startMonth = startMonth
        self.listID = listID
    }
}
