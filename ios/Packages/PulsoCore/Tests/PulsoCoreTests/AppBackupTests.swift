import Foundation
import Testing
@testable import PulsoCore

private let bank = Account(
    id: AccountID(rawValue: "bank"), name: "Banco", emoji: "🏦", knownBalance: cop(100_000), balanceDate: bogota(2026, 4, 1), sortOrder: 0
)
private let cash = Account(
    id: AccountID(rawValue: "cash"), name: "Efectivo", emoji: "💵", knownBalance: cop(0), balanceDate: bogota(2026, 4, 1), sortOrder: 1
)
private let company = SpendingList(id: ListID(rawValue: "company"), name: "Empresa", emoji: "💼", sortOrder: 1)
private let pets = SpendingCategory(id: "pets", name: "Mascotas", emoji: "🐶", colorHex: "#C2EDFD", sortOrder: 11)
private let ruleID = UUID(uuidString: "00000000-0000-4000-8000-00000000000A")!

private func uuid(_ last: Int) -> UUID { UUID(uuidString: "00000000-0000-4000-8000-00000000000\(last)")! }

/// One of everything, with a moment that has decimals.
private func sample() -> AppBackup {
    var categories = DefaultCategories.all
    categories[0].name = "Comida"
    categories[8].isHidden = true
    return AppBackup(
        lists: [.personal, company],
        accounts: [bank, cash],
        categories: categories + [pets],
        transactions: [
            Transaction(
                id: uuid(1), amount: Money(minorUnits: 1_234_550), date: bogota(2026, 4, 3), merchant: "Concentrado", note: "ida",
                categoryID: pets.id, source: .voice, externalID: "mm-1", tags: ["perro"], listID: company.id, accountID: bank.id,
                createdAt: Date(timeIntervalSinceReferenceDate: 797_000_000.123456)
            ),
            Transaction(id: uuid(2), amount: cop(50_000), kind: .income, date: bogota(2026, 4, 4), accountID: cash.id),
        ],
        transfers: [AccountTransfer(id: uuid(3), amount: cop(20_000), from: bank.id, to: cash.id, date: bogota(2026, 4, 5), note: "Cajero")],
        budgets: [Budget(id: uuid(4), categoryID: pets.id, monthlyLimit: cop(80_000), startMonth: month(2026, 4), listID: company.id)],
        recurring: [RecurringRule(
            id: ruleID, amount: cop(30_000), kind: .expense, merchant: "Gimnasio", categoryID: DefaultCategories.healthID,
            accountID: bank.id, frequency: .monthly, start: bogota(2026, 4, 2)
        )]
    )
}

/// The app's data after accepting a plan.
private func applying(_ plan: ImportPlan, to stored: AppBackup = AppBackup()) -> AppBackup {
    var result = stored
    result.lists = stored.lists.filter { old in !plan.lists.contains { $0.id == old.id } } + plan.lists
    result.categories = stored.categories.filter { old in !plan.categories.contains { $0.id == old.id } } + plan.categories
    result.categories.sort { $0.sortOrder < $1.sortOrder }
    result.accounts += plan.accounts
    result.transactions += plan.added
    result.transfers += plan.transfers
    result.budgets += plan.budgets
    result.recurring += plan.recurring
    return result
}

@Suite("Export and import the app's data")
struct AppBackupTests {
    @Test func aNewAppEndsUpWithTheSameData() throws {
        let original = sample()
        let file = try AppBackup(fileData: original.fileData())
        #expect(file == original)
        let plan = file.importPlan(into: AppBackup())
        #expect(applying(plan) == original)
        // Only what differs from a new app.
        #expect(plan.lists == [company])
        #expect(plan.categories.map(\.name) == ["Comida", "Educación", "Mascotas"])
        #expect(plan.source == .appBackup && plan.skipped == 0 && plan.alreadyImported == 0)
        #expect(plan.balances.map(\.balance) == [Money(minorUnits: 6_765_450), cop(70_000)])
    }

    @Test func importingAgainChangesNothing() {
        let original = sample()
        let again = original.importPlan(into: original)
        #expect(again.isEmpty && again.alreadyImported == 3)
        #expect(again.balances.count == 2)
        #expect(AppBackup().importPlan(into: original).isEmpty)
        #expect(AppBackup().importPlan(into: AppBackup()).isEmpty)
    }

