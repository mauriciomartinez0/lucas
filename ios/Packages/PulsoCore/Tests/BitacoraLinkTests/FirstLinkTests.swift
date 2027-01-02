import Foundation
import PulsoCore
import Testing
@testable import BitacoraLink

@MainActor
struct FirstLinkTests {
    let server = FakeServer()
    let clock = TestClock(bogota(2026, 12, 22, 15))
    let phone: Phone
    var store: MemoryStore { phone.store }

    /// What Bitácora has before the connection: its own categories and a few expenses.
    init() {
        phone = Phone(server, clock)
        let before = bogota(2026, 12, 15)
        for (index, name) in ["Comida", "Transporte", "Casa", "Salidas", "Salud", "Otros"].enumerated() {
            server.write(.categories, "c\(index)", at: before, [
                "name": .string(name), "budget": .number(Double(index) * 100), "tone": .string("gris"), "createdAt": .number(Double(index)),
            ])
        }
    }

    @Test func joinsCategoriesByNameAndKeepsBothSides() async throws {
        server.write(.expenses, "bus", at: bogota(2026, 12, 16), bitacoraExpense(3000, on: "2026-12-16", "Bus", category: "c1"))
        server.write(.expenses, "pan", at: bogota(2026, 12, 16), bitacoraExpense(4000, on: "2026-12-16", "Pan", category: "c0"))
        let first = try await phone.connect()
        #expect(first.sharedCategories == ["Transporte", "Salud", "Otros"])
        #expect(first.looseCategories.map(\.name) == ["Comida", "Casa", "Salidas"] && first.looseCategories.map(\.uses) == [1, 0, 0])
        #expect(!first.freeCategories.contains { $0.id == DefaultCategories.transportID } && first.freeCategories.count == 8)
        #expect(first.receiving == 2 && first.sending == 0 && first.duplicates.isEmpty)

        // One Transporte, with the emoji of Lucas and the budget of Bitácora.
        #expect(server.alive(.categories).filter { $0["name"] == .string("Transporte") }.count == 1)
        #expect(server[.categories, "c1"]?["emoji"] == .string("🚗") && server[.categories, "c1"]?["budget"] == .number(100) && server[.categories, "c1"]?["lucasId"] == .string("default.transporte"))
        #expect(server.alive(.categories).count == 6 + 8)
        #expect(store.visible.first { $0.merchant == "Bus" }?.categoryID == DefaultCategories.transportID)
        // Comida comes because it is used; the other two are there, hidden only here.
        #expect(store.category("c0")?.isHidden == false && store.category("c2")?.isHidden == true && server[.categories, "c2"]?["hidden"] == nil)
        store.add(tx(1, on: clock.now, category: DefaultCategories.transportID))
        try await phone.sync()
        #expect(server.alive(.expenses).last?["categoryId"] == .string("c1"))
        #expect(try await phone.sync().sent == 0)
    }

    @Test func aLooseCategoryCanBeJoined() async throws {
        server.write(.expenses, "luz", at: bogota(2026, 12, 16), bitacoraExpense(4000, on: "2026-12-16", "Bombillo", category: "c2"))
        try await phone.connect { _ in
            var choices = FirstLink.Choices()
            choices.joined = ["c2": DefaultCategories.homeID]
            return choices
        }
        #expect(server[.categories, "c2"]?["name"] == .string("Hogar") && server[.categories, "default.hogar"] == nil)
        #expect(store.category("c2") == nil && store.visible.first?.categoryID == DefaultCategories.homeID)
    }

