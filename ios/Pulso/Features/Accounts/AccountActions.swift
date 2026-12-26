import Foundation
import PulsoCore
import SwiftData

@MainActor
enum AccountActions {
    /// Deletes an account. Its movements stay, without an account; transfers stay while the other account
    /// exists, because they are part of its balance. Returns false when nothing changed.
    @discardableResult
    static func delete(_ id: AccountID, context: ModelContext, app: AppModel) -> Bool {
        let raw = id.rawValue
        let optionalRaw: String? = raw
        let now = Date.now
        do {
            // Movements deleted a moment ago too: undoing that must not bring back a missing account.
            for record in try context.fetch(FetchDescriptor<TransactionRecord>(predicate: #Predicate { $0.accountID == optionalRaw })) {
                record.accountID = nil
                record.updatedAt = now
            }
            for record in try context.fetch(FetchDescriptor<RecurringRecord>(predicate: #Predicate { $0.accountID == optionalRaw })) {
                record.accountID = nil
                record.updatedAt = now
            }
            let accounts = try context.fetch(FetchDescriptor<AccountRecord>())
            let remaining = Set(accounts.map(\.id)).subtracting([raw])
            for record in try context.fetch(FetchDescriptor<TransferRecord>())
            where !remaining.contains(record.fromID) && !remaining.contains(record.toID) {
                context.delete(record)
            }
            for record in accounts where record.id == raw { context.delete(record) }
        } catch {
            context.rollback()
            app.saveFailed = true
            return false
        }
        guard StoreActions.save(context, app: app) else { return false }
        app.play(.impact(weight: .medium))
        return true
    }
}
