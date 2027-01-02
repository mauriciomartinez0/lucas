import Foundation
import PulsoCore
import Testing
@testable import BitacoraLink

@MainActor
struct LinkSyncTests {
    let server = FakeServer()
    let clock = TestClock(bogota(2026, 12, 22, 15))
    let phone: Phone
    var store: MemoryStore { phone.store }

    init() { phone = Phone(server, clock) }

    // MARK: From Lucas to Bitácora

    @Test func sendsWhatIsWrittenHere() async throws {
        var t = tx(12_500, on: bogota(2026, 12, 22, 9, 5), "Éxito")
        t.amount = Money(minorUnits: 1_250_050)
        t.note = "Semana"
        t.tags = ["casa", "mes"]
        t.accountID = AccountID(rawValue: "a")
        store.add(t)
        store.add(tx(900_000, .income, on: bogota(2026, 12, 1), "Salario"))
        try await phone.connect()

        let sent = try #require(server[.expenses, t.id.remote])
        #expect(sent["date"] == .string("2026-12-22") && sent["at"] == .string("2026-12-22T14:05:00.000Z"))
        #expect(sent["amount"] == .number(12500.5) && sent["description"] == .string("Éxito") && sent["note"] == .string("Semana"))
        #expect(sent["tags"] == .array([.string("casa"), .string("mes")]) && sent["accountId"] == .string("a"))
        #expect(sent["categoryId"] == .string("default.mercado") && sent["kind"] == .string("gasto") && sent["pending"] == .number(0))
        #expect(sent["origin"] == .string("lucas") && sent["id"] == .string(t.id.remote))
        // Income goes apart, so nothing counts it as spending.
        #expect(server.alive(.expenses).count == 1 && server.alive(.incomes).map { $0["description"] } == [.string("Salario")])
        #expect(server.alive(.incomes)[0]["kind"] == nil && server.alive(.incomes)[0]["pending"] == nil)
        // Nothing else to say.
        #expect(try await phone.sync() == .init())
    }

    @Test func everyCategoryGoesUpOnceWithWhatBitacoraNeeds() async throws {
        store.edit(DefaultCategories.educationID, at: clock.now) { $0.isHidden = true }
        try await phone.connect()
        let sent = server.alive(.categories)
        #expect(sent.count == 10 && server[.categories, "default.educacion"] == nil)
        let food = try #require(server[.categories, "default.mercado"])
        #expect(food["name"] == .string("Mercado") && food["emoji"] == .string("🥑") && food["tone"] == .string("verde") && food["budget"] == .number(0))
        #expect(food["createdAt"]?.number != nil && food["hidden"] == .number(0))
        // Hidden but in use: it goes up, marked as hidden.
        store.add(tx(1, on: clock.now, category: DefaultCategories.educationID))
        try await phone.sync()
        #expect(server[.categories, "default.educacion"]?["hidden"] == .number(1))
    }

    @Test func editsAndDeletions() async throws {
        let t = tx(1000, on: bogota(2026, 12, 20))
        store.add(t)
        try await phone.connect()
        store.edit(t.id, at: clock.now) { $0.amount = cop(2000); $0.note = "x" }
        #expect(try await phone.sync().sent == 1)
        #expect(server[.expenses, t.id.remote]?["amount"] == .number(2000))
        store.edit(t.id, at: clock.now) { $0.note = nil }
        try await phone.sync()
        #expect(server[.expenses, t.id.remote]?["note"] == nil)

        store.delete(t.id, at: clock.now)
        try await phone.sync()
        #expect(server[.expenses, t.id.remote] == nil)
        // «Deshacer» after it was sent.
        store.data.movements[0].deletedAt = nil
        store.data.movements[0].value.updatedAt = clock.now
        try await phone.sync()
        #expect(server[.expenses, t.id.remote]?["amount"] == .number(2000) && server[.expenses, t.id.remote]?["kind"] == .string("gasto"))
        // A deletion that was already purged from the store.
        store.data.movements = []
        try await phone.sync()
        #expect(server.alive(.expenses).isEmpty)
    }

