import PulsoCore
import SwiftData
import SwiftUI

/// Ajustes → Categorías: tap to edit, hold and drag to reorder.
struct CategoriesView: View {
    private enum Editor: Identifiable {
        case new
        case edit(SpendingCategory)

        var id: String {
            switch self {
            case .new: "new"
            case .edit(let category): category.id.rawValue
            }
        }
    }

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \CategoryRecord.sortOrder) private var records: [CategoryRecord]
    @State private var editor: Editor?

    var body: some View {
        let visible = records.filter { !$0.isHidden }
        let hidden = records.filter(\.isHidden)

        SettingsPage(title: "Categorías") {
            OutlinedCircleButton(systemImage: "plus", label: "Agregar categoría") { editor = .new }
        } content: {
            List {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, record in
                    row(record) { DragHandle() }
                        .moveActions(
                            up: index == 0 ? nil : { move(visible, hidden, from: [index], to: index - 1) },
                            down: index == visible.count - 1 ? nil : { move(visible, hidden, from: [index], to: index + 2) }
                        )
                }
                .onMove { move(visible, hidden, from: $0, to: $1) }
                .sheetListRow()

                if !hidden.isEmpty {
                    Section {
                        ForEach(hidden) { record in
                            row(record) {
                                Image(systemName: "eye.slash")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(Theme.inkSecondary)
                                    .accessibilityHidden(true)
                            }
                        }
                        .sheetListRow()
                    } header: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ocultas").font(Theme.font(18, .bold)).foregroundStyle(Theme.ink)
                            Text("No aparecen al registrar, pero tus movimientos anteriores las conservan.")
                                .font(Theme.font(13, relativeTo: .footnote))
                                .foregroundStyle(Theme.inkSecondary)
                        }
                        .textCase(nil)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.contentMargin)
                        .background(Theme.surface)
                        .listRowInsets(EdgeInsets())
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                    }
                }
            }
            .sheetListStyle()
        }
        .sheet(item: $editor) { editor in
            switch editor {
            case .new: CategoryEditorSheet(category: nil)
            case .edit(let category): CategoryEditorSheet(category: category)
            }
        }
    }

    private func row(_ record: CategoryRecord, @ViewBuilder trailing: () -> some View) -> some View {
        let category = record.value
        return Button {
            editor = .edit(category)
        } label: {
            SettingsRow(
                emoji: category.emoji,
                tint: Theme.tint(category.colorHex),
                title: Text(verbatim: category.name),
                titleColor: category.isHidden ? Theme.inkSecondary : Theme.ink,
                trailing: trailing
            )
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityHint(Text("Edita la categoría"))
    }

    /// Reorders the visible categories; hidden ones keep their relative order after them.
    private func move(_ visible: [CategoryRecord], _ hidden: [CategoryRecord], from source: IndexSet, to destination: Int) {
        var ordered = visible
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, record) in (ordered + hidden).enumerated() where record.sortOrder != index {
            record.sortOrder = index
            record.updatedAt = .now
        }
        guard StoreActions.save(context, app: app) else { return }
        if source.count == 1, let from = source.first {
            Announcer.post(String(localized: "Posición \((destination > from ? destination - 1 : destination) + 1) de \(ordered.count)"))
        }
    }
}

