import Foundation
import PulsoCore
import SwiftData

@MainActor
enum ImportExportActions {
    /// Everything stored, without what was just deleted.
    static func backup(_ context: ModelContext) throws -> AppBackup {
        AppBackup(
            lists: try context.fetch(FetchDescriptor<ListRecord>()).map(\.value),
            accounts: try context.fetch(FetchDescriptor<AccountRecord>()).map(\.value),
            categories: try context.fetch(FetchDescriptor<CategoryRecord>()).map(\.value),
            transactions: try context.fetch(FetchDescriptor(predicate: RecordQueries.activeTransactions)).map(\.value),
            transfers: try context.fetch(FetchDescriptor<TransferRecord>()).map(\.value),
            budgets: try context.fetch(FetchDescriptor(predicate: RecordQueries.activeBudgets)).compactMap(\.value),
            recurring: try context.fetch(FetchDescriptor<RecurringRecord>()).map(\.value)
        )
    }

    /// What importing the file would change. Stores nothing. The file is one of `backup`, or one of Money Manager.
    static func plan(for url: URL, context: ModelContext) throws -> ImportPlan {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        guard try MoneyManagerReader.canRead(url) else {
            // Mapped: someone may choose a long video by mistake.
            let file = try AppBackup(fileData: Data(contentsOf: url, options: .mappedIfSafe))
            return file.importPlan(into: try backup(context))
        }
        let records = try context.fetch(FetchDescriptor<TransactionRecord>())
        return MoneyManagerImport.plan(try MoneyManagerReader.read(url), existing: MoneyManagerImport.Existing(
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
            try apply(plan, context: context, now: now)
        } catch {
            context.rollback()
            app.saveFailed = true
            return false
        }
        guard StoreActions.save(context, app: app) else { return false }
        // Imported rules may owe movements since the file was written.
        StoreActions.createDueRecurring(context: context, now: now)
        return true
    }

    private static func apply(_ plan: ImportPlan, context: ModelContext, now: Date) throws {
        let lists = try records(ListRecord.self, by: \.id, in: context)
        for list in plan.lists {
            if let record = lists[list.id.rawValue] {
                record.name = list.name
                record.emoji = list.emoji
                record.sortOrder = list.sortOrder
                record.updatedAt = now
            } else {
                context.insert(ListRecord(list, now: now))
            }
        }

        let accounts = try records(AccountRecord.self, by: \.id, in: context)
        for account in plan.accounts {
            if let record = accounts[account.id.rawValue] {
                record.balanceMinor = account.knownBalance.minorUnits
                record.balanceDate = account.balanceDate
                record.updatedAt = now
            } else {
                context.insert(AccountRecord(account, now: now))
            }
        }

        let categories = try records(CategoryRecord.self, by: \.id, in: context)
        for category in plan.categories {
            if let record = categories[category.id.rawValue] {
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

        // Besides the ones to complete, a movement or limit deleted moments ago is still stored: it comes back.
        let transactions = try records(TransactionRecord.self, by: \.id, in: context)
        for transaction in plan.added + plan.completed {
            if let record = transactions[transaction.id] {
                record.apply(transaction, now: now)
                record.externalID = transaction.externalID
                record.deletedAt = nil
            } else {
                context.insert(TransactionRecord(transaction))
            }
        }
        let budgets = try records(BudgetRecord.self, by: \.id, in: context)
        for budget in plan.budgets {
            if let record = budgets[budget.id] {
                record.categoryID = budget.categoryID.rawValue
                record.limitMinor = budget.monthlyLimit.minorUnits
                record.startYear = budget.startMonth.year
                record.startMonth = budget.startMonth.month
                record.listID = budget.listID.rawValue
                record.updatedAt = now
                record.deletedAt = nil
            } else {
                context.insert(BudgetRecord(budget, now: now))
            }
        }

        for transfer in plan.transfers { context.insert(TransferRecord(transfer, now: now)) }
        for rule in plan.recurring { context.insert(RecurringRecord(rule, now: now)) }
    }

    private static func records<Record: PersistentModel, ID: Hashable>(
        _ type: Record.Type, by id: (Record) -> ID, in context: ModelContext
    ) throws -> [ID: Record] {
        Dictionary(try context.fetch(FetchDescriptor<Record>()).map { (id($0), $0) }, uniquingKeysWith: { first, _ in first })
    }
}
