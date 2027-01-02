import Foundation
import PulsoCore
@testable import BitacoraLink

func bogota(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .bogota
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

func cop(_ pesos: Int64) -> Money { Money(major: pesos)! }

func tx(
    _ pesos: Int64, _ kind: TransactionKind = .expense, on date: Date, _ merchant: String? = nil,
    category: CategoryID = DefaultCategories.groceriesID, list: ListID = .personal
) -> Transaction {
    Transaction(amount: cop(pesos), kind: kind, date: date, merchant: merchant, categoryID: category, listID: list)
}

/// A clock the test moves.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date
    init(_ value: Date) { self.value = value }
    var now: Date { lock.withLock { value } }
    func advance(_ seconds: TimeInterval = 60) { lock.withLock { value += seconds } }
}

/// The app's store, in memory. Changes are made the way the screens do: only the record and its `updatedAt`.
@MainActor
final class MemoryStore: LinkStore {
    var data = LinkSnapshot(categories: DefaultCategories.all.map { .init($0, updatedAt: bogota(2026, 1, 1)) })
    private(set) var linkState: LinkState?
    var failsToRead = false
    private(set) var commits = 0
    struct Unreadable: Error {}

    func state() throws -> LinkState? { linkState }

    func snapshot() async throws -> LinkSnapshot {
        if failsToRead { throw Unreadable() }
        return data
    }

    func snapshot(links keys: Set<String>, movements ids: Set<UUID>) throws -> LinkSnapshot {
        let links = data.links.filter { keys.contains($0.key) || $0.table == .categories }
        let wanted = ids.union(links.compactMap { $0.localID.flatMap { UUID(uuidString: $0) } })
        // Only what was asked for, to notice a rule that needs more.
        return LinkSnapshot(movements: data.movements.filter { wanted.contains($0.value.id) }, categories: data.categories, links: links)
    }

    func commit(_ outcome: LinkOutcome) throws {
        commits += 1
        for (id, value) in outcome.movements {
            data.movements.removeAll { $0.value.id == id }
            data.movements.append(.init(value))
        }
        for index in data.movements.indices where outcome.deletedMovements.contains(data.movements[index].value.id) {
            data.movements[index].deletedAt = .now
        }
        for (id, value) in outcome.categories {
            data.categories.removeAll { $0.value.id == id }
            data.categories.append(.init(value, updatedAt: .now))
        }
        if outcome.replacesLinks { data.links = [] }
        data.links.removeAll { outcome.links[$0.key] != nil }
        data.links += outcome.links.values
        linkState = outcome.state
    }

    // What the user does.

    var visible: [Transaction] { data.movements.filter { $0.deletedAt == nil }.map(\.value).sorted { $0.date < $1.date } }
    subscript(id: UUID) -> Transaction? { data.movements.first { $0.value.id == id && $0.deletedAt == nil }?.value }

    func add(_ t: Transaction) { data.movements.append(.init(t)) }

    func edit(_ id: UUID, at date: Date, _ change: (inout Transaction) -> Void) {
        let index = data.movements.firstIndex { $0.value.id == id }!
        change(&data.movements[index].value)
        data.movements[index].value.updatedAt = date
    }

    func delete(_ id: UUID, at date: Date) {
        let index = data.movements.firstIndex { $0.value.id == id }!
        data.movements[index].deletedAt = date
        data.movements[index].value.updatedAt = date
    }

    func category(_ id: CategoryID) -> SpendingCategory? { data.categories.first { $0.value.id == id }?.value }

    func edit(_ id: CategoryID, at date: Date, _ change: (inout SpendingCategory) -> Void) {
        let index = data.categories.firstIndex { $0.value.id == id }!
        change(&data.categories[index].value)
        data.categories[index].updatedAt = date
    }
}

/// The server's rules for one account (docs/SYNC.md of Bitácora), and another device that writes in it.
@MainActor
final class FakeServer {
    private(set) var rows: [String: (change: SyncChange, sequence: Int)] = [:]
    private var sequence = 0
    var pageSize = 500
    var maxChanges = 500
    var rejects: [String: String] = [:]
    private(set) var requests: [SyncRequest] = []
    var onRequest: (() -> Void)?
    var error: (any Error)?