/// Name, emoji, tint and visibility. `category == nil` creates one. It keeps a value, not the record,
/// so the view never reads a record that was just deleted.
private struct CategoryEditorSheet: View {
    let category: SpendingCategory?

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CategoryRecord.sortOrder) private var allRecords: [CategoryRecord]

    @State private var name: String
    @State private var emoji: String
    @State private var colorHex: String
    @State private var isHidden: Bool
    @State private var isConfirmingDelete = false

    init(category: SpendingCategory?) {
        self.category = category
        _name = State(initialValue: category?.name ?? "")
        _emoji = State(initialValue: category?.emoji ?? "💎")
        _colorHex = State(initialValue: category?.colorHex ?? DefaultCategories.Palette.sky)
        _isHidden = State(initialValue: category?.isHidden ?? false)
    }

    var body: some View {
        let issue = CategoryNameValidation.validate(
            name,
            among: allRecords.map(\.value),
            excluding: category?.id
        )
        EditorSheet(title: category == nil ? "Nueva categoría" : "Editar categoría", canSave: issue == nil, onSave: save) {
            StylePreview(emoji: emoji, tint: Theme.tint(colorHex))
            SettingsField(title: "Nombre") {
                SettingsNameField(placeholder: "Por ejemplo, Mascotas", text: $name, maxLength: CategoryNameValidation.maxLength)
                if issue == .duplicate {
                    Text("Ya existe una categoría con ese nombre.")
                        .font(Theme.font(13, relativeTo: .footnote))
                        .foregroundStyle(Theme.negativeText)
                        .onAppear { Announcer.post(String(localized: "Ya existe una categoría con ese nombre.")) }
                }
            }
            SettingsField(title: "Color") { TintPickerGrid(colorHex: $colorHex) }
            SettingsField(title: "Emoji") { EmojiPickerGrid(emoji: $emoji) }
            Toggle(isOn: $isHidden) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ocultar categoría").font(Theme.bodyBold).foregroundStyle(Theme.ink)
                    if category?.isDefault ?? false {
                        Text("Las categorías predeterminadas se pueden ocultar, pero no eliminar.")
                            .font(Theme.font(13, relativeTo: .footnote))
                            .foregroundStyle(Theme.inkSecondary)
                    }
                }
            }
            .tint(Theme.green)
            if let category, !category.isDefault {
                SettingsDeleteButton(title: "Eliminar categoría") { isConfirmingDelete = true }
                    .confirmationDialog(
                        Text("¿Eliminar \(category.name)?"),
                        isPresented: $isConfirmingDelete,
                        titleVisibility: .visible
                    ) {
                        Button("Eliminar categoría", role: .destructive) { delete(category.id) }
                        Button("Cancelar", role: .cancel) {}
                    } message: {
                        Text("Sus movimientos y recurrentes pasan a Otros. Sus presupuestos se eliminan.")
                    }
            }
        }
    }

    private func record(_ id: CategoryID) -> CategoryRecord? {
        allRecords.first { $0.id == id.rawValue }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let category {
            guard let record = record(category.id) else { return dismiss() }
            record.name = trimmed
            record.emoji = emoji
            record.colorHex = colorHex
            record.isHidden = isHidden
            record.updatedAt = .now
        } else {
            context.insert(CategoryRecord(SpendingCategory(
                id: .newCustom(),
                name: trimmed,
                emoji: emoji,
                colorHex: colorHex,
                isHidden: isHidden,
                sortOrder: (allRecords.map(\.sortOrder).max() ?? -1) + 1
            )))
        }
        guard StoreActions.save(context, app: app) else { return }
        app.play(.success)
        dismiss()
    }

    /// Custom categories only. Deleted movements are reassigned too, so undoing a delete still works.
    private func delete(_ categoryID: CategoryID) {
        guard let record = record(categoryID) else { return dismiss() }
        let id = categoryID.rawValue
        let other = DefaultCategories.otherID.rawValue
        let now = Date.now
        do {
            for transaction in try context.fetch(FetchDescriptor<TransactionRecord>(predicate: #Predicate { $0.categoryID == id })) {
                transaction.categoryID = other
                transaction.updatedAt = now
            }
            for rule in try context.fetch(FetchDescriptor<RecurringRecord>(predicate: #Predicate { $0.categoryID == id })) {
                rule.categoryID = other
                rule.updatedAt = now
            }
            let budgets = FetchDescriptor<BudgetRecord>(predicate: #Predicate { $0.categoryID == id && $0.deletedAt == nil })
            for budget in try context.fetch(budgets) {
                budget.deletedAt = now
                budget.updatedAt = now
            }
            context.delete(record)
        } catch {
            context.rollback()
            app.saveFailed = true
            return
        }
        guard StoreActions.save(context, app: app) else { return }
        app.play(.impact(weight: .medium))
        dismiss()
    }
}
