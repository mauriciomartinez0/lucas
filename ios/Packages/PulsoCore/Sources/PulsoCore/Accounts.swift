import Foundation

/// Identifier of an account: a lowercase UUID string.
public struct AccountID: RawRepresentable, Sendable, Hashable, Codable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }

    public static func new() -> AccountID { AccountID(rawValue: UUID().uuidString.lowercased()) }

    public init(from decoder: any Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// A place where the user keeps money: a debit card, a savings account, cash. Common to all lists.
public struct Account: Sendable, Hashable, Codable, Identifiable {
    public static let maxNameLength = 24
    /// Emoji the editor suggests. The circles help to tell banks apart by color.
    public static let emoji = ["💳", "🏦", "🐷", "💵", "👛", "📱", "💰", "💼", "🏠", "✈️", "🟣", "🟡", "🔵", "🔴", "🟢", "⚫️"]

    public var id: AccountID
    public var name: String
    public var emoji: String
    /// What the user said the account held at `balanceDate`; the current balance is counted from it.
    public var knownBalance: Money
    public var balanceDate: Date
    public var sortOrder: Int

    public init(id: AccountID = .new(), name: String, emoji: String, knownBalance: Money, balanceDate: Date, sortOrder: Int = 0) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.knownBalance = knownBalance
        self.balanceDate = balanceDate
        self.sortOrder = sortOrder
    }

    /// The trimmed name, or `nil` if it is empty or too long.
    public static func validName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.count > maxNameLength ? nil : trimmed
    }
}

/// Money moved between two of the user's accounts. It is neither an expense nor income, so it is not a
/// `Transaction` and never reaches the totals, bars or budgets.
public struct AccountTransfer: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    /// Always positive.
    public var amount: Money
    public var from: AccountID
    public var to: AccountID
    public var date: Date
    /// What it was for, when an imported transfer says so.
    public var note: String?
    public var createdAt: Date

    public init(
        id: UUID = UUID(), amount: Money, from: AccountID, to: AccountID, date: Date, note: String? = nil, createdAt: Date? = nil
    ) {
        self.id = id
        self.amount = amount
        self.from = from
        self.to = to
        self.date = date
        self.note = note
        self.createdAt = createdAt ?? date
    }

    public var isValid: Bool { amount.isPositive && amount <= ManualEntryDraft.maxAmount && from != to }
}

public struct AccountBalance: Sendable, Hashable, Identifiable {
    public let account: Account
    public let balance: Money
    public var id: AccountID { account.id }
}

/// One line of an account's page.
public enum AccountEntry: Sendable, Hashable, Identifiable {
    case movement(Transaction)
    case transfer(AccountTransfer, isIncoming: Bool)

    public var id: UUID {
        switch self {
        case .movement(let transaction): transaction.id
        case .transfer(let transfer, _): transfer.id
        }
    }

    public var date: Date {
        switch self {
        case .movement(let transaction): transaction.date
        case .transfer(let transfer, _): transfer.date
        }
    }

    public var createdAt: Date {
        switch self {
        case .movement(let transaction): transaction.createdAt
        case .transfer(let transfer, _): transfer.createdAt
        }
    }

    public var amount: Money {
        switch self {
        case .movement(let transaction): transaction.amount
        case .transfer(let transfer, _): transfer.amount
        }
    }

    public var isIncoming: Bool {
        switch self {
        case .movement(let transaction): transaction.kind == .income
        case .transfer(_, let isIncoming): isIncoming
        }
    }
}

public struct AccountDay: Sendable, Hashable, Identifiable {
    public let day: CalendarDay
    /// Newest first.
    public let entries: [AccountEntry]
    public var id: CalendarDay { day }
}

/// What entered and left an account in a period.
public struct AccountFlow: Sendable, Hashable {
    public var incoming: Money
    public var outgoing: Money
}

public enum AccountLedger {
    /// The balance the user typed already includes what had happened by then, even if it is entered later:
    /// only later days count, and on the same day only what was entered after the balance.
    private struct Window {
        let balanceDate: Date
        let dayStart: Date
        let nextDay: Date

        init(_ account: Account, timeZone: TimeZone) {
            let day = CalendarDay(containing: account.balanceDate, timeZone: timeZone)
            balanceDate = account.balanceDate
            dayStart = day.start(in: timeZone)
            nextDay = day.adding(days: 1, timeZone: timeZone).start(in: timeZone)
        }

        func counts(date: Date, createdAt: Date) -> Bool {
            date >= nextDay || (date >= dayStart && createdAt > balanceDate)
        }
    }