    @Test func anExpenseThatBecomesIncomeChangesTable() async throws {
        let t = tx(1000, on: bogota(2026, 12, 20))
        store.add(t)
        try await phone.connect()
        store.edit(t.id, at: clock.now) { $0.kind = .income }
        try await phone.sync()
        #expect(server.alive(.expenses).isEmpty && server[.incomes, t.id.remote]?["amount"] == .number(1000))
        #expect(store[t.id]?.kind == .income)
        store.edit(t.id, at: clock.now) { $0.kind = .expense }
        try await phone.sync()
        #expect(server.alive(.incomes).isEmpty && server[.expenses, t.id.remote]?["amount"] == .number(1000) && store[t.id]?.kind == .expense)
    }

    // MARK: Lists

    @Test func onlyPersonalIsShared() async throws {
        let company = ListID(rawValue: "empresa")
        let secret = tx(5, on: clock.now, list: company), mine = tx(7, on: clock.now)
        store.add(secret)
        store.add(mine)
        try await phone.connect()
        #expect(server.alive(.expenses).map { $0["id"] } == [.string(mine.id.remote)])

        // Out of Personal: it leaves Bitácora and stays here.
        store.edit(mine.id, at: clock.now) { $0.listID = company }
        try await phone.sync()
        #expect(server.alive(.expenses).isEmpty && store[mine.id]?.listID == company)
        // Even if Bitácora had edited it before finding out.
        server.write(.expenses, mine.id.remote, at: clock.now.addingTimeInterval(30), bitacoraExpense(9, on: "2026-12-22"))
        try await phone.sync()
        try await phone.sync()
        #expect(server.alive(.expenses).isEmpty && store[mine.id]?.amount == cop(7) && store[mine.id]?.listID == company)
        // And back.
        store.edit(mine.id, at: clock.now) { $0.listID = .personal }
        try await phone.sync()
        #expect(server[.expenses, mine.id.remote]?["amount"] == .number(7))
    }

    // MARK: From Bitácora to Lucas

    @Test func bringsWhatBitacoraWrites() async throws {
        try await phone.connect()
        let written = clock.now
        server.write(.expenses, "6f9619ff-8b86-4011-b42d-00c04fc964ff", at: written, bitacoraExpense(25_000, on: "2026-12-22", "Almuerzo", createdAt: written))
        server.write(.expenses, "gasto-viejo", at: written, bitacoraExpense(1_000, on: "2026-12-05", "Sin descripción", category: "default.salud"))
        server.write(.incomes, "10000000-0000-4000-8000-000000000000", at: written, ["date": .string("2026-12-15"), "amount": .number(500), "description": .string("Venta"), "categoryId": .null])
        try await phone.sync()

        #expect(store.visible.map(\.merchant) == [nil, "Venta", "Almuerzo"])
        let old = store.visible[0], income = store.visible[1], lunch = store.visible[2]
        #expect(lunch.amount == cop(25_000) && lunch.categoryID == DefaultCategories.otherID && abs(lunch.date.timeIntervalSince(written)) < 0.001)
        #expect(lunch.id == UUID(uuidString: "6f9619ff-8b86-4011-b42d-00c04fc964ff"))
        // Written another day: at noon.
        #expect(old.date == bogota(2026, 12, 5, 12) && old.categoryID == DefaultCategories.healthID && old.id == LinkMapping.movementID("gasto-viejo"))
        #expect(income.kind == .income)
        // What came is not sent back.
        #expect(try await phone.sync() == .init())
        #expect(server[.expenses, "gasto-viejo"]?["origin"] == nil)
    }

    @Test func editingHereKeepsWhatOnlyBitacoraKnows() async throws {
        try await phone.connect()
        var purchase = bitacoraExpense(1000.505, on: "2026-12-10", "Tenis", kind: "compra")
        purchase["wishId"] = .string("deseo")
        server.write(.expenses, "compra", at: clock.now, purchase)
        try await phone.sync()
        let id = store.visible[0].id
        store.edit(id, at: clock.now) { $0.merchant = "Zapatos" }
        try await phone.sync()
        let sent = try #require(server[.expenses, "compra"])
        #expect(sent["description"] == .string("Zapatos") && sent["kind"] == .string("compra") && sent["wishId"] == .string("deseo"))
        // Not touched here: the exact amount and «no category» stay.
        #expect(sent["amount"] == .number(1000.505) && sent["categoryId"] == .null && sent["at"] == nil)
    }

