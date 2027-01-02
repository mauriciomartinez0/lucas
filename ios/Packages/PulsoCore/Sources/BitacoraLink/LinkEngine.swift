import Foundation

/// One complete sync: sends what changed here in batches and brings what is missing.
@MainActor
struct LinkEngine {
    struct Result: Equatable {
        var sent = 0
        var received = 0
        /// The server did not want them: repeating them as they are is useless.
        var rejected = 0
        /// Made with a clock far ahead: the iPhone has the wrong date. Sent again later.
        var fromFuture = 0
    }

    /// Limits of the server (docs/SYNC.md).
    static let maxBatch = 500

    let store: any LinkStore
    /// Called after each save that changed something in the app.
    var didChangeApp: () -> Void = {}
    /// `POST /v1/sync`, with its token.
    let send: @Sendable (SyncRequest) async throws -> SyncResponse

    func run(now: @Sendable () -> Date = { .now }) async throws -> Result {
        var result = Result()
        var batch = Self.maxBatch
        var skipped: Set<String> = []
        var hasMore = false
        var hasPulled = false

        for _ in 0..<500 {
            guard let state = try store.state() else { break }
            var pending: [LinkSync.Outgoing] = []
            let isPaging = hasMore
            if !isPaging {
                let snapshot = try await store.snapshot()
                pending = await Self.outgoing(from: snapshot, device: state.device, now: now()).filter { !skipped.contains($0.link.key) }
                if pending.isEmpty, hasPulled { break }
            }
            let items = Array(pending.prefix(batch))
            let response: SyncResponse
            do {
                response = try await send(SyncRequest(cursor: state.cursor, changes: items.map(\.change)))
            } catch let error as LinkError where error.status == 413 && !items.isEmpty {
                if items.count == 1 {
                    skipped.insert(items[0].link.key)
                    result.rejected += 1
                } else {
                    batch = max(1, items.count / 4)
                }
                continue
            }

            var outcome = LinkOutcome(state: state)
            outcome.state.cursor = response.cursor ?? state.cursor
            let rejected = Dictionary((response.rejected ?? []).map { (Link.key($0.table, $0.id), $0.code) }, uniquingKeysWith: { first, _ in first })
            for item in items {
                switch rejected[item.link.key] {
                case nil:
                    outcome.links[item.link.key] = item.link
                    result.sent += 1
                case "hlc_in_future":
                    skipped.insert(item.link.key)
                    result.fromFuture += 1
                default:
                    skipped.insert(item.link.key)
                    result.rejected += 1
                }
            }
            var needsSending = false
            if !response.changes.isEmpty {
                let keys = Set(response.changes.map { Link.key($0.table, $0.id) })
                // Read now, and not before sending: the user may have changed something meanwhile.
                let snapshot = try store.snapshot(links: keys, movements: LinkSync.movementIDs(response.changes))
                needsSending = LinkSync.receive(response.changes, snapshot: snapshot, into: &outcome, now: now())
                result.received += response.changes.count
            }
            if !response.hasMore { outcome.state.lastSyncAt = now() }
            try store.commit(outcome)
            if outcome.changesApp { didChangeApp() }

            hasPulled = true
            // It says there is more but does not advance: asking again would bring the same.
            if response.hasMore, items.isEmpty, response.cursor == state.cursor { break }
            hasMore = response.hasMore
            // After the last page, what is left to send is looked up again.
            if !isPaging, !hasMore, !needsSending, items.count == pending.count { break }
        }
        return result
    }

    /// Away from the main thread: it goes through every movement.
    nonisolated private static func outgoing(from snapshot: LinkSnapshot, device: String, now: Date) async -> [LinkSync.Outgoing] {
        LinkSync.outgoing(from: snapshot, device: device, now: now)
    }
}