    @Test func whatTheAppHasStaysAsItIs() throws {
        var stored = sample()
        stored.transactions[0].amount = cop(9)
        stored.transactions.remove(at: 1)
        stored.categories[0].name = "Mercado y aseo"
        stored.accounts[0].knownBalance = cop(5)
        stored.lists[0].name = "Casa"
        let plan = sample().importPlan(into: stored)
        #expect(plan.added.map(\.id) == [uuid(2)])
        #expect(plan.categories.isEmpty && plan.accounts.isEmpty && plan.lists.isEmpty)
        #expect(applying(plan, to: stored).transactions.map(\.amount) == [cop(9), cop(50_000)])
    }

    @Test func theSameNameIsTheSameThing() throws {
        var stored = AppBackup()
        stored.lists.append(SpendingList(id: ListID(rawValue: "mine"), name: "empresa", emoji: "🏢", sortOrder: 1))
        stored.categories.append(SpendingCategory(id: "mine", name: "mascotas", emoji: "🐱", colorHex: "#C2EDFD", sortOrder: 11))
        stored.accounts = [Account(id: AccountID(rawValue: "mine"), name: "BANCO", emoji: "🟣", knownBalance: cop(7), balanceDate: bogota(2026, 12, 1))]
        let plan = sample().importPlan(into: stored)
        #expect(plan.lists.isEmpty && plan.accounts == [cash] && !plan.categories.contains { $0.id == pets.id })
        let movement = try #require(plan.added.first)
        #expect(movement.listID.rawValue == "mine" && movement.categoryID == "mine" && movement.accountID?.rawValue == "mine")
        #expect(plan.transfers.first?.from.rawValue == "mine" && plan.budgets.first?.categoryID == "mine")
        #expect(plan.recurring.first?.accountID?.rawValue == "mine")
        // The balance typed here already includes what came before.
        #expect(plan.balances.map(\.balance) == [cop(7), cop(70_000)])
    }

    @Test func newItemsGoAfterTheOnesInTheApp() {
        var stored = AppBackup()
        stored.categories.append(SpendingCategory(id: "books", name: "Libros", emoji: "📖", colorHex: "#C2EDFD", sortOrder: 11))
        stored.accounts = [Account(id: AccountID(rawValue: "nu"), name: "Nu", emoji: "🟣", knownBalance: cop(0), balanceDate: bogota(2026, 4, 1))]
        let plan = sample().importPlan(into: stored)
        #expect(plan.categories.last?.id == pets.id && plan.categories.last?.sortOrder == 12)
        #expect(plan.accounts.map(\.sortOrder) == [1, 2])
    }

    @Test func movementsBothAppsGotFromMoneyManagerAreNotRepeated() {
        var stored = AppBackup()
        stored.transactions = [Transaction(amount: cop(1), date: bogota(2026, 4, 3), externalID: "mm-1")]
        let plan = sample().importPlan(into: stored)
        #expect(plan.added.map(\.id) == [uuid(2)] && plan.alreadyImported == 1)
    }

    @Test func aLimitTheAppHasForTheSameMonthStays() {
        var stored = sample()
        stored.budgets[0].id = UUID()
        #expect(sample().importPlan(into: stored).budgets.isEmpty)
        stored.budgets[0].startMonth = month(2026, 5)
        #expect(sample().importPlan(into: stored).budgets.count == 1)
    }

    @Test func aRecurringRuleDoesNotRepeatMovementsTheAppKept() throws {
        var stored = AppBackup()
        stored.transactions = [6, 5].map {
            Transaction(
                amount: cop(30_000), date: bogota(2026, $0, 2),
                externalID: Recurrence.externalID(ruleID: ruleID, day: CalendarDay(containing: bogota(2026, $0, 2)))
            )
        }
        let rule = try #require(sample().importPlan(into: stored).recurring.first)
        #expect(Recurrence.dueTransactions(of: rule, now: bogota(2026, 8, 10)).map(\.date) == [bogota(2026, 7, 2), bogota(2026, 8, 2)])
        #expect(sample().importPlan(into: AppBackup()).recurring.first?.lastCreated == bogota(2026, 4, 2))
    }

