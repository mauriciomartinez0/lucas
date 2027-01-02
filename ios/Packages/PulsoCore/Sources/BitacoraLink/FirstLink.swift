import Foundation
import PulsoCore

/// The first connection: everything Bitácora has next to everything the app has, before anything is sent or stored.
/// The user reviews it and decides what is the same.
public struct FirstLink: Sendable {
    /// A movement written down in both apps, by amount and day.
    public struct Duplicate: Sendable, Identifiable {
        public var id: String
        public var movement: Transaction
        /// How Bitácora calls it.
        public var title: String?
        public var categoryName: String?
    }

    /// A category of Bitácora that has no namesake here.
    public struct LooseCategory: Sendable, Identifiable {
        public var id: String
        public var name: String
        public var emoji: String?
        /// Movements of Bitácora in it.
        public var uses: Int
    }

    public struct Choices: Sendable {
        /// Duplicates that are two different movements after all.
        public var different: Set<Duplicate.ID> = []
        /// Loose categories that are the same as one of the app.
        public var joined: [LooseCategory.ID: CategoryID] = [:]
        public init() {}
    }

    public let duplicates: [Duplicate]
    /// Names of the categories that both apps have.
    public let sharedCategories: [String]
    public let looseCategories: [LooseCategory]
    /// Categories of the app a loose one can be joined with.
    public let freeCategories: [SpendingCategory]
    /// Movements that only one of the two has, counting every duplicate as the same.
    public let sending: Int
    public let receiving: Int

    private let changes: [SyncChange]
    private let namesakes: [String: CategoryID]
    private let cursor: String?
    private let userID: String

    /// - Parameter changes: everything the account has, from an empty cursor.
    init(userID: String, changes: [SyncChange], cursor: String?, snapshot: LinkSnapshot) {
        self.userID = userID
        self.cursor = cursor
        // Each record once, in its latest version.
        var latest: [String: SyncChange] = [:]
        for change in changes where (latest[Link.key(change.table, change.id)]?.hlc ?? "") < change.hlc {
            latest[Link.key(change.table, change.id)] = change
        }
        let sorted = latest.values.sorted { Link.key($0.table, $0.id) < Link.key($1.table, $1.id) }
        self.changes = sorted
        func alive(_ table: LinkTable) -> [(change: SyncChange, data: JSONValue.Object)] {
            sorted.compactMap { change in
                guard change.table == table.rawValue, !change.deleted, let data = change.data?.object else { return nil }
                return (change, data)
            }
        }

        // Categories: the same one by ID (it came from here), or by name.
        func key(_ name: String) -> String { Dedupe.normalizeMerchant(name) ?? name }
        let remoteCategories = alive(.categories)
        let names = Dictionary(remoteCategories.map { ($0.change.id, $0.data["name"]?.string ?? "") }, uniquingKeysWith: { first, _ in first })
        var free = Dictionary(uniqueKeysWithValues: snapshot.categories.map { ($0.value.id, $0.value) })
        for (change, _) in remoteCategories { free[CategoryID(rawValue: change.id)] = nil }
        var namesakes: [String: CategoryID] = [:]
        for (change, _) in remoteCategories where !snapshot.categories.contains(where: { $0.value.id.rawValue == change.id }) {
            guard let match = CategoryOrdering.sorted(free.values).first(where: { key($0.name) == key(names[change.id]!) }) else { continue }
            namesakes[change.id] = match.id
            free[match.id] = nil
        }
        self.namesakes = namesakes
        sharedCategories = CategoryOrdering.sorted(snapshot.categories.map(\.value).filter { Set(namesakes.values).contains($0.id) }).map(\.name)
        freeCategories = CategoryOrdering.sorted(free.values)

        // Movements: paired one to one; the closest title and time first.
        let shared = snapshot.movements.filter(LinkMapping.isShared).map(\.value)
        let localIDs = Set(snapshot.movements.map(\.value.id))
        let index = LinkIndex([])
        struct Slot: Hashable { let table: LinkTable, day: String, amount: Money }
        var remote: [(change: SyncChange, table: LinkTable, value: Transaction)] = []
        for table in [LinkTable.expenses, .incomes] {
            for (change, data) in alive(table) {
                let id = LinkMapping.movementID(change.id)
                guard let value = LinkMapping.movement(data, table: table, id: id, onto: nil, changedAt: .now, index: index) else { continue }
                remote.append((change, table, value))
            }
        }
        // Also the ones deleted there: they came from here in an earlier connection.
        let knownIDs = LinkSync.movementIDs(sorted)
        let candidates = Dictionary(grouping: shared.filter { !knownIDs.contains($0.id) }) {
            Slot(table: LinkMapping.table($0.kind), day: LinkDates.day($0.date), amount: $0.amount)
        }
        let strangers = remote.filter { !localIDs.contains($0.value.id) }
        var pairs: [(duplicate: Duplicate, isSameTitle: Bool, distance: Double)] = []
        for (change, table, value) in strangers {
            for local in candidates[Slot(table: table, day: LinkDates.day(value.date), amount: value.amount)] ?? [] {
                let title = value.merchant.flatMap(Dedupe.normalizeMerchant)
                pairs.append((
                    Duplicate(
                        id: Link.key(table.rawValue, change.id), movement: local, title: value.merchant,
                        categoryName: change.data?.object?["categoryId"]?.string.flatMap { names[$0] }
                    ),
                    title != nil && title == local.merchant.flatMap(Dedupe.normalizeMerchant),
                    abs(value.date.timeIntervalSince(local.date))
                ))
            }
        }
        pairs.sort {
            ($0.isSameTitle ? 0 : 1, $0.distance, $0.duplicate.id, $0.duplicate.movement.id.uuidString)
                < ($1.isSameTitle ? 0 : 1, $1.distance, $1.duplicate.id, $1.duplicate.movement.id.uuidString)
        }
        var taken: Set<String> = []
        var duplicates: [Duplicate] = []
        for (duplicate, _, _) in pairs where !taken.contains(duplicate.id) && !taken.contains(duplicate.movement.id.uuidString) {
            taken.formUnion([duplicate.id, duplicate.movement.id.uuidString])
            duplicates.append(duplicate)
        }
        self.duplicates = duplicates.sorted { ($0.movement.date, $0.id) > ($1.movement.date, $1.id) }
        sending = shared.count { !knownIDs.contains($0.id) } - duplicates.count
        receiving = strangers.count - duplicates.count

        let uses = Dictionary(grouping: remote.compactMap { $0.change.data?.object?["categoryId"]?.string }, by: { $0 }).mapValues(\.count)
        looseCategories = remoteCategories
            .filter { change, _ in namesakes[change.id] == nil && !snapshot.categories.contains { $0.value.id.rawValue == change.id } }
            .map { LooseCategory(id: $0.change.id, name: names[$0.change.id]!, emoji: $0.data["emoji"]?.string, uses: uses[$0.change.id] ?? 0) }
            .sorted { ($1.uses, $0.name) < ($0.uses, $1.name) }
    }