    @Test func editingThereKeepsWhatOnlyLucasKnows() async throws {
        var t = tx(1000, on: bogota(2026, 12, 20, 9, 5), "Éxito", category: DefaultCategories.homeID)
        t.source = .voice
        t.cardLast4 = "1234"
        t.externalID = "recurring:x:2026-12-20"
        store.add(t)
        try await phone.connect()
        server.write(.expenses, t.id.remote, at: clock.now, ["amount": .number(1500), "date": .string("2026-12-19")])
        try await phone.sync()
        let edited = try #require(store[t.id])
        // Another day at the same time.
        #expect(edited.amount == cop(1500) && edited.date == bogota(2026, 12, 19, 9, 5))
        #expect(edited.merchant == "Éxito" && edited.source == .voice && edited.cardLast4 == "1234" && edited.externalID == t.externalID && edited.categoryID == DefaultCategories.homeID)
        #expect(try await phone.sync().sent == 0)
    }

    @Test func deletedInBitacora() async throws {
        let t = tx(1000, on: bogota(2026, 12, 20))
        store.add(t)
        try await phone.connect()
        server.delete(.expenses, t.id.remote, at: clock.now)
        try await phone.sync()
        #expect(store.visible.isEmpty && store.data.movements[0].deletedAt != nil)
        #expect(try await phone.sync().sent == 0)
    }

    @Test func aPendingPaymentArrivesWhenItIsPaid() async throws {
        try await phone.connect()
        server.write(.expenses, "pago", at: clock.now, bitacoraExpense(80_000, on: "2026-12-30", "Luz", kind: "pago", pending: true))
        try await phone.sync()
        #expect(store.visible.isEmpty && server[.expenses, "pago"] != nil)
        server.write(.expenses, "pago", at: clock.now, ["pending": .number(0), "date": .string("2026-12-22")])
        try await phone.sync()
        #expect(store.visible.map(\.merchant) == ["Luz"])
        server.write(.expenses, "pago", at: clock.now, ["pending": .number(1)])
        try await phone.sync()
        try await phone.sync()
        #expect(store.visible.isEmpty && server[.expenses, "pago"]?["pending"] == .number(1))
    }

    @Test func unreadableRecordsAreLeftAlone() async throws {
        try await phone.connect()
        for (id, fields) in [
            "sin-monto": ["date": .string("2026-12-01")], "negativo": bitacoraExpense(-5, on: "2026-12-01"), "cero": bitacoraExpense(0, on: "2026-12-01"),
            "fecha": bitacoraExpense(5, on: "2026-02-31"), "raro": bitacoraExpense(1e300, on: "2026-12-01"), "nada": [:],
        ] as [String: JSONValue.Object] { server.write(.expenses, id, at: clock.now, fields) }
        server.write(.categories, "sin-nombre", at: clock.now, [:])
        try await phone.sync()
        try await phone.sync()
        #expect(store.visible.isEmpty && server.alive(.expenses).count == 6 && store.data.categories.count == 11)
    }

    // MARK: Both at once

    @Test func theLastChangeWins() async throws {
        let t = tx(1000, on: bogota(2026, 12, 20), "Éxito")
        store.add(t)
        try await phone.connect()
        // Here first, there later.
        store.edit(t.id, at: clock.now) { $0.amount = cop(2) }
        server.write(.expenses, t.id.remote, at: clock.now.addingTimeInterval(10), ["amount": .number(3)])
        try await phone.sync()
        #expect(store[t.id]?.amount == cop(3) && server[.expenses, t.id.remote]?["amount"] == .number(3))
        // There first, here later.
        server.write(.expenses, t.id.remote, at: clock.now, ["amount": .number(4)])
        store.edit(t.id, at: clock.now.addingTimeInterval(10)) { $0.amount = cop(5) }
        try await phone.sync()
        #expect(store[t.id]?.amount == cop(5) && server[.expenses, t.id.remote]?["amount"] == .number(5))
        // Deleted there, edited here later: it stays.
        server.delete(.expenses, t.id.remote, at: clock.now)
        store.edit(t.id, at: clock.now.addingTimeInterval(10)) { $0.amount = cop(6) }
        try await phone.sync()
        #expect(store[t.id]?.amount == cop(6) && server[.expenses, t.id.remote]?["amount"] == .number(6))
        // Deleted here, edited there later: it comes back.
        store.delete(t.id, at: clock.now)
        server.write(.expenses, t.id.remote, at: clock.now.addingTimeInterval(10), ["amount": .number(7)])
        try await phone.sync()
        #expect(store[t.id]?.amount == cop(7) && server[.expenses, t.id.remote]?["amount"] == .number(7))
    }

