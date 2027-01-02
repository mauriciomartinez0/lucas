import BitacoraLink
import Foundation
import PulsoCore
import SwiftData

/// The app's store as the connection with Bitácora sees it.
@MainActor
final class LinkStorage: LinkStore {
    private struct Closed: Error {}
    private static let maxLookup = 600

    private let container: ModelContainer
    /// False once the app uses another store ("Borrar todos los datos"): an answer on its way must not write here.
    private var isOpen = true

    init(_ container: ModelContainer) { self.container = container }

    func close() { isOpen = false }

    func state() throws -> LinkState? {
        guard isOpen else { return nil }
        return try container.mainContext.fetch(FetchDescriptor<LinkStateRecord>()).first.map {
            LinkState(userID: $0.userID, device: $0.device, cursor: $0.cursor, lastSyncAt: $0.lastSyncAt)
        }
    }

    func snapshot() async throws -> LinkSnapshot { try await Self.readAll(container) }

    /// Off the main thread: it goes through the whole history after every save.
    nonisolated private static func readAll(_ container: ModelContainer) async throws -> LinkSnapshot {
        let context = ModelContext(container)
        return LinkSnapshot(
            movements: try context.fetch(FetchDescriptor<TransactionRecord>()).map(\.linked),
            categories: try context.fetch(FetchDescriptor<CategoryRecord>()).map(\.linked),
            accounts: try context.fetch(FetchDescriptor<AccountRecord>()).map(\.value),
            transfers: try context.fetch(FetchDescriptor<TransferRecord>()).map(\.value),
            recurring: try context.fetch(FetchDescriptor<RecurringRecord>()).map(\.value),
            links: try context.fetch(FetchDescriptor<LinkRecord>()).compactMap(\.value)
        )
    }

    func snapshot(links keys: Set<String>, movements ids: Set<UUID>) throws -> LinkSnapshot {
        let context = container.mainContext
        let keys = Array(keys), categories = LinkTable.categories.rawValue
        let links = try context.fetch(FetchDescriptor<LinkRecord>(
            predicate: #Predicate { keys.contains($0.key) || $0.tableRaw == categories }
        )).compactMap(\.value)
        let wanted = Array(ids.union(links.compactMap { $0.localID.flatMap { UUID(uuidString: $0) } }))
        return LinkSnapshot(
            movements: try context.fetch(FetchDescriptor<TransactionRecord>(predicate: #Predicate { wanted.contains($0.id) })).map(\.linked),
            categories: try context.fetch(FetchDescriptor<CategoryRecord>()).map(\.linked),
            links: links
        )
    }

    func commit(_ outcome: LinkOutcome) throws {
        guard isOpen else { throw Closed() }
        let context = container.mainContext
        do {
            try store(outcome, in: context)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    private func store(_ outcome: LinkOutcome, in context: ModelContext) throws {
        let now = Date.now
        let ids = Array(Set(outcome.movements.keys).union(outcome.deletedMovements))
        var found: Set<UUID> = []
        // The first connection can bring thousands: then it is better to read them all than to ask for each one.
        let touched = ids.count > Self.maxLookup
            ? FetchDescriptor<TransactionRecord>() : FetchDescriptor<TransactionRecord>(predicate: #Predicate { ids.contains($0.id) })
        for record in try context.fetch(touched) {
            found.insert(record.id)
            if let movement = outcome.movements[record.id] {
                record.apply(movement, now: movement.updatedAt)
                record.externalID = movement.externalID
                record.deletedAt = nil
            } else if outcome.deletedMovements.contains(record.id) {
                record.deletedAt = now
                record.updatedAt = now
            }
        }
        for (id, movement) in outcome.movements where !found.contains(id) { context.insert(TransactionRecord(movement)) }

        if !outcome.categories.isEmpty {
            let records = try context.fetch(FetchDescriptor<CategoryRecord>())
            for (id, category) in outcome.categories {
                if let record = records.first(where: { $0.id == id.rawValue }) {
                    record.name = category.name
                    record.emoji = category.emoji
                    record.colorHex = category.colorHex
                    record.isHidden = category.isHidden
                    record.sortOrder = category.sortOrder
                    record.updatedAt = now
                } else {
                    context.insert(CategoryRecord(category, now: now))
                }
            }
        }

        if outcome.replacesLinks {
            for record in try context.fetch(FetchDescriptor<LinkRecord>()) where outcome.links[record.key] == nil { context.delete(record) }
        }
        let keys = Array(outcome.links.keys)
        var known: Set<String> = []
        let linked = keys.count > Self.maxLookup
            ? FetchDescriptor<LinkRecord>() : FetchDescriptor<LinkRecord>(predicate: #Predicate { keys.contains($0.key) })
        for record in try context.fetch(linked) {
            known.insert(record.key)
            if let link = outcome.links[record.key] { try record.apply(link) }
        }
        for (key, link) in outcome.links where !known.contains(key) { context.insert(try LinkRecord(link)) }

        let states = try context.fetch(FetchDescriptor<LinkStateRecord>())
        for record in states where record.userID != outcome.state.userID { context.delete(record) }
        let state = states.first { $0.userID == outcome.state.userID } ?? {
            let record = LinkStateRecord(userID: outcome.state.userID, device: outcome.state.device)
            context.insert(record)
            return record
        }()
        state.device = outcome.state.device
        state.cursor = outcome.state.cursor
        state.lastSyncAt = outcome.state.lastSyncAt
    }
}

private extension TransactionRecord {
    var linked: LinkSnapshot.Movement { .init(value, deletedAt: deletedAt) }
}

private extension CategoryRecord {
    var linked: LinkSnapshot.Category { .init(value, updatedAt: updatedAt) }
}

private extension LinkRecord {
    convenience init(_ link: Link) throws {
        self.init(
            key: link.key, tableRaw: link.table.rawValue, remoteID: link.remoteID, localID: link.localID, hlc: link.hlc, isGone: link.isDeleted,
            content: try JSONEncoder().encode(link.data), base: try link.base.map { try JSONEncoder().encode($0) }
        )
    }

    func apply(_ link: Link) throws {
        localID = link.localID
        hlc = link.hlc
        isGone = link.isDeleted
        content = try JSONEncoder().encode(link.data)
        base = try link.base.map { try JSONEncoder().encode($0) }
    }

    var value: Link? {
        guard let table = LinkTable(rawValue: tableRaw) else { return nil }
        let decoder = JSONDecoder()
        return Link(
            table: table, remoteID: remoteID, localID: localID, hlc: hlc, isDeleted: isGone,
            data: (try? decoder.decode(JSONValue.Object.self, from: content)) ?? [:],
            base: base.flatMap { try? decoder.decode(JSONValue.Object.self, from: $0) }
        )
    }
}
