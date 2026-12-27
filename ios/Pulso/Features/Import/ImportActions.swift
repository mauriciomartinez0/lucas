import Foundation
import PulsoCore
import SwiftData

@MainActor
enum ImportActions {
    /// What importing the file would change. Stores nothing.
    static func plan(for url: URL, context: ModelContext) throws -> ImportPlan {
        let backup = try MoneyManagerReader.read(url)
        let records = try context.fetch(FetchDescriptor<TransactionRecord>())
        return MoneyManagerImport.plan(backup, existing: MoneyManagerImport.Existing(
            accounts: try context.fetch(FetchDescriptor<AccountRecord>()).map(\.value),
            categories: try context.fetch(FetchDescriptor<CategoryRecord>()).map(\.value),
            transactions: records.map(\.value),
            deleted: Set(records.filter { $0.deletedAt != nil }.map(\.id)),
            transfers: try context.fetch(FetchDescriptor<TransferRecord>()).map(\.value)
        ))
    }

    /// Stores the plan in one save: everything or nothing. Returns false when nothing changed.
    static func apply(_ plan: ImportPlan, context: ModelContext, app: AppModel) -> Bool {
        let now = Date.now
        do {
            let accounts = try context.fetch(FetchDescriptor<AccountRecord>())
            for account in plan.accounts {
                if let record = accounts.first(where: { $0.id == account.id.rawValue }) {
                    record.balanceMinor = account.knownBalance.minorUnits
                    record.balanceDate = account.balanceDate
                    record.updatedAt = now
                } else {
                    context.insert(AccountRecord(account, now: now))
                }
            }
            for category in plan.categories { context.insert(CategoryRecord(category, now: now)) }
            for transaction in plan.added { context.insert(TransactionRecord(transaction)) }
            for transfer in plan.transfers { context.insert(TransferRecord(transfer, now: now)) }

            let completed = Dictionary(plan.completed.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for record in try context.fetch(FetchDescriptor<TransactionRecord>()) {
                guard let transaction = completed[record.id] else { continue }
                record.apply(transaction, now: now)
                record.externalID = transaction.externalID
            }
        } catch {
            context.rollback()
            app.saveFailed = true
            return false
        }
        return StoreActions.save(context, app: app)
    }
}
