import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import PulsoCore
import Testing
@testable import BitacoraLink

/// The HTTP side of the fake server: one account, tokens that can be made to expire.
@MainActor
final class FakeAPI {
    let server = FakeServer()
    var validToken = "a1", refreshToken = "r1"
    var isOffline = false, refuses = false
    private(set) var paths: [String] = []
    private(set) var loginBody: [String: String] = [:]
    var userID = "u"

    func answer(_ request: URLRequest) throws -> (status: Int, body: Data) {
        if isOffline { throw URLError(.notConnectedToInternet) }
        let path = request.url!.path.replacingOccurrences(of: "/v1/", with: "")
        paths.append(path)
        let body = request.httpBody ?? Data()
        func auth() throws -> (Int, Data) {
            (200, try JSONEncoder().encode(AuthResponse(accessToken: validToken, refreshToken: refreshToken, expiresIn: 900, user: LinkUser(id: userID, email: "a@b.co"))))
        }
        func problem(_ status: Int, _ code: String) -> (Int, Data) { (status, Data(#"{"code":"\#(code)"}"#.utf8)) }
        switch path {
        case "auth/login":
            loginBody = try JSONDecoder().decode([String: String].self, from: body)
            return loginBody["password"] == "correcta" ? try auth() : problem(401, "invalid_credentials")
        case "auth/refresh":
            let sent = try JSONDecoder().decode([String: String].self, from: body)["refreshToken"]
            guard !refuses, sent == refreshToken else { return problem(401, "refresh_reused") }
            refreshToken += "+"
            return try auth()
        case "auth/logout": return (204, Data())
        case "sync":
            guard request.value(forHTTPHeaderField: "Authorization") == "Bearer \(validToken)" else { return problem(401, "unauthorized") }
            do {
                return (200, try JSONEncoder().encode(try server.sync(try JSONDecoder().decode(SyncRequest.self, from: body))))
            } catch let error as LinkError { return problem(error.status, error.code) }
        default: return problem(404, "not_found")
        }
    }
}

@MainActor
struct LinkServiceTests {
    let fake = FakeAPI()
    let secrets = MemorySecrets()
    let store = MemoryStore()
    let service: LinkService

    init() { service = Self.make(fake, secrets, store) }

    static func make(_ fake: FakeAPI, _ secrets: MemorySecrets, _ store: MemoryStore) -> LinkService {
        let api = LinkAPI(baseURL: URL(string: "https://x.test/v1")!) { try await fake.answer($0) }
        let service = LinkService(api: api, secrets: secrets, timing: .init(afterSaving: .milliseconds(20), period: .seconds(60)))
        service.store = store
        return service
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(condition())
    }

    @Test func nothingIsSentWithoutAnAccountOrWithoutConfirming() async throws {
        store.add(tx(1, on: .now))
        service.start()
        service.appDidSave()
        await service.syncNow()
        #expect(service.status == .signedOut && fake.paths.isEmpty)

        await #expect(throws: LinkError(status: 401, code: "invalid_credentials")) { try await service.signIn(email: "a@b.co", password: "mala") }
        #expect(service.status == .signedOut && secrets.data == nil)

        let first = try #require(try await service.signIn(email: " A@b.co ", password: "correcta"))
        #expect(service.status == .unconfirmed && service.email == "a@b.co" && first.sending == 1)
        #expect(fake.loginBody["app"] == "lucas" && fake.loginBody["email"] == "a@b.co")
        service.start()
        service.appDidSave()
        await service.syncNow()
        #expect(fake.server.rows.isEmpty && store.linkState == nil)

        try await service.confirm(first, .init())
        #expect(service.status == .idle && service.lastSyncAt != nil && fake.server.alive(.expenses).count == 1)
    }

    @Test func syncsByItselfAfterSaving() async throws {
        let first = try #require(try await service.signIn(email: "a@b.co", password: "correcta"))
        try await service.confirm(first, .init())
        store.add(tx(1, on: .now))
        service.appDidSave()
        try await wait { fake.server.alive(.expenses).count == 1 }

        // Not while something is being written.
        var isWriting = true
        service.isBusy = { isWriting }
        fake.server.write(.expenses, "nuevo", at: .now, bitacoraExpense(5, on: "2026-12-01"))
        await service.syncNow()
        #expect(store.visible.count == 1)
        isWriting = false
        await service.syncNow()
        #expect(store.visible.count == 2)
    }

    @Test func renewsTheTokenAndNoticesAClosedSession() async throws {
        let first = try #require(try await service.signIn(email: "a@b.co", password: "correcta"))
        try await service.confirm(first, .init())
        fake.validToken = "a2"
        await service.syncNow()
        #expect(service.status == .idle && fake.paths.count { $0 == "auth/refresh" } == 1)
        // Another launch reads the renewed one.
        let again = Self.make(fake, secrets, store)
        again.start()
        try await wait { again.status == .idle }

        fake.validToken = "a3"
        fake.refuses = true
        await service.syncNow()
        #expect(service.status == .expired && store.linkState != nil)
        fake.refuses = false
        // The same account goes on without reviewing again.
        #expect(try await service.signIn(email: "a@b.co", password: "correcta") == nil)
        await service.syncNow()
        #expect(service.status == .idle)
    }

    @Test func offlineAndBack() async throws {
        let first = try #require(try await service.signIn(email: "a@b.co", password: "correcta"))
        try await service.confirm(first, .init())
        fake.isOffline = true
        store.add(tx(1, on: .now))
        await service.syncNow()
        #expect(service.status == .offline && store.visible.count == 1)
        fake.isOffline = false
        service.networkChanged(true)
        try await wait { service.status == .idle }
        #expect(fake.server.alive(.expenses).count == 1)
    }

    @Test func signingOutKeepsEverything() async throws {
        store.add(tx(1, on: .now))
        let first = try #require(try await service.signIn(email: "a@b.co", password: "correcta"))
        try await service.confirm(first, .init())
        await service.signOut()
        #expect(service.status == .signedOut && service.email == nil && secrets.data == nil && fake.paths.last == "auth/logout")
        #expect(store.visible.count == 1 && fake.server.alive(.expenses).count == 1)
        // What changes meanwhile goes up when coming back.
        store.add(tx(2, on: .now))
        #expect(try await service.signIn(email: "a@b.co", password: "correcta") == nil)
        await service.syncNow()
        #expect(fake.server.alive(.expenses).count == 2)
        // Another account is another first connection.
        await service.signOut()
        fake.userID = "otro"
        #expect(try await service.signIn(email: "c@d.co", password: "correcta") != nil)
        #expect(service.status == .unconfirmed)
    }

    @Test func texts() {
        let now = Date.now
        #expect(LinkTexts.status(.idle, lastSyncAt: now, now: now) == "Sincronizado hace un momento")
        for (minutes, text) in [(3.0, "hace 3 min"), (130, "hace 2 h"), (1800, "ayer"), (4800, "hace 3 días")] {
            #expect(LinkTexts.ago(now.addingTimeInterval(-60 * minutes), now: now) == text)
        }
        #expect(LinkTexts.error(LinkError(status: 401, code: "invalid_credentials")).contains("contraseña"))
    }
}

/// Against a real server: `BITACORA_TEST_API=http://localhost:8089/v1 swift test`. Creates a throwaway account.
@MainActor
struct RealServerTests {
    nonisolated static let address = ProcessInfo.processInfo.environment["BITACORA_TEST_API"]

    private struct Me: Decodable { var email: String }

    private func call(_ path: String, _ method: String = "POST", _ body: some Encodable & Sendable, token: String? = nil) async throws -> (Int, Data) {
        var request = URLRequest(url: URL(string: Self.address!)!.appending(path: path))
        request.httpMethod = method
        if method != "GET" { request.httpBody = try JSONEncoder().encode(body) }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        return ((response as! HTTPURLResponse).statusCode, data)
    }

    private func bitacora(_ token: String, _ changes: [SyncChange], cursor: String? = nil) async throws -> SyncResponse {
        let (status, data) = try await call("sync", "POST", SyncRequest(app: "bitacora", cursor: cursor, changes: changes), token: token)
        #expect(status == 200)
        return try JSONDecoder().decode(SyncResponse.self, from: data)
    }

    @Test(.enabled(if: address != nil)) func bothAppsSeeTheSame() async throws {
        let email = "prueba-\(UUID().uuidString.prefix(8).lowercased())@example.com", password = UUID().uuidString
        let (status, data) = try await call("auth/register", "POST", ["email": email, "password": password, "device": "Prueba"])
        #expect(status == 201)
        let account = try JSONDecoder().decode(AuthResponse.self, from: data)
        func change(_ table: String, _ id: String, _ data: JSONValue.Object, _ date: Date = .now) -> SyncChange {
            SyncChange(table: table, id: id, hlc: HLC(milliseconds: Int(date.timeIntervalSince1970 * 1000), device: "bitacora").text, deleted: false, data: .object(data))
        }
        let day = LinkDates.day(.now)
        _ = try await bitacora(account.accessToken, [
            change("letters", "carta", ["to": .string("secreto")]), change("diary", "d", ["text": .string("secreto")]),
            change("categories", "c1", ["name": .string("Transporte"), "budget": .number(7), "tone": .string("gris"), "createdAt": .number(1)]),
            change("expenses", "bus", bitacoraExpense(3000, on: day, "Bus", category: "c1")),
            change("expenses", "almuerzo", bitacoraExpense(25_000, on: day, "Almuerzo")),
        ])

        // Lucas, with more history than fits in one request.
        let store = MemoryStore()
        for hour in 0..<700 { store.add(tx(Int64(hour + 1), hour % 9 == 0 ? .income : .expense, on: Date.now.addingTimeInterval(-3600 * Double(hour + 48)), "n\(hour)")) }
        store.add(tx(25_000, on: .now, nil, category: DefaultCategories.restaurantsID))
        let service = LinkService(api: LinkAPI(baseURL: URL(string: Self.address!)!), secrets: MemorySecrets())
        service.store = store
        let first = try #require(try await service.signIn(email: email, password: password))
        #expect(first.sending == 700 && first.receiving == 1)
        #expect(first.duplicates.map(\.title) == ["Almuerzo"])
        #expect(first.sharedCategories == ["Transporte"])
        try await service.confirm(first, .init())
        #expect(service.status == .idle && store.visible.count == 702)

        // The server gives Lucas nothing else.
        let token = try #require(service.session.current?.accessToken)
        #expect(try await call("sync", "POST", SyncRequest(app: "bitacora", changes: []), token: token).0 == 403)
        #expect(try await call("auth/password", "POST", ["currentPassword": password, "newPassword": "otra-clave-larga"], token: token).0 == 403)
        #expect(store.data.links.allSatisfy { LinkTable.allCases.contains($0.table) })

        // Bitácora sees it all, and its own things are still there.
        var all: [String: SyncChange] = [:], cursor: String?
        repeat {
            let page = try await bitacora(account.accessToken, [], cursor: cursor)
            for change in page.changes { all[Link.key(change.table, change.id)] = change }
            cursor = page.cursor
            if !page.hasMore { break }
        } while true
        let movements = all.values.filter { ["expenses", "incomes"].contains($0.table) && !$0.deleted }
        #expect(movements.count == 702)
        #expect(all["letters|carta"] != nil && all["diary|d"] != nil)
        #expect(all["categories|c1"]?.data?.object?["emoji"] == .string("🚗") && all["categories|c1"]?.data?.object?["budget"] == .number(7))
        #expect(all["expenses|almuerzo"]?.data?.object?["categoryId"] == .string("default.restaurantes"))

        // And both ways from then on.
        var bus = try #require(all["expenses|bus"]?.data?.object)
        bus["amount"] = .number(3200)
        _ = try await bitacora(account.accessToken, [change("expenses", "bus", bus)])
        await service.syncNow()
        let changed = try #require(store.visible.first { $0.merchant == "Bus" })
        #expect(changed.amount == cop(3200) && changed.categoryID == DefaultCategories.transportID)
        await service.signOut()
    }
}