    @Test func aChangeMadeWhileSyncingIsNotLost() async throws {
        let t = tx(1000, on: bogota(2026, 12, 20), "Éxito")
        store.add(t)
        try await phone.connect()
        server.write(.expenses, t.id.remote, at: clock.now, ["description": .string("Éxito Calle 80"), "amount": .number(1100)])
        // The answer is on its way when the user changes the category.
        server.onRequest = { [store, clock, server] in
            server.onRequest = nil
            store.edit(t.id, at: clock.now) { $0.categoryID = DefaultCategories.homeID }
        }
        try await phone.sync()
        for _ in 0..<2 {
            #expect(store[t.id]?.categoryID == DefaultCategories.homeID && store[t.id]?.merchant == "Éxito Calle 80" && store[t.id]?.amount == cop(1100))
            #expect(server[.expenses, t.id.remote]?["categoryId"] == .string("default.hogar") && server[.expenses, t.id.remote]?["amount"] == .number(1100))
            try await phone.sync()
        }
    }

    @Test func aClockBehindStillWinsOverWhatItSaw() async throws {
        let t = tx(1000, on: bogota(2026, 12, 20))
        store.add(t)
        try await phone.connect()
        server.write(.expenses, t.id.remote, at: clock.now.addingTimeInterval(3600), ["amount": .number(2)])
        try await phone.sync()
        store.edit(t.id, at: clock.now) { $0.amount = cop(3) }
        try await phone.sync()
        #expect(server[.expenses, t.id.remote]?["amount"] == .number(3) && store[t.id]?.amount == cop(3))
    }

    // MARK: Categories

    @Test func categoriesInBothDirections() async throws {
        try await phone.connect()
        server.write(.categories, "mascotas", at: clock.now, ["name": .string("Mascotas"), "budget": .number(50), "tone": .string("lila"), "createdAt": .number(1)])
        server.write(.expenses, "g", at: clock.now, bitacoraExpense(10, on: "2026-12-22", "Comida del perro", category: "mascotas"))
        try await phone.sync()
        let pets = CategoryID(rawValue: "mascotas")
        #expect(store.visible.first?.categoryID == pets && store.category(pets)?.emoji == "🏷️" && store.category(pets)?.sortOrder == 11)

        store.edit(pets, at: clock.now) { $0.emoji = "🐶"; $0.name = "Perro" }
        try await phone.sync()
        #expect(server[.categories, "mascotas"]?["emoji"] == .string("🐶") && server[.categories, "mascotas"]?["budget"] == .number(50))
        server.write(.categories, "default.mercado", at: clock.now, ["name": .string("Supermercado"), "budget": .number(300)])
        try await phone.sync()
        #expect(store.category(DefaultCategories.groceriesID)?.name == "Supermercado" && store.category(DefaultCategories.groceriesID)?.emoji == "🥑")
        #expect(try await phone.sync().sent == 0)

        // Deleted in Bitácora: its expenses lose the category there; here it is hidden.
        server.delete(.categories, "mascotas", at: clock.now)
        server.write(.expenses, "g", at: clock.now, ["categoryId": .null])
        try await phone.sync()
        #expect(store.category(pets)?.isHidden == true && store.visible.first?.categoryID == DefaultCategories.otherID)
        #expect(try await phone.sync().sent == 0 && server[.categories, "mascotas"] == nil)
        // Used again here: it exists again there.
        store.add(tx(3, on: clock.now, category: pets))
        try await phone.sync()
        #expect(server[.categories, "mascotas"]?["name"] == .string("Perro"))
    }

    // MARK: Accounts and recurring movements

    @Test func balancesCountEveryListAndGoUpOnceADay() async throws {
        let bank = Account(id: .init(rawValue: "b"), name: "Banco", emoji: "🏦", knownBalance: cop(100), balanceDate: bogota(2026, 12, 1), sortOrder: 0)
        let cash = Account(id: .init(rawValue: "c"), name: "Efectivo", emoji: "💵", knownBalance: cop(0), balanceDate: bogota(2026, 12, 1), sortOrder: 1)
        store.data.accounts = [bank, cash]
        store.data.transfers = [AccountTransfer(amount: cop(30), from: bank.id, to: cash.id, date: bogota(2026, 12, 3))]
        var work = tx(50, on: bogota(2026, 12, 4), list: ListID(rawValue: "empresa"))
        work.accountID = bank.id
        store.add(work)
        try await phone.connect()
        #expect(server[.accounts, "b"]?["balance"] == .number(20) && server[.accounts, "c"]?["balance"] == .number(30))
        #expect(server.alive(.expenses).isEmpty)
        #expect(try await phone.sync().sent == 0)
        clock.advance(86_400)
        #expect(try await phone.sync().sent == 2)
        store.data.accounts = [bank]
        try await phone.sync()
        #expect(server.alive(.accounts).count == 1)
    }

