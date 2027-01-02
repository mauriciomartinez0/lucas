import Foundation
import PulsoCore

/// The rules of the sync, without network or storage: what to send, and what to do with what arrives.
enum LinkSync {
    struct Outgoing: Sendable {
        var change: SyncChange
        /// The link once the server has the change.
        var link: Link
    }

    // MARK: Sending

    /// What changed here since the last time, compared with the links.
    static func outgoing(from snapshot: LinkSnapshot, device: String, now: Date) -> [Outgoing] {
        let index = LinkIndex(snapshot.links)
        var result: [Outgoing] = []
        var alive: Set<String> = []
        for export in exports(snapshot, index: index, now: now) {
            let link = index[export.table, local: export.localID]
            let remoteID = link?.remoteID ?? export.localID
            alive.insert(Link.key(export.table.rawValue, remoteID))
            if let link, !link.isDeleted, link.base == export.tracked { continue }

            var data = link.map { export.initial.merging($0.data) { $1 } } ?? export.initial
            data = applying(export.tracked, over: link?.isDeleted == true ? nil : link?.base, to: data)
            data.merge(export.stamps) { $1 }
            let hlc = HLC.after(link?.hlc, at: min(export.changedAt, now), device: device)
            result.append(Outgoing(
                change: SyncChange(table: export.table.rawValue, id: remoteID, hlc: hlc, deleted: false, data: .object(data)),
                link: Link(table: export.table, remoteID: remoteID, localID: export.localID, hlc: hlc, data: data, base: export.tracked)
            ))
        }

        let movements = Dictionary(snapshot.movements.map { ($0.value.id.uuidString.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        for var link in snapshot.links where !link.isDeleted && link.localID != nil && !alive.contains(link.key) {
            // Deleted, or moved to a list that is not shared. An erased record no longer says when.
            let movement = link.table == .expenses || link.table == .incomes ? movements[link.localID!] : nil
            link.hlc = HLC.after(link.hlc, at: min(movement?.deletedAt ?? movement?.value.updatedAt ?? now, now), device: device)
            link.isDeleted = true
            link.base = nil
            result.append(Outgoing(
                change: SyncChange(table: link.table.rawValue, id: link.remoteID, hlc: link.hlc, deleted: true, data: nil), link: link
            ))
        }
        return result
    }

    /// Categories first: what refers to them comes after.
    private static func exports(_ s: LinkSnapshot, index: LinkIndex, now: Date) -> [LinkExport] {
        let shared = s.movements.filter(LinkMapping.isShared).map(\.value)
        let rules = s.recurring.filter { $0.listID == .personal }
        let used = Set(shared.map(\.categoryID)).union(rules.map(\.categoryID))
        let categories = s.categories.filter { category in
            let id = category.value.id
            // A hidden one that nobody uses stays out, also if Bitácora deleted it.
            return !category.value.isHidden || used.contains(id) || index[.categories, local: id.rawValue]?.isDeleted == false
        }
        let balances = AccountLedger.balances(
            of: s.accounts, transactions: s.movements.lazy.filter { $0.deletedAt == nil }.map(\.value), transfers: s.transfers
        )
        return categories.map { LinkMapping.export($0.value, updatedAt: $0.updatedAt) }
            + balances.map { LinkMapping.export($0, now: now) }
            + rules.map { LinkMapping.export($0, now: now, index: index) }
            + shared.map { LinkMapping.export($0, index: index) }
    }

    /// `data` with the fields of `tracked` that differ from `base`. The others keep the value they had there, which
    /// may say more than this app understands.
    static func applying(_ tracked: JSONValue.Object, over base: JSONValue.Object?, to data: JSONValue.Object) -> JSONValue.Object {
        var data = data
        for (field, value) in tracked where base?[field] != value { data[field] = value }
        for field in (base ?? [:]).keys where tracked[field] == nil { data[field] = nil }
        return data
    }

    // MARK: Receiving

    /// The IDs of the movements that `changes` may touch.
    static func movementIDs(_ changes: [SyncChange]) -> Set<UUID> {
        Set(changes.filter { $0.table == LinkTable.expenses.rawValue || $0.table == LinkTable.incomes.rawValue }.map { LinkMapping.movementID($0.id) })
    }

    /// Adds to `outcome` what `changes` do to the app. The last change to a record wins; if it was made here, it is
    /// sent next, on top of what arrived.
    ///
    /// - Returns: whether something has to be sent because of it.
    static func receive(_ changes: [SyncChange], snapshot: LinkSnapshot, into outcome: inout LinkOutcome, now: Date) -> Bool {
        var receiver = Receiver(snapshot: snapshot, outcome: outcome, now: now)
        // Categories first, so that movements find theirs.
        for change in changes where change.table == LinkTable.categories.rawValue { receiver.receive(change) }
        for change in changes where change.table != LinkTable.categories.rawValue { receiver.receive(change) }
        outcome = receiver.outcome
        return receiver.needsSending
    }

    private struct Receiver {
        var outcome: LinkOutcome
        var needsSending = false
        private let now: Date
        private var index: LinkIndex
        private var movements: [String: LinkSnapshot.Movement]
        private var categories: [String: LinkSnapshot.Category]

        init(snapshot: LinkSnapshot, outcome: LinkOutcome, now: Date) {
            self.outcome = outcome
            self.now = now
            index = LinkIndex(snapshot.links)
            // What was just sent, or decided in the first connection, is not stored yet.
            for link in outcome.links.values { index.set(link) }
            movements = Dictionary(snapshot.movements.map { ($0.value.id.uuidString.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
            for (id, value) in outcome.movements { movements[id.uuidString.lowercased()] = .init(value) }
            categories = Dictionary(snapshot.categories.map { ($0.value.id.rawValue, $0) }, uniquingKeysWith: { first, _ in first })
            for (id, value) in outcome.categories {
                categories[id.rawValue] = .init(value, updatedAt: categories[id.rawValue]?.updatedAt ?? now)
            }
        }

        mutating func receive(_ change: SyncChange) {
            guard let table = LinkTable(rawValue: change.table), let mark = HLC(change.hlc) else { return }
            let link = index[table, remote: change.id]
            guard link == nil || change.hlc > link!.hlc else { return }
            switch table {
            case .expenses, .incomes: movement(change, table: table, link: link, changedAt: mark.date)
            case .categories: category(change, link: link)
            case .accounts, .recurring:
                // Only this app writes them: nothing to do here but remember the version.
                set(Link(
                    table: table, remoteID: change.id, localID: link?.localID, hlc: change.hlc, isDeleted: change.deleted,
                    data: change.data?.object ?? link?.data ?? [:], base: change.deleted ? nil : link?.base
                ))
            }
        }

        private mutating func set(_ link: Link) {
            index.set(link)
            outcome.links[link.key] = link
        }

        /// The mark that a change made here at `date` would have.
        private func mark(_ link: Link?, _ date: Date) -> String {
            HLC.after(link?.hlc, at: min(date, now), device: outcome.state.device)
        }

        // MARK: Movements

        private mutating func movement(_ change: SyncChange, table: LinkTable, link: Link?, changedAt: Date) {
            let id = link?.localID.flatMap { UUID(uuidString: $0) } ?? LinkMapping.movementID(change.id)
            let localID = id.uuidString.lowercased()
            let local = movements[localID]
            let shared = local.flatMap { LinkMapping.isShared($0) && LinkMapping.table($0.value.kind) == table ? $0.value : nil }
            let data = change.data?.object ?? [:]
            var new = Link(table: table, remoteID: change.id, localID: localID, hlc: change.hlc, isDeleted: change.deleted, data: data)

            func imported(_ data: JSONValue.Object) -> Transaction? {
                LinkMapping.movement(data, table: table, id: id, onto: shared ?? local?.value, changedAt: changedAt, index: index)
            }
            func tracked(_ t: Transaction) -> JSONValue.Object { LinkMapping.export(t, index: index).tracked }

            if change.deleted {
                new.data = link?.data ?? [:]
                if let shared {
                    let isEdited = link?.base != tracked(shared)
                    if isEdited, mark(link, shared.updatedAt) > change.hlc { needsSending = true } else { delete(id) }
                }
                return set(new)
            }

            if let shared {
                guard let incoming = imported(data) else {
                    // Marked as not paid yet in Bitácora: it is no longer a movement.
                    new.localID = nil
                    delete(id)
                    return set(new)
                }
                new.base = tracked(incoming)
                let mine = tracked(shared)
                if link?.base != mine, mark(link, shared.updatedAt) > change.hlc {
                    // Changed here afterwards: only those fields stay, over the ones that arrived.
                    needsSending = true
                    if var merged = imported(applying(mine, over: link?.base ?? [:], to: data)) {
                        merged.updatedAt = shared.updatedAt
                        store(merged)
                    }
                } else {
                    store(incoming)
                }
                return set(new)
            }

            if let local, local.deletedAt == nil {
                // In a list that is not shared, or changed from expense to income: it stays out.
                new.base = link?.base
                needsSending = true
                return set(new)
            }
            if let link, !link.isDeleted, link.localID != nil, mark(link, local?.deletedAt ?? now) > change.hlc {
                // Deleted here afterwards.
                new.base = link.base
                needsSending = true
                return set(new)
            }
            if let incoming = imported(data) {
                new.base = tracked(incoming)
                store(incoming)
            } else {
                new.localID = nil
            }
            set(new)
        }

        private mutating func store(_ t: Transaction) {
            outcome.movements[t.id] = t
            outcome.deletedMovements.remove(t.id)
            movements[t.id.uuidString.lowercased()] = .init(t)
        }

        private mutating func delete(_ id: UUID) {
            outcome.movements[id] = nil
            outcome.deletedMovements.insert(id)
            let now = now
            movements[id.uuidString.lowercased()]?.deletedAt = now
        }

        // MARK: Categories

        private mutating func category(_ change: SyncChange, link: Link?) {
            let id = CategoryID(rawValue: link?.localID ?? change.id)
            let local = categories[id.rawValue]
            let data = change.data?.object ?? [:]
            var new = Link(table: .categories, remoteID: change.id, localID: id.rawValue, hlc: change.hlc, isDeleted: change.deleted, data: data)
            func tracked(_ c: SpendingCategory) -> JSONValue.Object { LinkMapping.export(c, updatedAt: now).tracked }
            let isNewerHere = local.map { link?.base != tracked($0.value) && mark(link, $0.updatedAt) > change.hlc } ?? false

            if change.deleted {
                new.data = link?.data ?? [:]
                if var value = local?.value {
                    // Hidden, not deleted: other lists may use it, and the app always has the default ones.
                    if isNewerHere { needsSending = true } else if !value.isHidden {
                        value.isHidden = true
                        store(value)
                    }
                }
                return set(new)
            }
            let nextOrder = (categories.values.map(\.value.sortOrder).max() ?? -1) + 1
            guard let incoming = LinkMapping.category(data, id: id, onto: local?.value, nextOrder: nextOrder) else {
                new.base = link?.base
                return set(new)
            }
            new.base = tracked(incoming)
            if let local, isNewerHere {
                needsSending = true
                let merged = applying(tracked(local.value), over: link?.base ?? [:], to: data)
                if let value = LinkMapping.category(merged, id: id, onto: local.value, nextOrder: nextOrder) { store(value) }
            } else {
                store(incoming)
            }
            set(new)
        }

        private mutating func store(_ value: SpendingCategory) {
            if categories[value.id.rawValue]?.value != value { outcome.categories[value.id] = value }
            categories[value.id.rawValue] = .init(value, updatedAt: now)
        }
    }
}
