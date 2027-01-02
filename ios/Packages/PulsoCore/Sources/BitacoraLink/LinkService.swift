import Foundation
import Observation
import PulsoCore
#if canImport(Network)
import Network
#endif

/// The connection with Bitácora: the account, the first connection and when to sync. Optional: without an account the
/// app works the same and talks to no one.
@MainActor
@Observable
public final class LinkService {
    public enum Status: Equatable, Sendable {
        case signedOut
        /// Signed in, but the first connection is not confirmed: nothing is shared yet.
        case unconfirmed
        /// The server closed the session: the password is needed again.
        case expired
        case idle, syncing, offline, failed
        /// The iPhone has the wrong date.
        case wrongDate
    }

    struct Timing {
        var afterSaving: Duration = .seconds(2)
        var period: Duration = .seconds(180)
    }

    public private(set) var status: Status = .signedOut
    public private(set) var email: String?
    public private(set) var lastSyncAt: Date?

    /// The store in use; `nil` while it can't be opened.
    @ObservationIgnored public var store: (any LinkStore)?
    /// While it returns true, nothing that arrives is stored: the user is writing.
    @ObservationIgnored public var isBusy: () -> Bool = { false }
    @ObservationIgnored public var didChangeApp: () -> Void = {}

    @ObservationIgnored private let api: LinkAPI
    @ObservationIgnored let session: LinkSession
    @ObservationIgnored private let timing: Timing
    @ObservationIgnored private var isOnline = true
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var repeats = false
    @ObservationIgnored private var afterSaving: Task<Void, Never>?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    #if canImport(Network)
    @ObservationIgnored private let monitor = NWPathMonitor()
    #endif

    public static let productionURL = URL(string: "https://api-production-abf29e83.up.railway.app/v1")!

    public convenience init(baseURL: URL = productionURL) {
        self.init(api: LinkAPI(baseURL: baseURL), secrets: defaultSecrets())
    }

    init(api: LinkAPI, secrets: any SecretStore, timing: Timing = Timing()) {
        self.api = api
        self.timing = timing
        session = LinkSession(api: api, secrets: secrets)
    }

    // MARK: Account

    /// Signs in with the account of Bitácora. Throws `LinkError`; see `LinkTexts.error`.
    ///
    /// - Returns: what to review before sharing anything, or `nil` if this account was connected before and goes on.
    public func signIn(email: String, password: String) async throws -> FirstLink? {
        try await session.signIn(email: email, password: password)
        settle()
        guard status == .unconfirmed else {
            request()
            return nil
        }
        return try await review()
    }

    /// Reads what the account has and compares it with the app. Changes nothing.
    public func review() async throws -> FirstLink {
        guard let store, let user = session.current?.user else { throw SessionExpiredError() }
        defer { settle() }
        var changes: [SyncChange] = []
        var cursor: String?
        while true {
            let request = SyncRequest(cursor: cursor, changes: [])
            let response = try await session.authorized(as: user.id) { [api] in try await api.sync(request, token: $0) }
            changes += response.changes
            guard response.hasMore, response.cursor != cursor else {
                cursor = response.cursor ?? cursor
                break
            }
            cursor = response.cursor
        }
        return FirstLink(userID: user.id, changes: changes, cursor: cursor, snapshot: try await store.snapshot())
    }

    /// Joins both apps the way the user confirmed, and starts sharing.
    public func confirm(_ first: FirstLink, _ choices: FirstLink.Choices) async throws {
        guard let store else { return }
        let snapshot = try await store.snapshot()
        try store.commit(first.outcome(choices, snapshot: snapshot, now: .now))
        didChangeApp()
        settle()
        await syncNow()
    }

    /// Closes the session. Nothing is deleted on either side, and signing in again goes on from here.
    public func signOut() async {
        afterSaving?.cancel()
        afterSaving = nil
        let old = session.close()
        settle()
        await session.revoke(old)
    }

    // MARK: When

    /// Call each time the app becomes active. From then on it syncs after each save and every few minutes.
    public func start() {
        session.load()
        settle()
        #if canImport(Network)
        if !isStarted {
            monitor.pathUpdateHandler = { [weak self] path in
                let isOnline = path.status != .unsatisfied
                MainActor.assumeIsolated { self?.networkChanged(isOnline) }
            }
            monitor.start(queue: .main)
        }
        #endif
        isStarted = true
        ticker?.cancel()
        ticker = Task { [weak self, timing] in
            while true {
                try? await Task.sleep(for: timing.period)
                guard !Task.isCancelled, let self else { return }
                self.request()
            }
        }
        request()
    }

    /// Call when the app goes to the background: sends what was just saved, without waiting.
    public func stop() {
        ticker?.cancel()
        guard afterSaving != nil else { return }
        afterSaving?.cancel()
        afterSaving = nil
        guard isConnected else { return }
        Task { await stayingAwake { await self.syncNow() } }
    }

    /// Call after each save. Several in a row are sent together.
    public func appDidSave() {
        guard isConnected else { return }
        afterSaving?.cancel()
        afterSaving = Task { [weak self, timing] in
            try? await Task.sleep(for: timing.afterSaving)
            guard !Task.isCancelled, let self else { return }
            self.afterSaving = nil
            self.request()
        }
    }

    /// Syncs and waits. If it was already doing it, it does it once more at the end.
    public func syncNow() async {
        if let running {
            repeats = true
            return await running.value
        }
        let task = Task {
            repeat {
                repeats = false
                await sync()
            } while repeats
            running = nil
        }
        running = task
        await task.value
    }

    public var isConnected: Bool { ![.signedOut, .unconfirmed, .expired].contains(status) }

    private func request() {
        guard isConnected else { return }
        guard isOnline else { return settle(.offline) }
        Task { await syncNow() }
    }

    func networkChanged(_ now: Bool) {
        let returns = now && (!isOnline || status == .offline)
        isOnline = now
        if !now { settle(.offline) } else if returns { request() }
    }

    // MARK: Sync

    private func sync() async {
        settle()
        guard isConnected, !isBusy(), let store, let user = session.current?.user else { return }
        settle(.syncing)
        var outcome = Status.idle
        do {
            let engine = LinkEngine(store: store, didChangeApp: didChangeApp) { [session, api] request in
                try await session.authorized(as: user.id) { try await api.sync(request, token: $0) }
            }
            if try await engine.run().fromFuture > 0 { outcome = .wrongDate }
        } catch let error as LinkError where error.isNetwork {
            outcome = .offline
        } catch {
            outcome = .failed
        }
        settle(outcome)
    }

    /// The status that follows from the session and the store. `outcome` only counts when connected.
    private func settle(_ outcome: Status? = nil) {
        let state = try? store?.state()
        let next: Status
        if let current = session.current {
            if current.isExpired {
                next = .expired
            } else if state?.userID != current.user.id {
                next = .unconfirmed
            } else {
                next = outcome ?? (isConnected ? status : .idle)
            }
        } else {
            next = .signedOut
        }
        if next != status { status = next }
        if email != session.current?.user.email { email = session.current?.user.email }
        if lastSyncAt != state?.lastSyncAt { lastSyncAt = state?.lastSyncAt }
    }
}
