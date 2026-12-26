import Foundation
import Testing
@testable import PulsoCore

private let debit = Account(
    id: AccountID(rawValue: "debit"), name: "Débito", emoji: "💳",
    knownBalance: cop(500_000), balanceDate: bogota(2026, 12, 10, 10), sortOrder: 0
)
private let savings = Account(
    id: AccountID(rawValue: "savings"), name: "Ahorros Nu", emoji: "🐷",
    knownBalance: cop(2_000_000), balanceDate: bogota(2026, 12, 10, 10), sortOrder: 1
)

private func move(
    _ pesos: Int64, _ kind: TransactionKind, _ date: Date, in account: Account?,
    entered: Date? = nil, merchant: String? = nil, list: ListID = .personal, source: TransactionSource = .manual
) -> Transaction {
    Transaction(
        amount: cop(pesos), kind: kind, date: date, merchant: merchant, source: source,
        listID: list, accountID: account?.id, createdAt: entered
    )
}

@Suite("Account balances")
struct AccountBalanceTests {
    func balances(_ transactions: [Transaction], _ transfers: [AccountTransfer] = []) -> [Money] {
        AccountLedger.balances(of: [debit, savings], transactions: transactions, transfers: transfers).map(\.balance)
    }

    @Test func movementsChangeOnlyTheirAccount() {
        #expect(balances([]) == [cop(500_000), cop(2_000_000)])
        #expect(balances([
            move(80_000, .expense, bogota(2026, 12, 11), in: debit),
            move(1_000_000, .income, bogota(2026, 12, 15), in: savings),
            move(30_000, .expense, bogota(2026, 12, 12), in: nil),
        ]) == [cop(420_000), cop(3_000_000)])
    }

    @Test func transfersMoveMoneyWithoutChangingTheTotal() {
        let transfer = AccountTransfer(amount: cop(300_000), from: savings.id, to: debit.id, date: bogota(2026, 12, 11))
        let result = AccountLedger.balances(of: [debit, savings], transactions: [], transfers: [transfer])
        #expect(result.map(\.balance) == [cop(800_000), cop(1_700_000)])
        #expect(AccountLedger.total(result) == cop(2_500_000))
    }

    @Test func whatHappenedBeforeTheBalanceIsAlreadyInIt() {
        // An earlier day, even if it is entered later.
        #expect(balances([move(50_000, .expense, bogota(2026, 12, 9, 20), in: debit, entered: bogota(2026, 12, 11))])[0] == cop(500_000))
        // The same day: what was entered before the balance doesn't count, what was entered after does.
        #expect(balances([move(50_000, .expense, bogota(2026, 12, 10, 8), in: debit)])[0] == cop(500_000))
        #expect(balances([move(50_000, .expense, bogota(2026, 12, 10, 8), in: debit, entered: bogota(2026, 12, 10, 11))])[0] == cop(450_000))
        // The next day counts from its first minute.
        #expect(balances([move(50_000, .expense, bogota(2026, 12, 11, 0, 0), in: debit, entered: bogota(2026, 12, 9))])[0] == cop(450_000))
    }

    @Test func aBalanceCanGoBelowZero() {
        #expect(balances([move(600_000, .expense, bogota(2026, 12, 11), in: debit)])[0] == cop(-100_000))
    }

    @Test func aTransferToADeletedAccountStillLeavesTheOther() {
        let transfer = AccountTransfer(
            amount: cop(100_000), from: debit.id, to: AccountID(rawValue: "gone"), date: bogota(2026, 12, 11)
        )
        #expect(balances([], [transfer]) == [cop(400_000), cop(2_000_000)])
    }

    @Test func transferValidation() {
        func isValid(_ amount: Money, _ from: Account, _ to: Account) -> Bool {
            AccountTransfer(amount: amount, from: from.id, to: to.id, date: bogota(2026, 12, 11)).isValid
        }
        #expect(isValid(cop(1), debit, savings))
        #expect(!isValid(cop(0), debit, savings))
        #expect(!isValid(cop(1), debit, debit))
        #expect(!isValid(cop(10_000_000_001), debit, savings))
    }

    @Test func daysMixMovementsAndTransfersNewestFirst() {
        let lunch = move(20_000, .expense, bogota(2026, 12, 11, 13), in: debit)
        let coffee = move(8_000, .expense, bogota(2026, 12, 11, 9), in: debit)
        let other = move(9_000, .expense, bogota(2026, 12, 11, 9), in: savings)
        let transfer = AccountTransfer(amount: cop(100_000), from: savings.id, to: debit.id, date: bogota(2026, 12, 12))
        let days = AccountLedger.days(of: debit.id, transactions: [coffee, other, lunch], transfers: [transfer])
        #expect(days.map(\.day.day) == [12, 11])
        #expect(days[0].entries == [.transfer(transfer, isIncoming: true)])
        #expect(days[1].entries.map(\.id) == [lunch.id, coffee.id])
        #expect(AccountLedger.flow(days, in: month(2026, 12)) == AccountFlow(incoming: cop(100_000), outgoing: cop(28_000)))
        #expect(AccountLedger.flow(days, in: month(2026, 11)) == AccountFlow(incoming: cop(0), outgoing: cop(0)))
        #expect(AccountLedger.days(of: savings.id, transactions: [], transfers: [transfer])[0].entries[0].isIncoming == false)
    }

    @Test func names() {
        #expect(Account.validName("  Nu ") == "Nu")
        #expect(Account.validName("  ") == nil)
        #expect(Account.validName(String(repeating: "a", count: 25)) == nil)
    }

    @Test func draftsAndRulesKeepTheAccount() {
        let now = bogota(2026, 12, 11)
        let draft = ManualEntryDraft(amount: cop(1_000), date: now, accountID: debit.id)
        #expect(draft.makeTransaction(now: now)?.accountID == debit.id)
        let rule = RecurringRule(
            amount: cop(1_000), kind: .expense, merchant: nil, categoryID: DefaultCategories.otherID,
            accountID: savings.id, frequency: .weekly, start: bogota(2026, 12, 4)
        )
        #expect(Recurrence.dueTransactions(of: rule, now: now).map(\.accountID) == [savings.id])
    }
}