    func sync(_ request: SyncRequest) throws -> SyncResponse {
        if let error { throw error }
        requests.append(request)
        if request.changes.count > maxChanges { throw LinkError(status: 413, code: "payload_too_large") }
        var rejected: [RejectedChange] = []
        for change in request.changes {
            if let code = rejects[Link.key(change.table, change.id)] {
                rejected.append(RejectedChange(table: change.table, id: change.id, code: code))
            } else {
                store(change)
            }
        }
        onRequest?()
        let after = request.cursor.flatMap(Int.init) ?? 0
        let missing = rows.values.filter { $0.sequence > after }.sorted { $0.sequence < $1.sequence }
        let page = missing.prefix(pageSize)
        return SyncResponse(
            cursor: String(page.last?.sequence ?? after), hasMore: missing.count > page.count, changes: page.map(\.change), rejected: rejected
        )
    }

    private func store(_ change: SyncChange) {
        let key = Link.key(change.table, change.id)
        guard rows[key] == nil || change.hlc > rows[key]!.change.hlc else { return }
        sequence += 1
        rows[key] = (change, sequence)
    }

    /// What Bitácora does: it keeps the fields it does not know.
    func write(_ table: LinkTable, _ id: String, at date: Date, _ fields: JSONValue.Object) {
        let old = self[table, id] ?? ["id": .string(id)]
        let hlc = HLC(milliseconds: Int(date.timeIntervalSince1970 * 1000), device: "bitacora").text
        store(SyncChange(table: table.rawValue, id: id, hlc: hlc, deleted: false, data: .object(old.merging(fields) { $1 })))
    }

    func delete(_ table: LinkTable, _ id: String, at date: Date) {
        let hlc = HLC(milliseconds: Int(date.timeIntervalSince1970 * 1000), device: "bitacora").text
        store(SyncChange(table: table.rawValue, id: id, hlc: hlc, deleted: true, data: nil))
    }

    /// `nil` if it does not exist or was deleted.
    subscript(table: LinkTable, id: String) -> JSONValue.Object? {
        rows[Link.key(table.rawValue, id)].flatMap { $0.change.deleted ? nil : $0.change.data?.object }
    }

    func alive(_ table: LinkTable) -> [JSONValue.Object] {
        rows.values.filter { $0.change.table == table.rawValue && !$0.change.deleted }.sorted { $0.sequence < $1.sequence }.compactMap { $0.change.data?.object }
    }
}

extension UUID { var remote: String { uuidString.lowercased() } }

/// An expense the way Bitácora writes it.
func bitacoraExpense(
    _ amount: Double, on date: String, _ description: String = "", category: String? = nil, kind: String = "gasto", pending: Bool = false,
    createdAt: Date = bogota(2026, 12, 1)
) -> JSONValue.Object {
    [
        "date": .string(date), "amount": .number(amount), "description": .string(description),
        "categoryId": category.map(JSONValue.string) ?? .null, "kind": .string(kind), "pending": .number(pending ? 1 : 0),
        "createdAt": .number(createdAt.timeIntervalSince1970 * 1000),
    ]
}

@MainActor
struct Phone {
    let store = MemoryStore()
    let server: FakeServer
    let clock: TestClock

    init(_ server: FakeServer, _ clock: TestClock) {
        self.server = server
        self.clock = clock
    }

    func review() async throws -> FirstLink {
        var changes: [SyncChange] = []
        var cursor: String?
        while true {
            let response = try server.sync(SyncRequest(cursor: cursor, changes: []))
            changes += response.changes
            cursor = response.cursor
            if !response.hasMore { break }
        }
        return FirstLink(userID: "u", changes: changes, cursor: cursor, snapshot: try await store.snapshot())
    }

    @discardableResult
    func connect(_ choose: (FirstLink) -> FirstLink.Choices = { _ in .init() }) async throws -> FirstLink {
        let first = try await review()
        try store.commit(first.outcome(choose(first), snapshot: try await store.snapshot(), now: clock.now, device: "lucas001"))
        try await sync()
        return first
    }

    @discardableResult
    func sync() async throws -> LinkEngine.Result {
        clock.advance()
        return try await LinkEngine(store: store) { [server] in try await server.sync($0) }.run { [clock] in clock.now }
    }
}
