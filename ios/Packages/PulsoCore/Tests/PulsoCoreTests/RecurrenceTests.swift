import Foundation
import Testing
@testable import PulsoCore

@Suite("Recurrence")
struct RecurrenceTests {
    func rule(_ frequency: RecurrenceFrequency, _ start: Date, lastCreated: Date? = nil) -> RecurringRule {
        RecurringRule(
            amount: cop(38_900), kind: .expense, merchant: "Netflix", categoryID: DefaultCategories.entertainmentID,
            tags: ["casa"], listID: .personal, frequency: frequency, start: start, lastCreated: lastCreated
        )
    }

    func due(_ rule: RecurringRule, _ now: Date) -> [Date] {
        Recurrence.dueTransactions(of: rule, now: now).map(\.date)
    }

    @Test func monthlyOnThe31stReturnsToThe31st() {
        let r = rule(.monthly, bogota(2026, 1, 31, 9))
        #expect(due(r, bogota(2026, 5, 31, 9)) == [
            bogota(2026, 2, 28, 9), bogota(2026, 3, 31, 9), bogota(2026, 4, 30, 9), bogota(2026, 5, 31, 9),
        ])
    }

    @Test func leapDay() {
        let r = rule(.yearly, bogota(2024, 2, 29))
        #expect(due(r, bogota(2028, 3, 1)) == [
            bogota(2025, 2, 28), bogota(2026, 2, 28), bogota(2027, 2, 28), bogota(2028, 2, 29),
        ])
    }

    @Test func weeklyAndBiweekly() {
        #expect(due(rule(.weekly, bogota(2026, 12, 4)), bogota(2026, 12, 20)) == [bogota(2026, 12, 11), bogota(2026, 12, 18)])
        #expect(due(rule(.biweekly, bogota(2026, 12, 4)), bogota(2027, 1, 1)) == [bogota(2026, 12, 18), bogota(2027, 1, 1)])
    }

    @Test func dueFromTheStartOfTheDay() {
        var r = rule(.monthly, bogota(2026, 11, 10, 15, 30))
        #expect(due(r, bogota(2026, 12, 9, 23, 59)).isEmpty)
        #expect(due(r, bogota(2026, 12, 10, 0, 1)) == [bogota(2026, 12, 10, 15, 30)])
        // Not again later that day.
        r.lastCreated = bogota(2026, 12, 10, 15, 30)
        #expect(due(r, bogota(2026, 12, 10, 18)).isEmpty)
        r.lastCreated = r.start
        #expect(due(r, bogota(2026, 11, 10, 9)).isEmpty)
        // Clock moved back.
        #expect(due(r, bogota(2020, 1, 1)).isEmpty)
    }

    @Test func resumesAfterLastCreated() {
        let r = rule(.monthly, bogota(2026, 1, 31), lastCreated: bogota(2026, 4, 30))
        #expect(Recurrence.nextDate(of: r) == bogota(2026, 5, 31))
        #expect(due(r, bogota(2026, 6, 1)) == [bogota(2026, 5, 31)])
    }

    @Test(arguments: RecurrenceFrequency.allCases)
    func nextDateMatchesAWalkFromTheStart(frequency: RecurrenceFrequency) {
        let start = bogota(2020, 1, 31, 7)
        for days in stride(from: 0, through: 2_600, by: 13) {
            let last = start.addingTimeInterval(Double(days) * 86_400)
            let r = rule(frequency, start, lastCreated: last)
            let expected = (1...).lazy.map { Recurrence.date(of: r, index: $0) }.first { $0 > last }
            #expect(Recurrence.nextDate(of: r) == expected)
        }
    }

    @Test func backlogIsCreatedInBatches() throws {
        var r = rule(.weekly, bogota(2020, 1, 1))
        let now = bogota(2026, 12, 25)
        var dates: [Date] = []
        while case let batch = Recurrence.dueTransactions(of: r, now: now), let last = batch.last {
            #expect(batch.count <= Recurrence.maxBatch)
            dates += batch.map(\.date)
            r.lastCreated = last.date
        }
        #expect(dates.count == 364)
        #expect(dates == dates.sorted() && Set(dates).count == dates.count)
        #expect(try #require(dates.last) <= now)
        #expect(Recurrence.nextDate(of: r) > now)
    }

    @Test func movementCopiesTheRule() throws {
        let r = rule(.monthly, bogota(2026, 6, 5))
        let now = bogota(2026, 7, 8)
        let t = try #require(Recurrence.dueTransactions(of: r, now: now).first)
        #expect(t.amount == r.amount && t.kind == r.kind && t.merchant == r.merchant)
        #expect(t.categoryID == r.categoryID && t.tags == r.tags && t.listID == r.listID)
        #expect(t.source == .recurring && t.status == .confirmed)
        #expect(t.createdAt == now)
        #expect(t.externalID == "recurring:\(r.id.uuidString.lowercased()):2026-07-05")
        #expect(t.externalID?.hasPrefix(Recurrence.prefix(ruleID: r.id)) == true)
    }

    @Test func externalIDsAreUnique() {
        let ids = Recurrence.dueTransactions(of: rule(.weekly, bogota(2025, 1, 1)), now: bogota(2026, 12, 25)).compactMap(\.externalID)
        #expect(ids.count == 103)
        #expect(Set(ids).count == ids.count)
    }

    @Test func names() {
        #expect(RecurrenceFrequency.allCases.map(\.displayName) == ["Cada semana", "Cada 2 semanas", "Cada mes", "Cada año"])
    }

    @Test func changingFrequencySkipsPastDates() {
        let now = bogota(2026, 12, 25, 12)
        let weekly = rule(.weekly, bogota(2026, 11, 5, 9), lastCreated: bogota(2026, 11, 5, 9))
        let monthly = Recurrence.changing(weekly, to: .monthly, now: now)
        #expect(due(monthly, now).isEmpty)
        #expect(Recurrence.nextDate(of: monthly) == bogota(2027, 1, 5, 9))
    }

    @Test func changingFrequencyTwiceKeepsTheDay() {
        let now = bogota(2026, 12, 25, 12)
        let monthly = rule(.monthly, bogota(2026, 10, 5, 9), lastCreated: bogota(2026, 12, 5, 9))
        let weekly = Recurrence.changing(monthly, to: .weekly, now: now)
        #expect(Recurrence.nextDate(of: weekly) == bogota(2026, 12, 26, 9))
        #expect(Recurrence.nextDate(of: Recurrence.changing(weekly, to: .monthly, now: now)) == bogota(2027, 1, 19, 9))
    }

    @Test func sameFrequencyChangesNothing() {
        let r = rule(.monthly, bogota(2026, 10, 5), lastCreated: bogota(2026, 11, 5))
        #expect(Recurrence.changing(r, to: .monthly, now: bogota(2026, 12, 25)) == r)
    }

    @Test func recurringMovementsAreRecognized() {
        let r = rule(.weekly, bogota(2026, 12, 1))
        #expect(Recurrence.dueTransactions(of: r, now: bogota(2026, 12, 8)).map(\.isRecurring) == [true])
        #expect(!Transaction(amount: cop(1), date: bogota(2026, 12, 1)).isRecurring)
    }
}