@Suite("Suggested account")
struct SuggestedAccountTests {
    let company = ListID(rawValue: "company")

    func suggest(
        _ title: String = "", _ kind: TransactionKind = .expense, list: ListID = .personal,
        history: [Transaction] = [], accounts: [Account] = [debit, savings]
    ) -> AccountID? {
        AccountLedger.suggestedAccount(for: title, kind: kind, listID: list, history: history, accounts: accounts)
    }

    @Test func withoutHistoryTheFirstOne() {
        #expect(suggest() == debit.id)
        #expect(suggest(accounts: []) == nil)
        #expect(suggest(history: [move(1_000, .expense, bogota(2026, 12, 1), in: nil)]) == debit.id)
    }

    @Test func titleThenListThenLatest() {
        let history = [
            move(7_000_000, .income, bogota(2026, 12, 1), in: savings, merchant: "Nómina"),
            move(20_000, .expense, bogota(2026, 12, 2), in: debit, merchant: "Almuerzo"),
            move(90_000, .expense, bogota(2026, 12, 3), in: savings, merchant: "Hosting", list: company),
        ]
        #expect(suggest("nomina", .income, history: history) == savings.id)
        #expect(suggest("nomina", .expense, history: history) == debit.id)
        #expect(suggest("Taxi", history: history) == debit.id)
        #expect(suggest("Taxi", list: company, history: history) == savings.id)
        #expect(suggest("Taxi", list: ListID(rawValue: "new"), history: history) == savings.id)
    }

    @Test func rulesAndDeletedAccountsTeachNothing() {
        let gone = Account(name: "Vieja", emoji: "💳", knownBalance: cop(0), balanceDate: bogota(2026, 1, 1))
        #expect(suggest("Taxi", history: [
            move(20_000, .expense, bogota(2026, 12, 2), in: gone, merchant: "Taxi"),
            move(40_000, .expense, bogota(2026, 12, 3), in: savings, merchant: "Netflix", source: .recurring),
        ]) == debit.id)
    }
}

@Suite("Accounts in sentences")
struct AccountSentenceTests {
    static func account(_ name: String) -> Account {
        Account(id: AccountID(rawValue: name), name: name, emoji: "💳", knownBalance: cop(0), balanceDate: bogota(2026, 1, 1))
    }

    func parse(_ text: String, _ names: [String] = ["Nequi", "Tarjeta débito Nu", "Efectivo", "Falabella"]) -> ParsedEntry {
        EntryParser.parse(text, history: [], accounts: names.map(Self.account), now: bogota(2026, 12, 25, 15, 30))
    }

    @Test(arguments: [
        ("Almuerzo 20 mil con Nequi", "Almuerzo", "Nequi"),
        ("con nequi pagué 20 mil de almuerzo", "Almuerzo", "Nequi"),
        ("mercado 80 mil desde la cuenta de Nu", "Mercado", "Tarjeta débito Nu"),
        ("mercado 80 mil con mi tarjeta débito Nu", "Mercado", "Tarjeta débito Nu"),
        ("mercado 80 mil con la tarjeta de débito de Nu ayer", "Mercado", "Tarjeta débito Nu"),
        ("taxi 15 mil en efectivo", "Taxi", "Efectivo"),
        ("me consignaron 500 mil a la cuenta Nu", "", "Tarjeta débito Nu"),
        ("recibí 50 mil de Ana en Nequi", "Ana", "Nequi"),
    ])
    func named(text: String, title: String, account: String) {
        let entry = parse(text)
        #expect(entry.title == title)
        #expect(entry.accountID?.rawValue == account)
    }

    @Test(arguments: [
        ("Zapatos en Falabella 200 mil", "Zapatos en Falabella"),
        ("Pago tarjeta Nu 500 mil", "Pago tarjeta Nu"),
        ("Le pasé 50 mil a Nequi", "Nequi"),
        ("Cena con Nuria 80 mil", "Cena con Nuria"),
    ])
    func notNamed(text: String, title: String) {
        let entry = parse(text)
        #expect(entry.title == title)
        #expect(entry.accountID == nil)
    }

    @Test func aSharedNameNeedsTheWholeOne() {
        let names = ["Débito Nu", "Ahorros Nu"]
        #expect(parse("Café 8 mil con Nu", names).accountID == nil)
        #expect(parse("Café 8 mil con ahorros Nu", names).accountID?.rawValue == "Ahorros Nu")
        #expect(parse("Café 8 mil con débito Nu", names).accountID?.rawValue == "Débito Nu")
        #expect(parse("Café 8 mil con Nu").title == "Café")
    }
}