    @Test func whatCannotBeStoredIsCountedAndNothingGetsLostInAMissingList() {
        var file = sample()
        file.transactions[0].amount = cop(0)
        file.transactions[1].listID = ListID(rawValue: "missing")
        file.transactions.append(file.transactions[1])
        file.transfers[0].to = bank.id
        let plan = file.importPlan(into: AppBackup())
        #expect(plan.skipped == 2 && plan.alreadyImported == 1)
        #expect(plan.added.map(\.listID) == [.personal] && plan.transfers.isEmpty)
    }

    @Test func otherFilesAreRejected() throws {
        for text in ["", "{}", "[1]", #"{"format":"other","version":1,"data":{}}"#, #"{"format":"pulso-backup","version":1,"data":{}}"#] {
            #expect(throws: AppBackup.ReadError.notABackup) { try AppBackup(fileData: Data(text.utf8)) }
        }
        #expect(throws: AppBackup.ReadError.newerVersion) {
            try AppBackup(fileData: Data(#"{"format":"pulso-backup","version":2,"data":7}"#.utf8))
        }
    }

    @Test func theEncryptedMessageStaysInTheApp() throws {
        var backup = AppBackup()
        backup.transactions = [Transaction(amount: cop(1), date: bogota(2026, 4, 3), rawTextEncrypted: Data([1, 2, 3]))]
        #expect(try AppBackup(fileData: backup.fileData()).transactions.first?.rawTextEncrypted == nil)
    }

    /// Copies people saved must open forever. Never change this text; if this fails, convert the old format.
    @Test func aFileFromVersion1StillOpens() throws {
        var expected = sample()
        expected.categories = [pets]
        let file = #"""
            {"data":{
            "accounts":[{"balanceDate":796755600,"emoji":"🏦","id":"bank","knownBalance":{"currency":"COP","minorUnits":10000000},
            "name":"Banco","sortOrder":0},
            {"balanceDate":796755600,"emoji":"💵","id":"cash","knownBalance":{"currency":"COP","minorUnits":0},"name":"Efectivo",
            "sortOrder":1}],
            "budgets":[{"categoryID":"pets","id":"00000000-0000-4000-8000-000000000004","listID":"company",
            "monthlyLimit":{"currency":"COP","minorUnits":8000000},"startMonth":{"month":4,"year":2026}}],
            "categories":[{"colorHex":"#C2EDFD","emoji":"🐶","id":"pets","isDefault":false,"isHidden":false,"name":"Mascotas",
            "sortOrder":11}],
            "lists":[{"emoji":"🤫","id":"default.personal","name":"Personal","sortOrder":0},
            {"emoji":"💼","id":"company","name":"Empresa","sortOrder":1}],
            "recurring":[{"accountID":"bank","amount":{"currency":"COP","minorUnits":3000000},"categoryID":"default.salud",
            "frequency":"monthly","id":"00000000-0000-4000-8000-00000000000A","kind":"expense","lastCreated":796842000,
            "listID":"default.personal","merchant":"Gimnasio","start":796842000,"tags":[]}],
            "transactions":[{"accountID":"bank","amount":{"currency":"COP","minorUnits":1234550},"categoryID":"pets",
            "createdAt":797000000.123456,"date":796928400,"externalID":"mm-1","id":"00000000-0000-4000-8000-000000000001",
            "kind":"expense","listID":"company","merchant":"Concentrado","note":"ida","source":"voice","status":"confirmed",
            "tags":["perro"],"updatedAt":797000000.123456},
            {"accountID":"cash","amount":{"currency":"COP","minorUnits":5000000},"categoryID":"default.otros",
            "createdAt":797014800,"date":797014800,"id":"00000000-0000-4000-8000-000000000002","kind":"income",
            "listID":"default.personal","source":"manual","status":"confirmed","tags":[],"updatedAt":797014800}],
            "transfers":[{"amount":{"currency":"COP","minorUnits":2000000},"createdAt":797101200,"date":797101200,"from":"bank",
            "id":"00000000-0000-4000-8000-000000000003","note":"Cajero","to":"cash"}]},"format":"pulso-backup","version":1}
            """#
        #expect(try AppBackup(fileData: Data(file.utf8)) == expected)
    }
}
