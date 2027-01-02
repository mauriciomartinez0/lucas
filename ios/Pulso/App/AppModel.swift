import BitacoraLink
import Observation
import PulsoCore
import SwiftData
import SwiftUI
import UIKit
import WidgetKit

/// What the entry screen opens with.
struct EntryRequest: Identifiable {
    enum Mode {
        case new
        /// A dictated or typed sentence, already split into fields.
        case prefilled(ParsedEntry)
        case edit(TransactionRecord)
    }

    let id = UUID()
    let mode: Mode
}

/// App-wide UI state: the list and month on screen, global sheets, haptics.
@MainActor
@Observable
final class AppModel {
    enum Sheet: Identifiable {
        /// Full entry screen (new or edit).
        case entry(EntryRequest)
        /// Short confirmation of a dictated movement.
        case voiceReview(ParsedEntry)
        case lists
        case period
        /// Ajustes, or one of its pages directly.
        case settings(SettingsSheet.Route? = nil)

        var id: String {
            switch self {
            case .entry(let request): "entry:\(request.id)"
            case .voiceReview: "voiceReview"
            case .lists: "lists"
            case .period: "period"
            case .settings: "settings"
            }
        }
    }

    struct HapticEvent: Equatable {
        let id = UUID()
        let feedback: SensoryFeedback
    }

    /// The store the UI reads; `nil` when it can't be opened. Replaced after "Borrar todos los
    /// datos"; views are rebuilt for it.
    var container: ModelContainer? = try? SharedStore.container() {
        didSet { if container !== oldValue { connectStore() } }
    }
    /// The optional connection with Bitácora.
    let link = LinkService()
    @ObservationIgnored private var linkStorage: LinkStorage?
    var sheet: Sheet?
    var isVoicePresented = false
    /// What opens when the voice screen finishes closing.
    var sheetAfterVoice: Sheet?
    /// Set to open the microphone once the current sheet has closed.
    var opensVoiceAfterSheet = false
    var isOnboardingPresented = false
    var saveFailed = false
    /// Screens that can show the alert of `saveFailed`; the last one is on top (`saveFailureAlert`).
    var saveAlertHosts: [UUID] = []
    var haptic: HapticEvent?
    var month = Month(containing: .now)
    /// The list on screen. Views fall back to Personal if it no longer exists.
    var listID: ListID = UserDefaults.standard.string(forKey: Preferences.listIDKey)
        .map(ListID.init(rawValue:)) ?? .personal {
        didSet { UserDefaults.standard.set(listID.rawValue, forKey: Preferences.listIDKey) }
    }

    init() {
        connectStore()
        link.isBusy = { [weak self] in self?.isEnteringMovement ?? false }
        link.didChangeApp = { WidgetCenter.shared.reloadAllTimelines() }
    }

    private func connectStore() {
        linkStorage?.close()
        linkStorage = container.map(LinkStorage.init)
        link.store = linkStorage
    }

    func reopenStore() {
        container = try? SharedStore.container()
        if let container { try? StoreSeeder.prepare(container.mainContext) }
    }

    func play(_ feedback: SensoryFeedback) {
        haptic = HapticEvent(feedback: feedback)
    }

    func addMovement() { sheet = .entry(EntryRequest(mode: .new)) }
    func edit(_ record: TransactionRecord) { sheet = .entry(EntryRequest(mode: .edit(record))) }

    /// `pulso://nuevo` opens the entry screen, `pulso://voz` the microphone and `pulso://inicio` the
    /// home screen. The widget uses them; the scheme does not change with the app's name.
    ///
    /// A movement being written or dictated is never closed by a link. SwiftUI drops a presentation that
    /// starts while another one is closing, so the microphone waits for `onDismiss` (`opensVoiceAfterSheet`).
    func handle(url: URL) {
        guard url.scheme == "pulso", !isOnboardingPresented, !isEnteringMovement else { return }
        switch url.host() {
        case "nuevo":
            addMovement()
        case "voz":
            if sheet == nil {
                isVoicePresented = true
            } else {
                opensVoiceAfterSheet = true
                sheet = nil
            }
        case "inicio":
            sheet = nil
        default:
            break
        }
    }

    private var isEnteringMovement: Bool {
        switch sheet {
        case .entry, .voiceReview: true
        default: isVoicePresented
        }
    }
}

/// One message at a time, at the top of the screen (docs/design/SPEC.md §3.6).
@MainActor
@Observable
final class ToastCenter {
    struct SavedMovement {
        let category: SpendingCategory
        let transaction: CoreTransaction
    }

    struct Item: Identifiable, Equatable {
        let id = UUID()
        let message: String
        /// Shown as a row instead of `message` after a movement is saved.
        let saved: SavedMovement?
        let actionTitle: String?
        let action: (@MainActor () -> Void)?

        static func == (lhs: Item, rhs: Item) -> Bool { lhs.id == rhs.id }
    }

    private(set) var current: Item?
    private var dismissTask: Task<Void, Never>?

    func show(
        _ message: String,
        saved: SavedMovement? = nil,
        actionTitle: String? = String(localized: "Deshacer"),
        seconds: UInt64? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        let item = Item(
            message: message,
            saved: saved,
            actionTitle: action == nil ? nil : actionTitle,
            action: action
        )
        current = item
        dismissTask?.cancel()
        if let title = item.actionTitle {
            Announcer.post(String(localized: "\(message). Disponible: \(title)."))
            // Reaching the button takes many steps with these; the banner stays until it is dismissed.
            if UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning { return }
        } else {
            Announcer.post(message)
        }
        let seconds = seconds ?? (item.action == nil ? 4 : 8)
        let id = item.id
        dismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.dismiss(id)
        }
    }

    func performAction() {
        let action = current?.action
        dismiss()
        action?()
    }

    func dismiss(_ id: UUID? = nil) {
        if let id, current?.id != id { return }
        current = nil
    }
}