    /// The current balance of each account, in the order of `accounts`.
    public static func balances(
        of accounts: [Account],
        transactions: some Sequence<Transaction>,
        transfers: some Sequence<AccountTransfer>,
        timeZone: TimeZone = .bogota
    ) -> [AccountBalance] {
        guard !accounts.isEmpty else { return [] }
        var windows: [AccountID: Window] = [:]
        var balances: [AccountID: Money] = [:]
        for account in accounts {
            windows[account.id] = Window(account, timeZone: timeZone)
            balances[account.id] = account.knownBalance
        }
        func add(_ amount: Money, isIncoming: Bool, to id: AccountID, date: Date, createdAt: Date) {
            guard let window = windows[id], let balance = balances[id], balance.currency == amount.currency,
                  window.counts(date: date, createdAt: createdAt) else { return }
            balances[id] = isIncoming ? balance.saturatingAdding(amount) : balance.saturatingSubtracting(amount)
        }
        for t in transactions {
            guard let id = t.accountID else { continue }
            add(t.amount, isIncoming: t.kind == .income, to: id, date: t.date, createdAt: t.createdAt)
        }
        for t in transfers {
            add(t.amount, isIncoming: false, to: t.from, date: t.date, createdAt: t.createdAt)
            add(t.amount, isIncoming: true, to: t.to, date: t.date, createdAt: t.createdAt)
        }
        return accounts.map { AccountBalance(account: $0, balance: balances[$0.id] ?? $0.knownBalance) }
    }

    public static func total(_ balances: some Sequence<AccountBalance>, currency: Currency = .cop) -> Money {
        balances.reduce(.zero(currency)) { $1.balance.currency == currency ? $0.saturatingAdding($1.balance) : $0 }
    }

    /// Everything that touched one account, grouped by day, newest first.
    public static func days(
        of id: AccountID,
        transactions: some Sequence<Transaction>,
        transfers: some Sequence<AccountTransfer>,
        timeZone: TimeZone = .bogota
    ) -> [AccountDay] {
        var entries = transactions.filter { $0.accountID == id }.map(AccountEntry.movement)
        for transfer in transfers where transfer.from == id || transfer.to == id {
            entries.append(.transfer(transfer, isIncoming: transfer.to == id))
        }
        let grouped = Dictionary(grouping: entries) { CalendarDay(containing: $0.date, timeZone: timeZone) }
        return grouped.keys.sorted(by: >).map { day in
            AccountDay(day: day, entries: grouped[day]!.sorted { a, b in
                if a.date != b.date { return a.date > b.date }
                if a.createdAt != b.createdAt { return a.createdAt > b.createdAt }
                return a.id.uuidString < b.id.uuidString
            })
        }
    }

    public static func flow(_ days: [AccountDay], in month: Month, currency: Currency = .cop) -> AccountFlow {
        var flow = AccountFlow(incoming: .zero(currency), outgoing: .zero(currency))
        for day in days where day.day.year == month.year && day.day.month == month.month {
            for entry in day.entries where entry.amount.currency == currency {
                if entry.isIncoming {
                    flow.incoming = flow.incoming.saturatingAdding(entry.amount)
                } else {
                    flow.outgoing = flow.outgoing.saturatingAdding(entry.amount)
                }
            }
        }
        return flow
    }

    /// The account a new movement starts with: the one its title used last, the last one used in its list,
    /// the last one used at all, or the first one. `nil` only without accounts.
    public static func suggestedAccount(
        for title: String,
        kind: TransactionKind,
        listID: ListID,
        history: some Sequence<Transaction>,
        accounts: [Account]
    ) -> AccountID? {
        guard let first = accounts.first else { return nil }
        guard accounts.count > 1 else { return first.id }
        let known = Set(accounts.map(\.id))
        let title = Dedupe.normalizeMerchant(title)
        var sameTitle: Transaction?
        var sameList: Transaction?
        var latest: Transaction?
        for t in history {
            guard let id = t.accountID, known.contains(id) else { continue }
            if let title, t.kind == kind, sameTitle.map({ t.createdAt > $0.createdAt }) ?? true,
               t.merchant.flatMap(Dedupe.normalizeMerchant) == title { sameTitle = t }
            // Rules keep using their own account; that says nothing about the next purchase.
            guard t.source != .recurring else { continue }
            if latest.map({ t.createdAt > $0.createdAt }) ?? true { latest = t }
            if t.listID == listID, sameList.map({ t.createdAt > $0.createdAt }) ?? true { sameList = t }
        }
        return (sameTitle ?? sameList ?? latest)?.accountID ?? first.id
    }
}