    @Test func findsWhatIsWrittenInBoth() async throws {
        let lunch = tx(25_000, on: bogota(2026, 12, 16, 13), nil, category: DefaultCategories.restaurantsID)
        let twin = tx(25_000, on: bogota(2026, 12, 16, 20), "Cena")
        let salary = tx(900_000, .income, on: bogota(2026, 12, 16), "Salario")
        for t in [lunch, twin, salary, tx(25_000, on: bogota(2026, 12, 17)), tx(25_000, on: bogota(2026, 12, 16), list: ListID(rawValue: "x"))] { store.add(t) }
        server.write(.expenses, "almuerzo", at: bogota(2026, 12, 18), bitacoraExpense(25_000, on: "2026-12-16", "Almuerzo", category: "c0", kind: "compra"))
        server.write(.expenses, "sueldo", at: bogota(2026, 12, 18), bitacoraExpense(900_000, on: "2026-12-16", "Regalo"))
        server.write(.expenses, "pendiente", at: bogota(2026, 12, 18), bitacoraExpense(25_000, on: "2026-12-17", "Luz", pending: true))

        let first = try await phone.review()
        // One to one, never with income, another list or something unpaid.
        #expect(first.duplicates.map(\.movement.id) == [lunch.id] && first.duplicates[0].title == "Almuerzo" && first.duplicates[0].categoryName == "Comida")
        #expect(first.sending == 3 && first.receiving == 1)

        try await phone.connect()
        #expect(store.visible.count == 6 && server.alive(.expenses).count == 5 && server[.expenses, lunch.id.remote] == nil)
        // The name was only there; the time and the category, here. Its kind stays.
        #expect(store[lunch.id]?.merchant == "Almuerzo" && store[lunch.id]?.date == bogota(2026, 12, 16, 13))
        let joined = try #require(server[.expenses, "almuerzo"])
        #expect(joined["at"] == .string("2026-12-16T18:00:00.000Z") && joined["categoryId"] == .string("default.restaurantes") && joined["kind"] == .string("compra") && joined["origin"] == .string("lucas"))
        // From now on they are one.
        store.delete(lunch.id, at: clock.now)
        try await phone.sync()
        #expect(server[.expenses, "almuerzo"] == nil)
    }

    @Test func theUserCanSayTheyAreDifferent() async throws {
        store.add(tx(25_000, on: bogota(2026, 12, 16), "Almuerzo"))
        server.write(.expenses, "otro", at: bogota(2026, 12, 18), bitacoraExpense(25_000, on: "2026-12-16", "Almuerzo"))
        try await phone.connect { first in
            var choices = FirstLink.Choices()
            choices.different = Set(first.duplicates.map(\.id))
            return choices
        }
        #expect(store.visible.count == 2 && server.alive(.expenses).count == 2)
    }

    @Test func theClosestTitleWins() async throws {
        let first = tx(5000, on: bogota(2026, 12, 16, 12), "Bus"), second = tx(5000, on: bogota(2026, 12, 16, 20), "Café Juan")
        store.add(first)
        store.add(second)
        server.write(.expenses, "cafe", at: bogota(2026, 12, 18), bitacoraExpense(5000, on: "2026-12-16", "cafe juan"))
        #expect(try await phone.review().duplicates.map(\.movement.id) == [second.id])
    }

    @Test func reviewingSendsAndStoresNothing() async throws {
        store.add(tx(1, on: clock.now))
        _ = try await phone.review()
        #expect(server.requests.allSatisfy { $0.changes.isEmpty } && store.linkState == nil && store.commits == 0)
    }

    @Test func connectingAgainAfterReinstalling() async throws {
        let bank = Account(id: .init(rawValue: "b"), name: "Banco", emoji: "🏦", knownBalance: cop(100), balanceDate: bogota(2026, 12, 1), sortOrder: 0)
        store.data.accounts = [bank]
        let kept = tx(1000, on: bogota(2026, 12, 20), "Éxito"), gone = tx(2000, on: bogota(2026, 12, 21))
        store.add(kept)
        store.add(gone)
        try await phone.connect()
        server.write(.expenses, kept.id.remote, at: clock.now, ["amount": .number(1500)])
        server.delete(.expenses, gone.id.remote, at: clock.now)

        // The app was deleted, and its backup imported before connecting.
        let new = Phone(server, clock)
        new.store.add(kept)
        new.store.add(gone)
        let first = try await new.connect()
        #expect(first.duplicates.isEmpty && first.sending == 0 && first.receiving == 0)
        #expect(new.store.visible.map(\.amount) == [cop(1500)] && server.alive(.expenses).count == 1)
        // An account that was not brought back does not stay in Bitácora with an old balance.
        #expect(server.alive(.accounts).isEmpty)
        #expect(try await new.sync().sent == 0)
    }
}
