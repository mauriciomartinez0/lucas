import Foundation

/// What the user said or typed in one sentence, split into fields.
public struct ParsedEntry: Sendable, Hashable {
    /// First letter uppercase, without the amount, date, tags or frequency. Empty if nothing is left.
    public var title: String
    /// `nil` when no amount was found.
    public var amount: Money?
    /// `false` when the amount is only a loose number that may mean something else ("Regalo Navidad 2026").
    public var isAmountCertain: Bool
    public var kind: TransactionKind
    public var date: Date
    /// `nil` when neither the user's history nor the keywords point to a category.
    public var categoryID: CategoryID?
    public var tags: [String]
    public var frequency: RecurrenceFrequency?
    /// One of the user's accounts, when the sentence names it ("con Nequi").
    public var accountID: AccountID?

    public init(
        title: String,
        amount: Money? = nil,
        isAmountCertain: Bool = true,
        kind: TransactionKind = .expense,
        date: Date,
        categoryID: CategoryID? = nil,
        tags: [String] = [],
        frequency: RecurrenceFrequency? = nil,
        accountID: AccountID? = nil
    ) {
        self.title = title
        self.amount = amount
        self.isAmountCertain = isAmountCertain
        self.kind = kind
        self.date = date
        self.categoryID = categoryID
        self.tags = tags
        self.frequency = frequency
        self.accountID = accountID
    }
}

/// Splits one Spanish sentence into the fields of a movement: "Almuerzo 15 mil ayer #trabajo".
///
/// Works on whole words and never guesses silently: whatever it does not understand stays in the title.
/// Steps, each one consuming the words it understood: tags, frequency, date, amount, direction, account, title.
public enum EntryParser {
    /// `history` (non-deleted movements) teaches categories: a title used before keeps its category.
    ///
    /// - Dates are never in the future. A weekday means its latest occurrence before today ("el lunes",
    ///   said on a Monday, is a week ago), except "este lunes" and "cada lunes", which include today.
    ///   Other days keep the time of `now`.
    /// - A number is an amount only with "$", "pesos", a unit ("mil", "k", "lucas", "millones", "palos"…),
    ///   or from 50 up; "2 cafés" stays in the title.
    /// - Amounts over `ManualEntryDraft.maxAmount` are dropped (`amount` is `nil`).
    public static func parse(
        _ text: String,
        history: some Sequence<Transaction>,
        accounts: [Account] = [],
        now: Date,
        timeZone: TimeZone = .bogota
    ) -> ParsedEntry {
        var sentence = EntrySentence(text)
        let tags = sentence.takeTags()
        let frequency = sentence.takeFrequency()
        let date = sentence.takeDate(now: now, timeZone: timeZone) ?? now
        let amount = sentence.takeAmount()
        let kind = sentence.takeKind()
        let account = sentence.takeAccount(accounts, kind: kind)
        let title = sentence.title(maxLength: ManualEntryDraft.maxMerchantLength)

        let history = Array(history)
        let category = suggestCategory(for: title, kind: kind, history: history)
            ?? suggestCategory(for: tags.joined(separator: " "), kind: kind, history: history)
            ?? (sentence.isTransfer ? DefaultCategories.transfersID : nil)
        return ParsedEntry(
            title: title,
            amount: amount,
            isAmountCertain: sentence.isAmountCertain,
            kind: kind,
            date: date,
            categoryID: category,
            tags: tags,
            frequency: frequency,
            accountID: account
        )
    }

    /// Category for a title: the user's latest movement of the same kind with the same title, then
    /// keywords. Income only matches transfer keywords, because the other ones describe purchases.
    public static func suggestCategory(
        for title: String,
        kind: TransactionKind = .expense,
        history: some Sequence<Transaction>
    ) -> CategoryID? {
        guard let key = Dedupe.normalizeMerchant(title) else { return nil }
        var latest: Transaction?
        for t in history where t.kind == kind {
            if let latest, (t.date, t.createdAt) <= (latest.date, latest.createdAt) { continue }
            if t.merchant.flatMap(Dedupe.normalizeMerchant) == key { latest = t }
        }
        if let latest { return latest.categoryID }
        let match = CategoryKeywords.category(forNormalized: key)
        return kind == .income && match != DefaultCategories.transfersID ? nil : match
    }
}
