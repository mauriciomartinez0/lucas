import Foundation
import PulsoCore

/// What is known about one record of the server, and the local one it corresponds to.
///
/// Comparing `base` with what the app would export now tells what changed here, so the screens do not have to report
/// their changes: whatever they store is noticed at the next sync.
public struct Link: Sendable, Hashable {
    public var table: LinkTable
    public var remoteID: String
    /// `nil` while the app does not show the record, like a payment that is still pending in Bitácora.
    public var localID: String?
    /// Mark of the latest version known. Empty: none yet.
    public var hlc: String
    public var isDeleted: Bool
    /// That version, with the fields this app does not use.
    public var data: JSONValue.Object
    /// What the app exported when both sides were last equal. `nil`: never, so everything is to be sent.
    public var base: JSONValue.Object?

    public init(
        table: LinkTable, remoteID: String, localID: String?, hlc: String = "", isDeleted: Bool = false,
        data: JSONValue.Object = [:], base: JSONValue.Object? = nil
    ) {
        self.table = table
        self.remoteID = remoteID
        self.localID = localID
        self.hlc = hlc
        self.isDeleted = isDeleted
        self.data = data
        self.base = base
    }

    public var key: String { Self.key(table.rawValue, remoteID) }
    public static func key(_ table: String, _ remoteID: String) -> String { "\(table)|\(remoteID)" }
}

/// The account this app shares its money with. Exists once the first connection was confirmed.
public struct LinkState: Sendable, Hashable {
    public var userID: String
    /// Last part of the marks this iPhone makes.
    public var device: String
    public var cursor: String?
    public var lastSyncAt: Date?

    public init(userID: String, device: String, cursor: String? = nil, lastSyncAt: Date? = nil) {
        self.userID = userID
        self.device = device
        self.cursor = cursor
        self.lastSyncAt = lastSyncAt
    }
}

/// What the app stores, or the part that a few changes touch.
public struct LinkSnapshot: Sendable {
    public struct Movement: Sendable, Hashable {
        public var value: Transaction
        /// Deleted moments ago, while it can be undone.
        public var deletedAt: Date?

        public init(_ value: Transaction, deletedAt: Date? = nil) {
            self.value = value
            self.deletedAt = deletedAt
        }
    }

    public struct Category: Sendable, Hashable {
        public var value: SpendingCategory
        public var updatedAt: Date

        public init(_ value: SpendingCategory, updatedAt: Date) {
            self.value = value
            self.updatedAt = updatedAt
        }
    }

    public var movements: [Movement]
    public var categories: [Category]
    public var accounts: [Account]
    public var transfers: [AccountTransfer]
    public var recurring: [RecurringRule]
    public var links: [Link]

    public init(
        movements: [Movement] = [], categories: [Category] = [], accounts: [Account] = [],
        transfers: [AccountTransfer] = [], recurring: [RecurringRule] = [], links: [Link] = []
    ) {
        self.movements = movements
        self.categories = categories
        self.accounts = accounts
        self.transfers = transfers
        self.recurring = recurring
        self.links = links
    }
}

/// Everything to store after hearing from the server, in one save.
public struct LinkOutcome: Sendable {
    /// Added, or replaced by ID. A movement deleted moments ago comes back.
    public var movements: [UUID: Transaction] = [:]
    /// Deleted like the user does it, so that an open screen never loses its record.
    public var deletedMovements: Set<UUID> = []
    /// Added, or replaced by ID.
    public var categories: [CategoryID: SpendingCategory] = [:]
    /// By `Link.key`.
    public var links: [String: Link] = [:]
    /// Links of an earlier connection are discarded.
    public var replacesLinks = false
    public var state: LinkState

    public init(state: LinkState) { self.state = state }

    public var changesApp: Bool { !movements.isEmpty || !deletedMovements.isEmpty || !categories.isEmpty }
}

/// Where the app keeps its data. The app implements it with SwiftData and the tests in memory.
@MainActor
public protocol LinkStore: AnyObject {
    /// `nil` until the first connection is confirmed.
    func state() throws -> LinkState?
    /// Everything stored. Must throw if anything can't be read: what is missing counts as deleted.
    func snapshot() async throws -> LinkSnapshot
    /// Every category and its link, the links with these keys, and the movements with these IDs or those of the links.
    func snapshot(links keys: Set<String>, movements ids: Set<UUID>) throws -> LinkSnapshot
    /// All or nothing.
    func commit(_ outcome: LinkOutcome) throws
}
