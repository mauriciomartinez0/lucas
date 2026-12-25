import Foundation
import Testing
@testable import PulsoCore

@Suite("Home summary")
struct HomeSummaryTests {
    let dec = month(2026, 12)

    func summary(_ transactions: [Transaction], _ budgets: [Budget] = []) -> HomeSummary {
        HomeSummary(transactions: transactions, budgets: budgets, month: dec)
    }

    func budget(_ id: CategoryID, _ pesos: Int64) -> Budget {
        Budget(categoryID: id, monthlyLimit: cop(pesos), startMonth: month(2026, 1))
    }

    @Test func empty() {
        let s = summary([])
        #expect(s.spent.isZero && s.income.isZero && s.balance.isZero)
        #expect(s.budget == nil && s.expenseBars.isEmpty && s.incomeBars.isEmpty)
    }

    @Test func totalsAndBars() {
        let s = summary([
            tx(100_000, .expense, bogota(2026, 12, 1), category: DefaultCategories.utilitiesID),
            tx(50_000, .expense, bogota(2026, 12, 2), category: DefaultCategories.utilitiesID),
            tx(75_000, .expense, bogota(2026, 12, 3), category: DefaultCategories.shoppingID),
            tx(20_000, .income, bogota(2026, 12, 4), category: DefaultCategories.transfersID),
            tx(999_000, .expense, bogota(2026, 11, 30), category: DefaultCategories.homeID),
        ])
        #expect(s.spent == cop(225_000))
        #expect(s.income == cop(20_000))
        #expect(s.balance == cop(-205_000))
        #expect(s.bars(.expense).map(\.categoryID) == [DefaultCategories.utilitiesID, DefaultCategories.shoppingID])
        #expect(s.bars(.expense).map(\.amountFraction) == [1, 0.5])
        #expect(s.bars(.income).map(\.amount) == [cop(20_000)])
        #expect(s.bars(.expense).allSatisfy { $0.limit == nil && $0.percentOfLimit == nil && !$0.isOverLimit })
    }

    @Test func budgets() throws {
        let s = summary(
            [
                tx(116_000, .expense, bogota(2026, 12, 1), category: DefaultCategories.utilitiesID),
                tx(10_000, .expense, bogota(2026, 12, 1), category: DefaultCategories.homeID),
                tx(40_000, .income, bogota(2026, 12, 1), category: DefaultCategories.utilitiesID),
            ],
            [budget(DefaultCategories.utilitiesID, 100_000), budget(DefaultCategories.healthID, 232_000)]
        )
        // A budget without spend has a bar too.
        #expect(s.expenseBars.map(\.categoryID) == [DefaultCategories.utilitiesID, DefaultCategories.homeID, DefaultCategories.healthID])
        let over = s.expenseBars[0]
        #expect(over.isOverLimit && over.percentOfLimit == 116)
        #expect(over.amountFraction == 0.5)
        #expect(try #require(over.limitFraction) < 0.5)
        let unused = s.expenseBars[2]
        #expect(unused.amount.isZero && unused.limitFraction == 1 && unused.percentOfLimit == 0 && !unused.isOverLimit)
        // Only the budgeted categories count.
        #expect(s.budget == BudgetProgress(spent: cop(116_000), limit: cop(332_000)))
        // Income has no budgets.
        #expect(s.incomeBars.count == 1 && s.incomeBars[0].limit == nil)
    }

    @Test func percentIsRoundedDownAndCapped() {
        let almost = summary([tx(99_900, .expense, bogota(2026, 12, 1))], [budget(DefaultCategories.otherID, 100_000)])
        #expect(almost.expenseBars[0].percentOfLimit == 99)
        let tiny = Budget(categoryID: DefaultCategories.otherID, monthlyLimit: Money(minorUnits: 1), startMonth: dec)
        let huge = Transaction(amount: Money(minorUnits: .max), date: bogota(2026, 12, 1))
        #expect(summary([huge], [tiny]).expenseBars[0].percentOfLimit == 999)
        let zero = Budget(categoryID: DefaultCategories.otherID, monthlyLimit: .zero(), startMonth: dec)
        #expect(summary([], [zero]).expenseBars[0].percentOfLimit == nil)
        #expect(summary([], [zero]).expenseBars[0].amountFraction == 0)
    }

    @Test func tiesAreStable() {
        let s = summary([
            tx(1_000, .expense, bogota(2026, 12, 1), category: DefaultCategories.shoppingID),
            tx(1_000, .expense, bogota(2026, 12, 1), category: DefaultCategories.homeID),
        ])
        #expect(s.expenseBars.map(\.categoryID) == [DefaultCategories.shoppingID, DefaultCategories.homeID])
    }
}
