import PulsoCore
import SwiftData
import SwiftUI

/// Ajustes → Cuentas: what the user has, in total and in each account.
struct AccountsView: View {
    @Query(sort: \AccountRecord.sortOrder) private var accountRecords: [AccountRecord]
    @Query(filter: #Predicate<TransactionRecord> { $0.deletedAt == nil && $0.accountID != nil })
    private var records: [TransactionRecord]
    @Query private var transferRecords: [TransferRecord]

    @State private var isCreating = false
    @State private var isTransferring = false

    var body: some View {
        let balances = AccountLedger.balances(
            of: accountRecords.map(\.value),
            transactions: records.map(\.value),
            transfers: transferRecords.map(\.value)
        )
        SettingsPage(title: "Cuentas") {
            OutlinedCircleButton(systemImage: "plus", label: "Crear cuenta") { isCreating = true }
        } content: {
            ScrollView {
                if balances.isEmpty {
                    empty
                } else {
                    VStack(spacing: 22) {
                        total(AccountLedger.total(balances))
                        ForEach(balances) { item in
                            NavigationLink(value: SettingsSheet.Route.account(item.id)) { AccountRow(item: item) }
                                .buttonStyle(PressScaleStyle())
                        }
                        if balances.count > 1 {
                            SettingsPrimaryButton(title: "Pasar plata entre cuentas") { isTransferring = true }
                        }
                    }
                    .padding(.horizontal, Theme.contentMargin)
                    .padding(.vertical, 12)
                }
            }
        }
        .sheet(isPresented: $isCreating) { AccountEditorSheet(current: nil) }
        .sheet(isPresented: $isTransferring) { TransferSheet() }
        #if DEBUG
        .onAppear {
            isCreating = DemoData.screen == .accountNew
            isTransferring = DemoData.screen == .transfer
        }
        #endif
    }

    private var empty: some View {
        VStack(spacing: 8) {
            EmptyState(
                emoji: "💳",
                title: "Aún no tienes cuentas",
                message: "Crea una por cada banco, tarjeta o bolsillo y verás cuánto queda en cada una."
            )
            SettingsPrimaryButton(title: "Crear cuenta") { isCreating = true }
                .padding(.horizontal, Theme.contentMargin)
        }
    }

    private func total(_ amount: Money) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("En total tienes")
                .font(Theme.font(13, relativeTo: .footnote))
                .foregroundStyle(Theme.inkSecondary)
            Text(verbatim: MoneyFormatter.spacedString(amount))
                .font(Theme.font(30, .extraBold, relativeTo: .title))
                .foregroundStyle(amount.isNegative ? Theme.negativeText : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.fill))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("En total tienes \(MoneyFormatter.spokenString(amount))"))
    }
}

struct AccountRow: View {
    let item: AccountBalance
    var showsChevron = true
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 19))
        HStack(spacing: 12) {
            layout {
                EmojiCircle(emoji: item.account.emoji)
                Text(verbatim: item.account.name)
                    .font(Theme.bodyBold)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                if !isLarge { Spacer(minLength: 0) }
                Text(verbatim: MoneyFormatter.spacedString(item.balance))
                    .font(Theme.bodyBold)
                    .foregroundStyle(item.balance.isNegative ? Theme.negativeText : Theme.ink)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            if isLarge { Spacer(minLength: 0) }
            if showsChevron { RowChevron() }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: item.account.name + ", " + MoneyFormatter.spokenString(item.balance)))
        .accessibilityInputLabels([Text(verbatim: item.account.name)])
    }
}

/// Accounts as buttons, for forms.
struct AccountChoiceGrid: View {
    let accounts: [Account]
    let selection: AccountID?
    var allowsNone = false
    let onSelect: (AccountID?) -> Void

    var body: some View {
        let options = accounts.map { AccountID?.some($0.id) } + (allowsNone ? [nil] : [])
        SettingsChoiceGrid(options: options, selection: selection, title: title) { onSelect($0) }
    }

    private func title(_ id: AccountID?) -> String {
        guard let account = accounts.first(where: { $0.id == id }) else { return String(localized: "Sin cuenta") }
        return account.emoji + " " + account.name
    }
}

/// Name, emoji and balance. `current == nil` creates an account.
struct AccountEditorSheet: View {
    let current: AccountBalance?
    /// After deleting the account.
    var onDelete: () -> Void = {}

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \AccountRecord.sortOrder) private var records: [AccountRecord]
    @State private var name: String
    @State private var emoji: String
    @State private var balance: Money
    @State private var isConfirmingDelete = false

    /// What the field starts with. It can't show a debt; leaving it alone keeps the calculated balance.
    private let initialBalance: Money

    init(current: AccountBalance?, onDelete: @escaping () -> Void = {}) {
        self.current = current
        self.onDelete = onDelete
        initialBalance = max(current?.balance ?? .zero(), .zero())
        _name = State(initialValue: current?.account.name ?? "")
        _emoji = State(initialValue: current?.account.emoji ?? Account.emoji[0])
        _balance = State(initialValue: initialBalance)
    }

    var body: some View {
        let validName = Account.validName(name)
        EditorSheet(title: current == nil ? "Nueva cuenta" : "Editar cuenta", canSave: validName != nil) {
            if let validName { save(validName) }
        } content: {
            StylePreview(emoji: emoji)
            SettingsField(title: "Nombre") {
                SettingsNameField(placeholder: "Por ejemplo, Ahorros", text: $name, maxLength: Account.maxNameLength)
            }
            SettingsField(title: "¿Cuánto tienes hoy?") {
                SettingsAmountField(label: "¿Cuánto tienes hoy?", amount: $balance)
                Text("Escribe el saldo que muestra tu banco. Desde ahora se suma o se resta lo que registres en esta cuenta; lo anterior ya está incluido.")
                    .font(Theme.font(13, relativeTo: .footnote))
                    .foregroundStyle(Theme.inkSecondary)
            }
            SettingsField(title: "Emoji") { EmojiPickerGrid(emoji: $emoji, options: Account.emoji) }
            if let current {
                SettingsDeleteButton(title: "Eliminar cuenta") { isConfirmingDelete = true }
                    .confirmationDialog(
                        Text("¿Eliminar \(current.account.name)?"),
                        isPresented: $isConfirmingDelete,
                        titleVisibility: .visible
                    ) {
                        Button("Eliminar cuenta", role: .destructive) {
                            guard AccountActions.delete(current.id, context: context, app: app) else { return }
                            dismiss()
                            onDelete()
                        }
                        Button("Cancelar", role: .cancel) {}
                    } message: {
                        Text("Tus movimientos no se borran: quedan sin cuenta. No se puede deshacer.")
                    }
            }
        }
        .presentationDetents([Theme.fullSheet])
    }

    private func save(_ validName: String) {
        if let current {
            guard let record = records.first(where: { $0.id == current.id.rawValue }) else { return dismiss() }
            record.name = validName
            record.emoji = emoji
            if balance != initialBalance {
                record.balanceMinor = balance.minorUnits
                record.currencyCode = balance.currency.rawValue
                record.balanceDate = .now
            }
            record.updatedAt = .now
        } else {
            context.insert(AccountRecord(Account(
                name: validName, emoji: emoji, knownBalance: balance, balanceDate: .now,
                sortOrder: (records.map(\.sortOrder).max() ?? -1) + 1
            )))
        }
        guard StoreActions.save(context, app: app) else { return }
        app.play(.success)
        dismiss()
    }
}