    /// What to store once the user confirms. Nothing is sent yet: what the app has goes up in the next sync.
    ///
    /// - Parameter snapshot: read again at that moment; what was added meanwhile simply goes up.
    func outcome(_ choices: Choices, snapshot: LinkSnapshot, now: Date, device: String = HLC.newDevice()) -> LinkOutcome {
        var outcome = LinkOutcome(state: LinkState(userID: userID, device: device, cursor: cursor))
        outcome.replacesLinks = true
        var snapshot = snapshot
        snapshot.links = []

        // Without a base, everything this app knows of the record is sent over what Bitácora has: here the app's
        // name, emoji and time win, and the budget, color and kind of Bitácora stay.
        func join(_ change: SyncChange, _ table: LinkTable, localID: String) {
            let link = Link(table: table, remoteID: change.id, localID: localID, hlc: change.hlc, data: change.data?.object ?? [:])
            outcome.links[link.key] = link
        }
        var joined: Set<CategoryID> = []
        for change in changes where change.table == LinkTable.categories.rawValue && !change.deleted {
            guard let id = namesakes[change.id] ?? choices.joined[change.id], joined.insert(id).inserted,
                  snapshot.categories.contains(where: { $0.value.id == id }) else { continue }
            join(change, .categories, localID: id.rawValue)
        }
        let movements = Dictionary(snapshot.movements.map { ($0.value.id, $0) }, uniquingKeysWith: { first, _ in first })
        let byKey = Dictionary(changes.map { (Link.key($0.table, $0.id), $0) }, uniquingKeysWith: { first, _ in first })
        for duplicate in duplicates where !choices.different.contains(duplicate.id) {
            guard let change = byKey[duplicate.id], let table = LinkTable(rawValue: change.table),
                  let local = movements[duplicate.movement.id], LinkMapping.isShared(local) else { continue }
            join(change, table, localID: local.value.id.uuidString.lowercased())
            if local.value.merchant == nil, let title = duplicate.title {
                outcome.movements[local.value.id] = local.value
                outcome.movements[local.value.id]?.merchant = title
            }
        }
        // Balances and rules the app no longer has: with a link, the next sync removes them.
        for change in changes where !change.deleted {
            guard let table = LinkTable(rawValue: change.table), table == .accounts || table == .recurring else { continue }
            join(change, table, localID: change.id)
        }

        let pending = changes.filter { outcome.links[Link.key($0.table, $0.id)] == nil }
        _ = LinkSync.receive(pending, snapshot: snapshot, into: &outcome, now: now)

        // A category of Bitácora without movements does not need a place in the picker.
        let used = Set(looseCategories.filter { $0.uses > 0 }.map(\.id))
        for loose in looseCategories where !used.contains(loose.id) {
            guard var category = outcome.categories[CategoryID(rawValue: loose.id)], var link = outcome.links[Link.key("categories", loose.id)] else { continue }
            category.isHidden = true
            outcome.categories[category.id] = category
            link.base = LinkMapping.export(category, updatedAt: now).tracked
            outcome.links[link.key] = link
        }
        return outcome
    }
}
