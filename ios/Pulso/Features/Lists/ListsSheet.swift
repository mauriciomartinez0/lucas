import PulsoCore
import SwiftData
import SwiftUI

/// Tus listas (docs/design/SPEC.md §3.4): tap to switch; the pencil turns on renaming, reordering and deleting.
struct ListsSheet: View {
    private enum Editor: Identifiable {
        case new
        case edit(SpendingList)

        var id: String {
            switch self {
            case .new: "new"
            case .edit(let list): list.id.rawValue
            }
        }
    }

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ListRecord.sortOrder) private var records: [ListRecord]
    @Query(filter: RecordQueries.activeTransactions) private var transactions: [TransactionRecord]
    @Query(filter: RecordQueries.activeBudgets) private var budgets: [BudgetRecord]
    @Query private var rules: [RecurringRecord]

    @State private var isEditing = false
    @State private var editor: Editor?
    @State private var pendingDelete: SpendingList?
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 75

    var body: some View {
        let counts = Dictionary(grouping: transactions) { StoredList.id($0.listID) }.mapValues(\.count)
        let current = records.contains { $0.id == app.listID.rawValue } ? app.listID : .personal

        VStack(spacing: 0) {
            SheetHeader(title: "Tus listas") { dismiss() } actions: {
                OutlinedCircleButton(systemImage: "plus", label: "Crear lista") { editor = .new }
                OutlinedCircleButton(
                    systemImage: isEditing ? "checkmark" : "pencil",
                    label: isEditing ? "Terminar de editar" : "Editar listas"
                ) { isEditing.toggle() }
            }
            List {
                ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                    let list = record.value
                    row(list, at: index, count: counts[list.id] ?? 0, isCurrent: list.id == current)
                }
                .onMove(perform: move)
                .moveDisabled(!isEditing)
                .sheetListRow()
            }
            .sheetListStyle()
        }
        .saveFailureAlert()
        .settingsSheetStyle()
        // As tall as its lists, like the design; it can be pulled up when they don't fit.
        .presentationDetents([.height(110 + rowHeight * CGFloat(max(records.count, 2))), Theme.fullSheet])
        .presentationDragIndicator(.hidden)
        .sheet(item: $editor) { editor in
            switch editor {
            case .new: ListEditorSheet(list: nil, nextOrder: nextOrder)
            case .edit(let list): ListEditorSheet(list: list, nextOrder: nextOrder)
            }
        }
        .confirmationDialog(
            Text("¿Eliminar \(pendingDelete?.name ?? "")?"),
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { list in
            if hasContents(list) {
                Button("Mover todo a \(personalName)") { delete(list, .moveToPersonal) }
                Button("Eliminar con todo su contenido", role: .destructive) { delete(list, .delete) }
            } else {
                Button("Eliminar lista", role: .destructive) { delete(list, .delete) }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { list in
            if hasContents(list) {
                Text("Contenido: \(contentsText(list, count: counts[list.id] ?? 0)). Puedes conservarlo en \(personalName) o eliminarlo. No se puede deshacer.")
                    + (usesAccounts(list) ? Text(verbatim: " ") + Text("Si lo eliminas, el saldo de tus cuentas se calcula sin esos movimientos.") : Text(verbatim: ""))
            } else {
                Text("Está vacía.")
            }
        }
    }

    // MARK: Rows

    private func row(_ list: SpendingList, at index: Int, count: Int, isCurrent: Bool) -> some View {
        HStack(spacing: 4) {
            Button {
                if isEditing {
                    editor = .edit(list)
                } else {
                    app.listID = list.id
                    app.play(.selection)
                    dismiss()
                }
            } label: {
                SettingsRow(
                    emoji: list.emoji,
                    title: Text(verbatim: list.name),
                    subtitle: Text(verbatim: MovementCount.text(count))
                ) {
                    if isCurrent && !isEditing {
                        Image(systemName: "checkmark")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                            .accessibilityHidden(true)
                    }
                }
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            .accessibilityHint(isEditing ? Text("Cambia el nombre o el emoji") : Text("Muestra esta lista"))
            .moveActions(
                up: !isEditing || index == 0 ? nil : { move(from: [index], to: index - 1) },
                down: !isEditing || index == records.count - 1 ? nil : { move(from: [index], to: index + 2) }
            )

            if isEditing {
                if list.id != .personal {
                    Button { pendingDelete = list } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Theme.negativeText)
                            .frame(width: Theme.control, height: Theme.control)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressScaleStyle())
                    .accessibilityLabel(Text("Eliminar \(list.name)"))
                }
                DragHandle()
            }
        }
    }

    // MARK: Values

    private var personalName: String {
        records.first { $0.id == ListID.personal.rawValue }?.name ?? SpendingList.personal.name
    }

    private var nextOrder: Int { (records.map(\.sortOrder).max() ?? -1) + 1 }

    private func hasContents(_ list: SpendingList) -> Bool {
        transactions.contains { $0.listID == list.id.rawValue }
            || budgets.contains { $0.listID == list.id.rawValue }
            || rules.contains { $0.listID == list.id.rawValue }
    }

    private func usesAccounts(_ list: SpendingList) -> Bool {
        transactions.contains { $0.accountID != nil && $0.listID == list.id.rawValue }
    }

    /// "12 movimientos, presupuestos y recurrentes"
    private func contentsText(_ list: SpendingList, count: Int) -> String {
        var parts: [String] = []
        if count > 0 { parts.append(MovementCount.text(count)) }
        if budgets.contains(where: { $0.listID == list.id.rawValue }) { parts.append(String(localized: "presupuestos")) }
        if rules.contains(where: { $0.listID == list.id.rawValue }) { parts.append(String(localized: "recurrentes")) }
        guard parts.count > 1, let last = parts.popLast() else { return parts.first ?? "" }
        return parts.joined(separator: ", ") + " y " + last
    }

    // MARK: Actions

    private func delete(_ list: SpendingList, _ contents: ListContents) {
        ListActions.delete(list, contents: contents, context: context, app: app)
    }

    private func move(from source: IndexSet, to destination: Int) {
        var ordered = records
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, record) in ordered.enumerated() where record.sortOrder != index {
            record.sortOrder = index
            record.updatedAt = .now
        }
        guard StoreActions.save(context, app: app) else { return }
        if source.count == 1, let from = source.first {
            Announcer.post(String(localized: "Posición \((destination > from ? destination - 1 : destination) + 1) de \(ordered.count)"))
        }
    }
}