    @Test func announcesRecurringMovements() async throws {
        let rule = RecurringRule(amount: cop(40_000), kind: .expense, merchant: "Internet", categoryID: DefaultCategories.utilitiesID, frequency: .monthly, start: bogota(2026, 10, 31), lastCreated: bogota(2026, 11, 30))
        var other = rule
        other.id = UUID()
        other.listID = ListID(rawValue: "empresa")
        store.data.recurring = [rule, other]
        try await phone.connect()
        #expect(server.alive(.recurring).count == 1)
        #expect(server[.recurring, rule.id.remote]?["next"] == .array([.string("2026-12-31"), .string("2027-01-31")]))
        #expect(server[.recurring, rule.id.remote]?["kind"] == .string("gasto") && server[.recurring, rule.id.remote]?["description"] == .string("Internet"))
        store.data.recurring = []
        try await phone.sync()
        #expect(server.alive(.recurring).isEmpty)
    }

    // MARK: Trouble

    @Test func nothingIsDeletedWhenTheStoreCannotBeRead() async throws {
        store.add(tx(1, on: clock.now))
        try await phone.connect()
        store.failsToRead = true
        await #expect(throws: MemoryStore.Unreadable.self) { try await phone.sync() }
        #expect(server.alive(.expenses).count == 1)
    }

    @Test func manyMovementsInBatchesAndPages() async throws {
        for day in 0..<1230 { store.add(tx(Int64(day + 1), on: bogota(2026, 12, 22).addingTimeInterval(-3600 * Double(day)))) }
        server.pageSize = 100
        try await phone.connect()
        #expect(server.alive(.expenses).count == 1230 && server.requests.allSatisfy { $0.changes.count <= 500 && $0.app == "lucas" })
        #expect(try await phone.sync() == .init())

        // A new iPhone brings everything.
        let other = Phone(server, clock)
        try await other.connect()
        #expect(other.store.visible.map(\.amount) == store.visible.map(\.amount) && other.store.visible.map(\.categoryID) == store.visible.map(\.categoryID))
        #expect(try await other.sync().sent == 0)
        #expect(try await phone.sync().sent == 0)
    }

    @Test func smallerBatchesWhenTheServerSaysTooLarge() async throws {
        for day in 1...60 { store.add(tx(Int64(day), on: bogota(2026, 12, 1))) }
        server.maxChanges = 20
        try await phone.connect()
        #expect(server.alive(.expenses).count == 60)
    }

    @Test func aRejectedRecordDoesNotStopTheRest() async throws {
        let bad = tx(1, on: clock.now), good = tx(2, on: clock.now), future = tx(3, on: clock.now)
        for t in [bad, good, future] { store.add(t) }
        server.rejects = [Link.key("expenses", bad.id.remote): "invalid_data", Link.key("expenses", future.id.remote): "hlc_in_future"]
        try await phone.connect()
        let result = try await phone.sync()
        #expect(result.rejected == 1 && result.fromFuture == 1 && server.alive(.expenses).count == 1)
        server.rejects = [:]
        try await phone.sync()
        #expect(server.alive(.expenses).count == 3)
    }

    @Test func cutInTheMiddle() async throws {
        for day in 0..<700 { store.add(tx(Int64(day + 1), on: bogota(2026, 12, 22).addingTimeInterval(-3600 * Double(day)))) }
        // The second batch fails.
        server.onRequest = { [server] in server.error = LinkError(status: 0, code: "network") }
        let first = try await phone.review()
        server.error = nil
        try store.commit(first.outcome(.init(), snapshot: try await store.snapshot(), now: clock.now, device: "lucas001"))
        await #expect(throws: LinkError.self) { try await phone.sync() }
        server.onRequest = nil
        server.error = nil
        try await phone.sync()
        #expect(server.alive(.expenses).count == 700 && store.visible.count == 700)
        #expect(try await phone.sync().sent == 0)
    }
}