/// Persistence helpers shared by screens. Every successful save refreshes the widget.
@MainActor
enum StoreActions {
    /// Saves and reloads widget timelines. Returns false (and flags the app-level alert) on failure.
    @discardableResult
    static func save(_ context: ModelContext, app: AppModel?) -> Bool {
        do {
            try context.save()
            WidgetCenter.shared.reloadAllTimelines()
            app?.link.appDidSave()
            return true
        } catch {
            context.rollback()
            app?.saveFailed = true
            return false
        }
    }

    /// Stores a new movement and, with a frequency, the rule that repeats it; then shows it in the banner.
    @discardableResult
    static func add(
        _ transaction: CoreTransaction,
        frequency: RecurrenceFrequency?,
        category: SpendingCategory,
        context: ModelContext,
        app: AppModel,
        toasts: ToastCenter
    ) -> Bool {
        var transaction = transaction
        var rule: RecurringRecord?
        if let frequency {
            let value = RecurringRule(
                amount: transaction.amount,
                kind: transaction.kind,
                merchant: transaction.merchant,
                categoryID: transaction.categoryID,
                tags: transaction.tags,
                listID: transaction.listID,
                accountID: transaction.accountID,
                frequency: frequency,
                start: transaction.date
            )
            transaction.externalID = Recurrence.externalID(ruleID: value.id, day: CalendarDay(containing: value.start))
            let record = RecurringRecord(value)
            context.insert(record)
            rule = record
        }
        let record = TransactionRecord(transaction)
        context.insert(record)
        guard save(context, app: app) else { return false }
        // A rule that starts in the past owes movements already.
        if rule != nil { createDueRecurring(context: context) }
        app.play(.success)
        toasts.show(
            String(localized: "Movimiento guardado"),
            saved: .init(category: category, transaction: transaction)
        )
        return true
    }

    /// Creates the recurring movements that are due. Runs at launch and when the app becomes active.
    static func createDueRecurring(context: ModelContext, now: Date = .now) {
        guard let rules = try? context.fetch(FetchDescriptor<RecurringRecord>()) else { return }
        for rule in rules {
            for transaction in Recurrence.dueTransactions(of: rule.value, now: now) {
                context.insert(TransactionRecord(transaction))
                rule.lastCreated = transaction.date
                rule.updatedAt = now
            }
        }
        if context.hasChanges { save(context, app: nil) }
    }

    /// Soft-deletes a transaction and offers undo.
    static func delete(_ record: TransactionRecord, context: ModelContext, app: AppModel, toasts: ToastCenter) {
        let now = Date.now
        record.deletedAt = now
        record.updatedAt = now
        guard save(context, app: app) else { return }
        app.play(.impact(weight: .medium))
        toasts.show(String(localized: "Movimiento eliminado")) {
            record.deletedAt = nil
            record.updatedAt = .now
            if save(context, app: app) { app.play(.impact(weight: .light)) }
        }
    }

    static func softDeleteBudgets(of categoryID: CategoryID, in listID: ListID, context: ModelContext) throws -> [BudgetRecord] {
        let raw = categoryID.rawValue
        let records = try context.fetch(FetchDescriptor<BudgetRecord>(
            predicate: #Predicate { $0.categoryID == raw && $0.deletedAt == nil }
        )).filter { StoredList.id($0.listID) == listID }
        let now = Date.now
        for record in records {
            record.deletedAt = now
            record.updatedAt = now
        }
        return records
    }

    /// Deletes a category's budgets in one list (all months) with undo.
    static func deleteBudget(of categoryID: CategoryID, in listID: ListID, context: ModelContext, app: AppModel, toasts: ToastCenter) {
        guard let records = try? softDeleteBudgets(of: categoryID, in: listID, context: context) else {
            app.saveFailed = true
            return
        }
        guard save(context, app: app) else { return }
        app.play(.impact(weight: .medium))
        toasts.show(String(localized: "Presupuesto eliminado")) {
            for record in records {
                record.deletedAt = nil
                record.updatedAt = .now
            }
            if save(context, app: app) { app.play(.impact(weight: .light)) }
        }
    }

    /// "Borrar todos los datos": deletes the store files and switches the UI to a fresh store
    /// (see `SharedStore.eraseAllData`). Returns false if the store could not be erased.
    static func eraseAll(app: AppModel) -> Bool {
        defer { WidgetCenter.shared.reloadAllTimelines() }
        do {
            app.container = try SharedStore.eraseAllData()
            // Bitácora keeps what it has. Connecting again is another first connection.
            Task { await app.link.signOut() }
            app.listID = .personal
            app.month = Month(containing: .now)
            return true
        } catch {
            app.container = try? SharedStore.container()
            return false
        }
    }
}

/// App-private preferences.
enum Preferences {
    static let listIDKey = "listID"
    /// Shows income, budgets and colors; off = only what was spent, in gray.
    static let isAdvancedKey = "isAdvancedMode"
    static let hasSeenOnboardingKey = "hasSeenOnboardingV2"
}