/// Name and emoji. `list == nil` creates a list.
private struct ListEditorSheet: View {
    let list: SpendingList?
    let nextOrder: Int

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var records: [ListRecord]
    @State private var name: String
    @State private var emoji: String

    init(list: SpendingList?, nextOrder: Int) {
        self.list = list
        self.nextOrder = nextOrder
        _name = State(initialValue: list?.name ?? "")
        _emoji = State(initialValue: list?.emoji ?? "💼")
    }

    var body: some View {
        let validName = SpendingList.validName(name)
        EditorSheet(title: list == nil ? "Nueva lista" : "Editar lista", canSave: validName != nil) {
            if let validName { save(validName) }
        } content: {
            StylePreview(emoji: emoji)
            SettingsField(title: "Nombre") {
                SettingsNameField(placeholder: "Por ejemplo, Empresa", text: $name, maxLength: SpendingList.maxNameLength)
            }
            SettingsField(title: "Emoji") { EmojiPickerGrid(emoji: $emoji) }
        }
    }

    private func save(_ validName: String) {
        if let list {
            guard let record = records.first(where: { $0.id == list.id.rawValue }) else { return dismiss() }
            record.name = validName
            record.emoji = emoji
            record.updatedAt = .now
        } else {
            context.insert(ListRecord(SpendingList(id: .newCustom(), name: validName, emoji: emoji, sortOrder: nextOrder)))
        }
        guard StoreActions.save(context, app: app) else { return }
        app.play(.success)
        dismiss()
    }
}
