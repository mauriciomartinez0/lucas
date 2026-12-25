import Foundation
import PulsoCore
import SwiftData

/// What happens to the contents of a deleted list.
enum ListContents {
    case moveToPersonal
    case delete
}

@MainActor
enum ListActions {
    /// Deletes a list and moves or deletes its movements, budgets and recurring rules, in one save.
    /// Personal is never deleted. Returns false when nothing changed.
    @discardableResult
    static func delete(_ list: SpendingList, contents: ListContents, context: ModelContext, app: AppModel) -> Bool {
        guard list.id != .personal else { return false }
        let id = list.id.rawValue
        let optionalID: String? = id
        let personal = ListID.personal.rawValue
        let now = Date.now
        do {
            let transactions = try context.fetch(FetchDescriptor<TransactionRecord>(predicate: #Predicate { $0.listID == optionalID }))
            let rules = try context.fetch(FetchDescriptor<RecurringRecord>(predicate: #Predicate { $0.listID == id }))
            let budgets = try context.fetch(FetchDescriptor<BudgetRecord>(predicate: RecordQueries.activeBudgets))

            switch contents {
            case .moveToPersonal:
                // Movements deleted earlier move too, so undoing that delete brings them back somewhere visible.
                for transaction in transactions {
                    transaction.listID = personal
                    transaction.updatedAt = now
                }
                for rule in rules {
                    rule.listID = personal
                    rule.updatedAt = now
                }
            case .delete:
                for transaction in transactions where transaction.deletedAt == nil {
                    transaction.deletedAt = now
                    transaction.updatedAt = now
                }
                for rule in rules { context.delete(rule) }
            }

            // Personal keeps its own limit when both lists have one for a category.
            let limited = Set(budgets.filter { StoredList.id($0.listID) == .personal }.map(\.categoryID))
            for budget in budgets where budget.listID == id {
                if contents == .moveToPersonal, !limited.contains(budget.categoryID) {
                    budget.listID = personal
                } else {
                    budget.deletedAt = now
                }
                budget.updatedAt = now
            }

            for record in try context.fetch(FetchDescriptor<ListRecord>(predicate: #Predicate { $0.id == id })) {
                context.delete(record)
            }
        } catch {
            context.rollback()
            app.saveFailed = true
            return false
        }
        guard StoreActions.save(context, app: app) else { return false }
        if app.listID == list.id { app.listID = .personal }
        app.play(.impact(weight: .medium))
        return true
    }
}
