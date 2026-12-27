import Foundation
import Testing
@testable import PulsoCore

private typealias Backup = MoneyManagerBackup

private let transferID = "00000000-0000-4000-8000-000000000001"

private func entry(
    _ id: String, _ type: String, _ amount: Double, _ date: Date, _ title: String = "", in account: String = "bank",
    category: String = "food", currency: String = "COP", note: String = "", to other: String = "", transfer: String = ""
) -> Backup.Entry {
    .init(id: id, type: type, amount: amount, currencyCode: currency, date: date, title: title, note: note,
          accountID: account, categoryID: category, otherAccountID: other, transferID: transfer)
}

private func backup(_ entries: [Backup.Entry]) -> Backup {
    Backup(
        accounts: [
            .init(id: "bank", name: "Banco", groupID: "1", isDeleted: false),
            .init(id: "cash", name: "Billetera", groupID: "11", isDeleted: false),
            .init(id: "old", name: "Vieja", groupID: "4", isDeleted: true),
            .init(id: "unused", name: "Tarjetas de crédito", groupID: "2", isDeleted: false),
        ],
        categories: [
            .init(id: "food", name: "🍜 Comida", parentID: "0"),
            .init(id: "dinner", name: "Cena", parentID: "food"),
            .init(id: "health", name: "🧘🏼 Salud", parentID: "0"),
            .init(id: "favorOut", name: "favor", parentID: ""),
            .init(id: "favorIn", name: "Favor", parentID: ""),
            .init(id: "other", name: "Otro", parentID: "0"),
            .init(id: "culture", name: "🖼 Cultura", parentID: "0"),
        ],
        entries: entries
    )
}

private func plan(_ entries: [Backup.Entry], _ existing: MoneyManagerImport.Existing = .init()) -> ImportPlan {
    MoneyManagerImport.plan(backup(entries), existing: existing)
}

private func stored(
    _ pesos: Int64, _ date: Date, _ merchant: String, _ kind: TransactionKind = .expense, source: TransactionSource = .email
) -> Transaction {
    Transaction(amount: cop(pesos), kind: kind, date: date, merchant: merchant, source: source)
}

/// The app's data after accepting a plan.
private func applying(_ plan: ImportPlan, to existing: MoneyManagerImport.Existing = .init()) -> MoneyManagerImport.Existing {
    var result = existing
    result.accounts = existing.accounts.filter { old in !plan.accounts.contains { $0.id == old.id } } + plan.accounts
    result.categories += plan.categories
    result.transactions = existing.transactions.filter { old in !plan.completed.contains { $0.id == old.id } } + plan.completed + plan.added
    result.transfers += plan.transfers
    return result
}

@Suite("Import from Money Manager")
struct MoneyManagerImportTests {
    let day = bogota(2026, 4, 11, 9)

    @Test func movementsKeepTheirValues() throws {
        let plan = plan([
            entry("A1", "1", 7_300.5, day, " Taxi ", category: "health", note: "ida"),
            entry("A2", "0", 100_000, bogota(2026, 4, 12), category: "other"),
        ])
        #expect(plan.added.count == 2 && plan.completed.isEmpty && plan.skipped == 0)
        let taxi = try #require(plan.added.first)
        #expect(taxi.amount == Money(minorUnits: 730_050) && taxi.kind == .expense && taxi.date == day)
        #expect(taxi.merchant == "Taxi" && taxi.note == "ida" && taxi.categoryID == DefaultCategories.healthID)
        #expect(taxi.accountID == AccountID(rawValue: "mm-bank") && taxi.externalID == "mm-a1" && !taxi.isRecurring)
        #expect(plan.added[1].kind == .income && plan.added[1].merchant == nil)
        #expect(plan.added[1].categoryID == DefaultCategories.otherID)
        #expect(plan.categories.isEmpty)
        #expect(plan.dates == day...bogota(2026, 4, 12))
    }

    @Test func onlyAccountsInUseAreCreatedAndTheirBalancesAddUp() {
        let plan = plan([
            entry("A1", "0", 500_000, day),
            entry("A2", "1", 120_000, day),
            entry("T1", "3", 100_000, bogota(2026, 4, 13), "Cajero", to: "cash", transfer: transferID),
            entry("T2", "4", 100_000, bogota(2026, 4, 13), "Cajero", in: "cash", to: "bank", transfer: transferID),
            entry("A3", "1", 30_000, bogota(2026, 4, 14), in: "cash"),
        ])
        #expect(plan.accounts.map(\.name) == ["Banco", "Billetera"])
        #expect(plan.accounts.map(\.emoji) == ["🏦", "💵"])
        #expect(plan.transfers.count == 1)
        #expect(plan.transfers.first?.note == "Cajero")
        #expect(plan.balances.map(\.balance) == [cop(280_000), cop(70_000)])
    }

    @Test func balanceCorrectionsAreNotExpensesNorIncome() {
        let plan = plan([
            entry("A1", "0", 500_000, day),
            entry("A2", "1", 80_000, bogota(2026, 5, 1), "Ingresos", category: "-4"),
            entry("A3", "0", 2, bogota(2026, 6, 1), "Difference", category: "-4"),
        ])
        #expect(plan.added.map(\.externalID) == ["mm-a1"])
        #expect(plan.accounts.first?.knownBalance == cop(-79_998))
        #expect(plan.balances.map(\.balance) == [cop(420_002)])
    }

