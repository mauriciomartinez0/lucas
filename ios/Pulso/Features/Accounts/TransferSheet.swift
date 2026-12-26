import PulsoCore
import SwiftData
import SwiftUI

/// Moves money between two accounts, or edits an earlier transfer.
struct TransferSheet: View {
    private let editing: AccountTransfer?

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Query(sort: \AccountRecord.sortOrder) private var accountRecords: [AccountRecord]
    @Query private var transferRecords: [TransferRecord]

    @State private var amount: Money
    @State private var from: AccountID?
    @State private var to: AccountID?
    @State private var date: Date
    @State private var isConfirmingDelete = false

    init(from: AccountID? = nil) {
        editing = nil
        _amount = State(initialValue: .zero())
        _from = State(initialValue: from)
        _to = State(initialValue: nil)
        _date = State(initialValue: .now)
    }

    init(editing: AccountTransfer) {
        self.editing = editing
        _amount = State(initialValue: editing.amount)
        _from = State(initialValue: editing.from)
        _to = State(initialValue: editing.to)
        _date = State(initialValue: editing.date)
    }

    private var transfer: AccountTransfer? {
        guard let from, let to else { return nil }
        let transfer = AccountTransfer(
            id: editing?.id ?? UUID(), amount: amount, from: from, to: to, date: date, createdAt: editing?.createdAt ?? .now
        )
        return transfer.isValid ? transfer : nil
    }

    var body: some View {
        let accounts = accountRecords.map(\.value)
        EditorSheet(title: editing == nil ? "Pasar plata" : "Editar traslado", canSave: transfer != nil, onSave: save) {
            SettingsField(title: "Monto") { SettingsAmountField(label: "Monto", amount: $amount) }
            SettingsField(title: "Sale de") {
                AccountChoiceGrid(accounts: accounts, selection: from) { id in
                    // Choosing the other side swaps them.
                    if id == to { to = from }
                    from = id
                }
            }
            SettingsField(title: "Entra a") {
                AccountChoiceGrid(accounts: accounts, selection: to) { id in
                    if id == from { from = to }
                    to = id
                }
            }
            SettingsField(title: "Fecha") {
                DatePicker("Fecha", selection: $date, in: ...max(.now, date), displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .labelsHidden()
                    .tint(colorScheme == .dark ? Theme.coral : Theme.ink)
                    .environment(\.locale, Locale(identifier: "es_CO"))
                    .environment(\.timeZone, .bogota)
            }
            Text("No cuenta como gasto ni como ingreso: solo cambia el saldo de las dos cuentas.")
                .font(Theme.font(13, relativeTo: .footnote))
                .foregroundStyle(Theme.inkSecondary)
            if editing != nil {
                SettingsDeleteButton(title: "Eliminar traslado") { isConfirmingDelete = true }
                    .confirmationDialog("¿Eliminar este traslado?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                        Button("Eliminar traslado", role: .destructive, action: delete)
                        Button("Cancelar", role: .cancel) {}
                    } message: {
                        Text("Las dos cuentas vuelven al saldo que tenían sin él. No se puede deshacer.")
                    }
            }
        }
        .presentationDetents([Theme.fullSheet])
        .onAppear {
            guard editing == nil, to == nil else { return }
            if from == nil { from = accounts.first?.id }
            to = accounts.first { $0.id != from }?.id
        }
    }

    private func save() {
        guard let transfer else { return }
        if editing != nil {
            guard let record = transferRecords.first(where: { $0.id == transfer.id }) else { return dismiss() }
            record.amountMinor = transfer.amount.minorUnits
            record.currencyCode = transfer.amount.currency.rawValue
            record.fromID = transfer.from.rawValue
            record.toID = transfer.to.rawValue
            record.date = transfer.date
            record.updatedAt = .now
        } else {
            context.insert(TransferRecord(transfer))
        }
        guard StoreActions.save(context, app: app) else { return }
        app.play(.success)
        dismiss()
    }

    private func delete() {
        guard let record = transferRecords.first(where: { $0.id == editing?.id }) else { return dismiss() }
        context.delete(record)
        guard StoreActions.save(context, app: app) else { return }
        app.play(.impact(weight: .medium))
        dismiss()
    }
}
