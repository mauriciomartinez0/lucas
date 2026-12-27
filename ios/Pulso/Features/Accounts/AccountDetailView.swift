import PulsoCore
import SwiftData
import SwiftUI

/// One account: its balance and everything that changed it.
struct AccountDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \AccountRecord.sortOrder) private var accountRecords: [AccountRecord]
    @Query private var records: [TransactionRecord]
    @Query private var transferRecords: [TransferRecord]
    @Query(sort: \CategoryRecord.sortOrder) private var categoryRecords: [CategoryRecord]

    @State private var isEditing = false
    @State private var isTransferring = false
    @State private var editedTransfer: AccountTransfer?

    private let id: AccountID

    init(id: AccountID) {
        self.id = id
        let raw: String? = id.rawValue
        let accountRaw = id.rawValue
        _records = Query(filter: #Predicate<TransactionRecord> { $0.deletedAt == nil && $0.accountID == raw })
        _transferRecords = Query(filter: #Predicate<TransferRecord> { $0.fromID == accountRaw || $0.toID == accountRaw })
    }

    var body: some View {
        let transactions = records.map(\.value)
        let transfers = transferRecords.map(\.value)
        let account = accountRecords.first { $0.id == id.rawValue }?.value
        let item = account.flatMap {
            AccountLedger.balances(of: [$0], transactions: transactions, transfers: transfers).first
        }
        let days = AccountLedger.days(of: id, transactions: transactions, transfers: transfers)

        SettingsPage(title: "\(account?.name ?? "")") {
            if account != nil {
                OutlinedCircleButton(systemImage: "pencil", label: "Editar cuenta") { isEditing = true }
            }
        } content: {
            ScrollView {
                if let item {
                    VStack(spacing: 0) {
                        summary(item, flow: AccountLedger.flow(days, in: Month(containing: .now)))
                            .padding(.horizontal, Theme.contentMargin)
                            .padding(.vertical, 12)
                        if days.isEmpty {
                            EmptyState(
                                emoji: item.account.emoji,
                                title: "Sin movimientos",
                                message: "Elige esta cuenta al registrar un gasto o un ingreso."
                            )
                        } else {
                            list(days)
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
        }
        .sheet(isPresented: $isEditing) {
            if let item { AccountEditorSheet(current: item) { dismiss() } }
        }
        .sheet(isPresented: $isTransferring) { TransferSheet(from: id) }
        .sheet(item: $editedTransfer) { TransferSheet(editing: $0) }
    }

    // MARK: Summary

    private func summary(_ item: AccountBalance, flow: AccountFlow) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Saldo")
                    .font(Theme.font(13, relativeTo: .footnote))
                    .foregroundStyle(Theme.inkSecondary)
                Text(verbatim: MoneyFormatter.spacedString(item.balance))
                    .font(Theme.font(34, .extraBold, relativeTo: .largeTitle))
                    .foregroundStyle(item.balance.isNegative ? Theme.negativeText : Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Saldo, \(MoneyFormatter.spokenString(item.balance))"))
            VStack(alignment: .leading, spacing: 4) {
                flowLine(flow.incoming, isIncoming: true)
                flowLine(flow.outgoing, isIncoming: false)
            }
            Text("Cuenta desde el saldo que tenía el \(SpanishDates.mediumDay(CalendarDay(containing: item.account.balanceDate))).")
                .font(Theme.caption)
                .foregroundStyle(Theme.inkSecondary)
            if accountRecords.count > 1 {
                Button { isTransferring = true } label: {
                    Text("Pasar plata")
                        .font(Theme.font(14, .bold, relativeTo: .subheadline))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Theme.surface))
                        .frame(minHeight: Theme.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle())
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.fill))
    }

    private func flowLine(_ amount: Money, isIncoming: Bool) -> some View {
        HStack(spacing: 7) {
            SignBadge(isPositive: isIncoming)
            Text(verbatim: MoneyFormatter.spacedString(amount)).font(Theme.bodyBold).foregroundStyle(Theme.ink)
            (isIncoming ? Text("entró este mes") : Text("salió este mes"))
                .font(Theme.font(13, relativeTo: .footnote))
                .foregroundStyle(Theme.inkSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            isIncoming
                ? Text("Entraron \(MoneyFormatter.spokenString(amount)) este mes")
                : Text("Salieron \(MoneyFormatter.spokenString(amount)) este mes")
        )
    }

    // MARK: Entries

    private func list(_ days: [AccountDay]) -> some View {
        let categories = CategoryLookup(categoryRecords.map(\.value))
        let today = CalendarDay(containing: .now)
        return LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(days) { day in
                Text(verbatim: SpanishDates.dayHeader(day.day, today: today))
                    .font(Theme.captionBold)
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(.horizontal, Theme.contentMargin)
                    .padding(.top, 16)
                    .accessibilityAddTraits(.isHeader)
                ForEach(day.entries) { entry in
                    Button { open(entry) } label: {
                        row(entry, categories: categories)
                            .padding(.vertical, 8)
                            .padding(.horizontal, Theme.contentMargin)
                            .frame(minHeight: 78)
                    }
                    .buttonStyle(PressScaleStyle())
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ entry: AccountEntry, categories: CategoryLookup) -> some View {
        switch entry {
        case .movement(let transaction):
            MovementRow(
                category: categories[transaction.categoryID],
                title: transaction.merchant,
                tags: transaction.tags,
                amount: transaction.amount,
                kind: transaction.kind,
                showsSign: true,
                isRecurring: transaction.isRecurring
            )
            .accessibilityHint(Text("Edita el movimiento"))
        case .transfer(let transfer, let isIncoming):
            let direction = isIncoming
                ? String(localized: "Desde \(accountName(transfer.from))")
                : String(localized: "Hacia \(accountName(transfer.to))")
            MovementRow(
                category: Self.transferStyle(caption: transfer.note == nil ? String(localized: "Entre cuentas") : direction),
                title: transfer.note ?? direction,
                amount: transfer.amount,
                kind: isIncoming ? .income : .expense,
                showsSign: true
            )
            .accessibilityHint(Text("Edita el traslado"))
        }
    }

    /// Transfers have no category; this only gives the row its emoji and caption.
    private static func transferStyle(caption: String) -> SpendingCategory {
        SpendingCategory(id: "transfer", name: caption, emoji: "🔄", colorHex: DefaultCategories.Palette.transfers, sortOrder: 0)
    }

    private func accountName(_ id: AccountID) -> String {
        accountRecords.first { $0.id == id.rawValue }?.name ?? String(localized: "una cuenta eliminada")
    }

    private func open(_ entry: AccountEntry) {
        switch entry {
        case .movement(let transaction):
            guard let record = records.first(where: { $0.id == transaction.id }) else { return }
            app.edit(record)
        case .transfer(let transfer, _):
            editedTransfer = transfer
        }
    }
}