    @Test func transfersWithADeletedAccountStillCount() {
        let plan = plan([
            entry("A1", "0", 500_000, day),
            entry("T1", "3", 200_000, bogota(2026, 5, 1), to: "old", transfer: transferID),
            entry("T2", "4", 200_000, bogota(2026, 5, 1), in: "old", to: "bank", transfer: transferID),
        ])
        #expect(plan.accounts.map(\.name) == ["Banco"])
        #expect(plan.transfers.count == 1 && plan.skipped == 0)
        #expect(plan.balances.map(\.balance) == [cop(300_000)])
    }

    @Test func categoriesAreMatchedByNameOrCreated() {
        let plan = plan([
            entry("A1", "1", 1_000, day, category: "dinner"),
            entry("A2", "1", 1_000, day, category: "favorOut"),
            entry("A3", "0", 1_000, day, category: "favorIn"),
            entry("A4", "1", 1_000, day, category: "missing"),
            entry("A5", "1", 1_000, day, category: "culture"),
        ])
        #expect(plan.categories.map(\.name) == ["Comida", "Favor", "Cultura"])
        #expect(plan.categories.map(\.emoji) == ["🍜", "🤝", "🖼\u{FE0F}"])
        #expect(plan.categories.map(\.sortOrder) == [11, 12, 13])
        #expect(plan.added.map(\.categoryID.rawValue) == ["mm-food", "mm-favorout", "mm-favorout", "default.otros", "mm-culture"])
    }

    @Test func aMovementTheAppAlreadyHadIsCompletedInsteadOfRepeated() throws {
        let exact = stored(21_000, bogota(2026, 10, 5, 13), "Telefonía")
        let rounded = stored(48_350, bogota(2026, 10, 13, 8), "Empresa de energía")
        let other = stored(400_000, bogota(2026, 11, 4), "Ana", .income)
        let typed = stored(48_350, bogota(2026, 10, 13, 8), "Mercado", source: .manual)
        let existing = MoneyManagerImport.Existing(transactions: [exact, rounded, other, typed])
        let plan = plan([
            entry("A1", "1", 21_000, bogota(2026, 10, 5, 20), "Recarga"),
            entry("A2", "1", 21_000, bogota(2026, 10, 6, 10), "Otra recarga"),
            entry("A3", "1", 48_000, bogota(2026, 10, 13, 12), "Energía"),
        ], existing)
        #expect(plan.completed.map(\.id) == [exact.id, rounded.id])
        #expect(plan.added.map(\.externalID) == ["mm-a2"])
        let energy = try #require(plan.completed.last)
        #expect(energy.amount == cop(48_000) && energy.merchant == "Energía" && energy.note == "Empresa de energía")
        #expect(energy.accountID == AccountID(rawValue: "mm-bank") && energy.externalID == "mm-a3")
    }

    @Test func importingAgainAddsOnlyWhatIsNew() {
        let first = [
            entry("A1", "0", 500_000, day),
            entry("A2", "1", 20_000, day, category: "favorOut"),
            entry("T1", "3", 100_000, bogota(2026, 4, 13), to: "cash", transfer: transferID),
            entry("T2", "4", 100_000, bogota(2026, 4, 13), in: "cash", to: "bank", transfer: transferID),
        ]
        let existing = applying(plan(first))
        let again = plan(first, existing)
        #expect(again.isEmpty && again.alreadyImported == 3)
        #expect(again.balances.map(\.balance) == [cop(380_000), cop(100_000)])

        let later = plan(first + [
            entry("A3", "1", 5_000, bogota(2026, 12, 27)),
            entry("A4", "1", 1_000, bogota(2026, 12, 27), category: "-4"),
        ], existing)
        #expect(later.added.map(\.externalID) == ["mm-a3"] && later.accounts.count == 1)
        #expect(later.balances.map(\.balance) == [cop(374_000), cop(100_000)])
    }

    @Test func deletedMovementsStayDeleted() {
        let entries = [entry("A1", "1", 5_000, day)]
        var existing = applying(plan(entries))
        existing.deleted = [existing.transactions[0].id]
        #expect(plan(entries, existing).isEmpty)
    }

    @Test func anAccountTheUserAlreadyCreatedKeepsItsBalance() {
        let account = Account(id: AccountID(rawValue: "mine"), name: "banco", emoji: "🟣", knownBalance: cop(75_000), balanceDate: bogota(2026, 12, 27))
        let plan = plan([entry("A1", "0", 500_000, day)], .init(accounts: [account]))
        #expect(plan.accounts.isEmpty)
        #expect(plan.added.first?.accountID == account.id)
        #expect(plan.balances.map(\.balance) == [cop(75_000)])
    }

    @Test func rowsThatCannotBeStoredAreCounted() {
        let plan = plan([
            entry("A1", "1", 0, day),
            entry("A2", "1", 10, day, currency: "USD"),
            entry("A3", "1", .infinity, day),
            entry("A4", "9", 10, day),
            entry("T1", "3", 10, day, to: "bank", transfer: transferID),
        ])
        #expect(plan.skipped == 5)
        #expect(plan.added.isEmpty && plan.transfers.isEmpty)
        #expect(MoneyManagerImport.plan(backup([]), existing: .init()).isEmpty)
    }
}
