import Foundation

public enum RecurrenceFrequency: String, Sendable, Hashable, Codable, CaseIterable {
    case weekly
    case biweekly
    case monthly
    case yearly

    /// "Cada semana"… The entry screen shows "Una vez" when there is no frequency.
    public var displayName: String {
        switch self {
        case .weekly: "Cada semana"
        case .biweekly: "Cada 2 semanas"
        case .monthly: "Cada mes"
        case .yearly: "Cada año"
        }
    }
}

/// A movement that repeats. The first one is the movement the user entered on `start`.
public struct RecurringRule: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var amount: Money
    public var kind: TransactionKind
    public var merchant: String?
    public var categoryID: CategoryID
    public var tags: [String]
    public var listID: ListID
    public var accountID: AccountID?
    public var frequency: RecurrenceFrequency
    /// Date of the first movement; later ones keep its day (clamped to short months) and time.
    public var start: Date
    /// Date of the latest movement already created. Nothing is created for earlier dates.
    public var lastCreated: Date

    public init(
        id: UUID = UUID(),
        amount: Money,
        kind: TransactionKind,
        merchant: String?,
        categoryID: CategoryID,
        tags: [String] = [],
        listID: ListID = .personal,
        accountID: AccountID? = nil,
        frequency: RecurrenceFrequency,
        start: Date,
        lastCreated: Date? = nil
    ) {
        self.id = id
        self.amount = amount
        self.kind = kind
        self.merchant = merchant
        self.categoryID = categoryID
        self.tags = tags
        self.listID = listID
        self.accountID = accountID
        self.frequency = frequency
        self.start = start
        self.lastCreated = lastCreated ?? start
    }
}

public enum Recurrence {
    /// Most movements one rule creates at once, for an app that was not opened in a long time.
    public static let maxBatch = 120

    /// The `index`-th date of the rule (0 = `start`). Computed from `start`, so a rule that starts on
    /// the 31st returns to the 31st after a short month.
    public static func date(of rule: RecurringRule, index: Int, timeZone: TimeZone = .bogota) -> Date {
        let calendar = Calendar.gregorian(timeZone)
        let (component, step): (Calendar.Component, Int) = switch rule.frequency {
        case .weekly: (.day, 7)
        case .biweekly: (.day, 14)
        case .monthly: (.month, 1)
        case .yearly: (.year, 1)
        }
        return calendar.date(byAdding: component, value: step * index, to: rule.start) ?? .distantFuture
    }

    /// First date after `lastCreated`.
    public static func nextDate(of rule: RecurringRule, timeZone: TimeZone = .bogota) -> Date {
        date(of: rule, index: nextIndex(of: rule, timeZone: timeZone), timeZone: timeZone)
    }

    /// Days of the next movements the app will create, in order: at least one, and then those up to `end`.
    public static func upcomingDays(of rule: RecurringRule, through end: Date, timeZone: TimeZone = .bogota) -> [CalendarDay] {
        let first = nextIndex(of: rule, timeZone: timeZone)
        var days = [CalendarDay(containing: date(of: rule, index: first, timeZone: timeZone), timeZone: timeZone)]
        for index in (first + 1)..<(first + maxBatch) {
            let date = date(of: rule, index: index, timeZone: timeZone)
            guard date <= end else { break }
            days.append(CalendarDay(containing: date, timeZone: timeZone))
        }
        return days
    }

    private static func nextIndex(of rule: RecurringRule, timeZone: TimeZone) -> Int {
        let longestPeriod: Double = switch rule.frequency {
        case .weekly: 7
        case .biweekly: 14
        case .monthly: 31
        case .yearly: 366
        }
        // Start close to the answer, never past it, so old rules don't walk through all their dates.
        let elapsedDays = rule.lastCreated.timeIntervalSince(rule.start) / 86_400
        var index = max(1, Int(min(elapsedDays / longestPeriod, 100_000)) - 1)
        while date(of: rule, index: index, timeZone: timeZone) <= rule.lastCreated { index += 1 }
        return index
    }

    /// Movements that are due on the day of `now`, even if their hour is later, and were not created yet, oldest first. After storing them, set
    /// the rule's `lastCreated` to the date of the last one.
    public static func dueTransactions(of rule: RecurringRule, now: Date, timeZone: TimeZone = .bogota) -> [Transaction] {
        let first = nextIndex(of: rule, timeZone: timeZone)
        let today = CalendarDay(containing: now, timeZone: timeZone)
        var result: [Transaction] = []
        for index in first..<(first + maxBatch) {
            let date = date(of: rule, index: index, timeZone: timeZone)
            guard CalendarDay(containing: date, timeZone: timeZone) <= today else { break }
            result.append(Transaction(
                amount: rule.amount,
                kind: rule.kind,
                date: date,
                merchant: rule.merchant,
                categoryID: rule.categoryID,
                source: .recurring,
                externalID: externalID(ruleID: rule.id, day: CalendarDay(containing: date, timeZone: timeZone)),
                tags: rule.tags,
                listID: rule.listID,
                accountID: rule.accountID,
                createdAt: now,
                updatedAt: now
            ))
        }
        return result
    }

    /// "recurring:<rule>:2026-07-05"
    public static func externalID(ruleID: UUID, day: CalendarDay) -> String {
        func twoDigits(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        return prefix(ruleID: ruleID) + "\(day.year)-" + twoDigits(day.month) + "-" + twoDigits(day.day)
    }

    /// Start of the external ID of every movement a rule created.
    public static func prefix(ruleID: UUID) -> String { anyPrefix + "\(ruleID.uuidString.lowercased()):" }

    fileprivate static let anyPrefix = "recurring:"

    /// Day of the latest movement of a rule, from the external IDs of all movements.
    static func lastDay(of ruleID: UUID, in externalIDs: some Sequence<String>) -> CalendarDay? {
        let prefix = prefix(ruleID: ruleID)
        return externalIDs.compactMap { id -> CalendarDay? in
            guard id.hasPrefix(prefix) else { return nil }
            let parts = id.dropFirst(prefix.count).split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3, Month(year: parts[0], month: parts[1]) != nil, (1...31).contains(parts[2]) else { return nil }
            return CalendarDay(year: parts[0], month: parts[1], day: parts[2])
        }.max()
    }

    /// The rule with another frequency, counted from its latest scheduled date. Dates of the new
    /// frequency that already passed are skipped, so changing it never adds movements to the past.
    public static func changing(
        _ rule: RecurringRule,
        to frequency: RecurrenceFrequency,
        now: Date,
        timeZone: TimeZone = .bogota
    ) -> RecurringRule {
        guard frequency != rule.frequency else { return rule }
        var changed = rule
        changed.frequency = frequency
        // Not `lastCreated`: after an earlier change it can be the moment of that change.
        changed.start = date(of: rule, index: nextIndex(of: rule, timeZone: timeZone) - 1, timeZone: timeZone)
        changed.lastCreated = max(rule.lastCreated, now)
        return changed
    }
}

extension Transaction {
    /// Created by a recurring rule, or the movement that started one.
    public var isRecurring: Bool { externalID?.hasPrefix(Recurrence.anyPrefix) ?? false }
}
