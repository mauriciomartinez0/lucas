import PulsoCore
import SwiftData
import SwiftUI
import UIKit

/// Creates or edits a movement (docs/design/SPEC.md §3.2).
struct EntrySheet: View {
    let request: EntryRequest

    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Preferences.isAdvancedKey) private var isAdvanced = false

    @Query(sort: \CategoryRecord.sortOrder) private var categoryRecords: [CategoryRecord]
    @Query(sort: \ListRecord.sortOrder) private var listRecords: [ListRecord]
    @Query(sort: \AccountRecord.sortOrder) private var accountRecords: [AccountRecord]

    private enum Field: Hashable {
        case title, amount, tag
    }

    @FocusState private var focus: Field?
    @State private var title = ""
    @State private var input = AmountInput()
    @State private var kind = TransactionKind.expense
    @State private var date = Date.now
    @State private var frequency: RecurrenceFrequency?
    @State private var categoryID = DefaultCategories.otherID
    @State private var hasPickedCategory = false
    @State private var tags: [String] = []
    @State private var tagText = ""
    @State private var listID = ListID.personal
    @State private var accountID: AccountID?
    @State private var hasPickedAccount = false

    /// Movements that teach categories and tags; read once, when the screen opens.
    @State private var history: [CoreTransaction] = []
    /// Frequency of the rule that created the movement being edited.
    @State private var existingRule: RecurrenceFrequency?
    @State private var initialDraft: ManualEntryDraft?
    @State private var triedToSave = false
    @State private var didFailToSave = false
    @State private var isPickingCategory = false
    @State private var isPickingDate = false
    @State private var isConfirmingDiscard = false

    private var editedRecord: TransactionRecord? {
        if case .edit(let record) = request.mode { return record }
        return nil
    }

    private var draft: ManualEntryDraft {
        ManualEntryDraft(
            amount: input.money,
            kind: kind,
            date: date,
            merchant: title,
            note: editedRecord?.note,
            categoryID: categoryID,
            tags: TagEditing.adding(tagText, to: tags),
            listID: listID,
            accountID: accountID
        )
    }

    private var hasChanges: Bool {
        guard let initialDraft else { return false }
        // What was dictated is lost if the screen closes.
        if case .prefilled = request.mode { return true }
        var current = draft
        // A suggested category or account, or another date, is nothing to lose in a new movement.
        if editedRecord == nil {
            current.categoryID = initialDraft.categoryID
            current.accountID = initialDraft.accountID
            current.date = initialDraft.date
        }
        return current != initialDraft || (frequency != nil && editedRecord != nil)
    }

    private var errors: [ManualEntryError] {
        guard triedToSave else { return [] }
        return draft.validate(now: .now).map { $0 == .amountNotPositive && input.isEmpty ? .amountMissing : $0 }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                FloatingCircleButton(systemImage: "xmark", label: "Cerrar", action: close)
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, Theme.margin)

            GeometryReader { proxy in
                ScrollView {
                    fields
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
            }

            bottomBar
        }
        .background(Theme.background.ignoresSafeArea())
        .presentationDetents([Theme.fullSheet])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(36)
        .presentationBackground(Theme.background)
        .interactiveDismissDisabled(hasChanges)
        .onAppear(perform: setUp)
        .onChange(of: focus) { old, _ in
            if old == .title { moveAmountOutOfTitle() }
            if old == .tag { commitTag() }
        }
        .task(id: title) { await suggestCategory() }
        .onChange(of: kind) { applySuggestions() }
        .onChange(of: listID) { applySuggestedAccount() }
        .sheet(isPresented: $isPickingCategory) {
            CategoryPickerSheet(selection: categoryID) { id in
                categoryID = id
                hasPickedCategory = true
            }
        }
        .sheet(isPresented: $isPickingDate) {
            EntryDateSheet(date: $date)
        }
        .confirmationDialog(
            editedRecord == nil ? Text("¿Descartar este movimiento?") : Text("¿Descartar los cambios?"),
            isPresented: $isConfirmingDiscard,
            titleVisibility: .visible
        ) {
            Button("Descartar", role: .destructive) { dismiss() }
            Button("Seguir editando", role: .cancel) {}
        }
        .alert("No se pudo guardar", isPresented: $didFailToSave) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Intenta de nuevo. Si el problema sigue, reinicia la app.")
        }
    }

    // MARK: Fields

    private var fields: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                chips
                ScrollView(.horizontal, showsIndicators: false) { chips }
                    .scrollClipDisabled()
            }
            if existingRule != nil {
                Text("Aquí solo cambias este movimiento. Los siguientes se editan en Ajustes.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(.bottom, 6)
            }
            if errors.contains(.dateInFuture) { FieldError(error: .dateInFuture).padding(.bottom, 6) }

            TextField(text: $title, prompt: titlePrompt.foregroundStyle(Theme.inkTertiary), axis: .vertical) {
                Text("Descripción")
            }
            .font(Theme.font(28, .bold, relativeTo: .title))
            .foregroundStyle(Theme.ink)
            .lineLimit(1...3)
            .submitLabel(.next)
            .focused($focus, equals: .title)
            .accessibilityHint(Text(verbatim: errors.first { $0 == .merchantTooLong }?.message ?? ""))
            .onChange(of: title) { _, new in
                // A multi-line field adds the return key as text.
                guard new.contains(where: \.isNewline) else { return }
                title = new.split(whereSeparator: \.isNewline).joined(separator: " ")
                focus = .amount
            }
            if errors.contains(.merchantTooLong) { FieldError(error: .merchantTooLong).padding(.top, 2) }

            AmountField(input: $input, focus: $focus, field: .amount) { app.play(.warning) }
                .accessibilityHint(Text(verbatim: amountError?.message ?? ""))
                .padding(.top, 6)
            if let amountError { FieldError(error: amountError).padding(.top, 2) }

            Group {
                if accountRecords.isEmpty {
                    categoryButton
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            categoryButton
                            accountMenu
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            categoryButton
                            accountMenu
                        }
                    }
                }
            }
            .padding(.top, 18)
        }
    }

    private var amountError: ManualEntryError? {
        errors.first { [.amountMissing, .amountNotPositive, .amountInvalid, .amountTooLarge].contains($0) }
    }

    private var titlePrompt: Text {
        kind == .income ? Text("¿Qué recibiste?") : Text("¿En qué gastaste?")
    }

    private var chips: some View {
        HStack(spacing: 8) {
            Button {
                focus = nil
                isPickingDate = true
            } label: {
                EntryChipLabel(text: SpanishDates.mediumDay(CalendarDay(containing: date)))
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel(Text("Fecha"))
            .accessibilityValue(Text(verbatim: SpanishDates.mediumDay(CalendarDay(containing: date))))
            .accessibilityInputLabels([Text(verbatim: SpanishDates.mediumDay(CalendarDay(containing: date))), Text("Fecha")])

            if let existingRule {
                EntryChipLabel(text: existingRule.displayName, systemImage: "repeat", isMenu: false)
                    .accessibilityLabel(Text("Repetición"))
                    .accessibilityValue(Text(verbatim: existingRule.displayName))
            } else {
                Menu {
                    Picker("Repetición", selection: $frequency) {
                        Text("Una vez").tag(RecurrenceFrequency?.none)
                        ForEach(RecurrenceFrequency.allCases, id: \.self) {
                            Text(verbatim: $0.displayName).tag(RecurrenceFrequency?.some($0))
                        }
                    }
                } label: {
                    EntryChipLabel(text: frequency?.displayName ?? String(localized: "Una vez"))
                }
                .accessibilityLabel(Text("Repetición"))
                .accessibilityValue(Text(verbatim: frequency?.displayName ?? String(localized: "Una vez")))
                .accessibilityInputLabels([
                    Text(verbatim: frequency?.displayName ?? String(localized: "Una vez")), Text("Repetición"),
                ])
            }

            if listRecords.count > 1 {
                Menu {
                    Picker("Lista", selection: $listID) {
                        ForEach(listRecords.map(\.value)) {
                            Text(verbatim: $0.emoji + " " + $0.name).tag($0.id)
                        }
                    }
                } label: {
                    EntryChipLabel(text: listName)
                }
                .accessibilityLabel(Text("Lista"))
                .accessibilityValue(Text(verbatim: listName))
                .accessibilityInputLabels([Text(verbatim: listName), Text("Lista")])
            }

            // In simple mode it only shows up for income that was dictated or saved before, and with accounts:
            // their balance needs what comes in.
            if isAdvanced || kind == .income || !accountRecords.isEmpty {
                Menu {
                    Picker("Tipo", selection: $kind) {
                        Text("Gasto").tag(TransactionKind.expense)
                        Text("Ingreso").tag(TransactionKind.income)
                    }
                } label: {
                    EntryChipLabel(text: kind == .income ? String(localized: "Ingreso") : String(localized: "Gasto"))
                }
                .accessibilityLabel(Text("Tipo"))
                .accessibilityValue(kind == .income ? Text("Ingreso") : Text("Gasto"))
                .accessibilityInputLabels([kind == .income ? Text("Ingreso") : Text("Gasto"), Text("Tipo")])
            }
        }
    }

    private var listName: String {
        listRecords.first { $0.id == listID.rawValue }?.name ?? SpendingList.personal.name
    }

    private var category: SpendingCategory { CategoryLookup(categoryRecords.map(\.value))[categoryID] }

    private var categoryButton: some View {
        Button {
            focus = nil
            isPickingCategory = true
        } label: {
            EntryCapsuleLabel(emoji: category.emoji, text: category.name, systemImage: "chevron.right")
        }
        .buttonStyle(PressScaleStyle())
        .animation(.easeOut(duration: 0.2), value: categoryID)
        .accessibilityLabel(Text("Categoría"))
        .accessibilityValue(Text(verbatim: category.name))
        .accessibilityInputLabels([Text(verbatim: category.name), Text("Categoría")])
    }

    private var account: Account? { accountRecords.first { $0.id == accountID?.rawValue }?.value }

    private var accountMenu: some View {
        let name = account?.name ?? String(localized: "Sin cuenta")
        let selection = Binding {
            accountID
        } set: { id in
            accountID = id
            hasPickedAccount = true
        }
        return Menu {
            Picker("Cuenta", selection: selection) {
                ForEach(accountRecords.map(\.value)) { account in
                    Text(verbatim: account.emoji + " " + account.name).tag(AccountID?.some(account.id))
                }
                Text("Sin cuenta").tag(AccountID?.none)
            }
        } label: {
            EntryCapsuleLabel(emoji: account?.emoji, text: name, systemImage: "chevron.down")
        }
        .accessibilityLabel(Text("Cuenta"))
        .accessibilityValue(Text(verbatim: name))
        .accessibilityInputLabels([Text(verbatim: name), Text("Cuenta")])
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        let suggestions = Tags.suggestions(from: history, prefix: tagText, excluding: tags)
        return VStack(spacing: 6) {
            if !suggestions.isEmpty {
                TagSuggestions(suggestions: suggestions) { tag in
                    tags = TagEditing.adding(tag, to: tags)
                    tagText = ""
                }
            }
            HStack(spacing: 8) {
                TagField(tags: $tags, text: $tagText, focus: $focus, field: .tag)
                if editedRecord != nil {
                    Button(action: delete) {
                        Image(systemName: "trash")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 48, height: 48)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.ink, lineWidth: 1.5))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressScaleStyle())
                    .accessibilityLabel(Text("Eliminar movimiento"))
                }
                Button(action: save) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.background)
                        .frame(width: 48, height: 48)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.primaryButton))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel(Text("Guardar"))
            }
            .padding(.horizontal, Theme.margin)
        }
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    // MARK: Actions

    private func setUp() {
        guard initialDraft == nil else { return }
        history = EntryContext.history(in: context)
        switch request.mode {
        case .new:
            listID = EntryContext.currentList(app.listID, among: listRecords)
            applySuggestedAccount()
            focus = .title
        case .prefilled(let entry):
            listID = EntryContext.currentList(app.listID, among: listRecords)
            title = entry.title
            if let amount = entry.amount { input = AmountInput(amount) }
            kind = entry.kind
            date = entry.date
            frequency = entry.frequency
            tags = entry.tags
            if let id = entry.categoryID {
                categoryID = id
                hasPickedCategory = true
            }
            accountID = entry.accountID
            hasPickedAccount = entry.accountID != nil
            applySuggestedAccount()
            focus = entry.amount == nil ? .amount : nil
        case .edit(let record):
            let value = record.value
            title = value.merchant ?? ""
            input = AmountInput(value.amount)
            kind = value.kind
            date = value.date
            categoryID = value.categoryID
            hasPickedCategory = true
            tags = value.tags
            listID = value.listID
            accountID = value.accountID
            hasPickedAccount = true
            existingRule = EntryContext.rule(of: value, in: context)?.frequency
        }
        initialDraft = draft
    }

    /// "Almuerzo 15 mil" typed as title: the amount goes to its field.
    private func moveAmountOutOfTitle() {
        guard editedRecord == nil, input.isEmpty else { return }
        let parsed = EntryParser.parse(title, history: history, accounts: accountRecords.map(\.value), now: .now)
        guard let amount = parsed.amount, parsed.isAmountCertain, amount.isPositive, amount <= ManualEntryDraft.maxAmount else { return }
        title = parsed.title
        input = AmountInput(amount)
        tags = Tags.normalized(tags + parsed.tags)
        if parsed.kind == .income { kind = .income }
        if frequency == nil { frequency = parsed.frequency }
        if let id = parsed.accountID, !hasPickedAccount {
            accountID = id
            hasPickedAccount = true
        }
        if CalendarDay(containing: parsed.date) != CalendarDay(containing: .now) { date = parsed.date }
    }

    private func suggestCategory() async {
        guard !hasPickedCategory || !hasPickedAccount, initialDraft != nil else { return }
        // Wait for a pause in typing.
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        applySuggestions()
    }

    private func applySuggestions() {
        applySuggestedCategory()
        applySuggestedAccount()
    }

    private func applySuggestedAccount() {
        guard !hasPickedAccount else { return }
        accountID = AccountLedger.suggestedAccount(
            for: title, kind: kind, listID: listID, history: history, accounts: accountRecords.map(\.value)
        )
    }

    private func applySuggestedCategory() {
        guard !hasPickedCategory else { return }
        let suggestion = EntryParser.suggestCategory(for: title, kind: kind, history: history)
        let isVisible = categoryRecords.contains { $0.id == suggestion?.rawValue && !$0.isHidden }
        categoryID = isVisible ? suggestion ?? DefaultCategories.otherID : DefaultCategories.otherID
    }

    private func commitTag() {
        guard !tagText.isEmpty else { return }
        tags = TagEditing.adding(tagText, to: tags)
        tagText = ""
    }

    private func close() {
        if hasChanges {
            focus = nil
            isConfirmingDiscard = true
        } else {
            dismiss()
        }
    }

    private func delete() {
        guard let editedRecord else { return }
        dismiss()
        StoreActions.delete(editedRecord, context: context, app: app, toasts: toasts)
    }

    private func save() {
        moveAmountOutOfTitle()
        applySuggestions()
        commitTag()
        triedToSave = true
        if let error = errors.first {
            app.play(.error)
            Announcer.post(error.message)
            switch error {
            case .amountMissing, .amountInvalid, .amountNotPositive, .amountTooLarge: focus = .amount
            case .merchantTooLong: focus = .title
            case .noteTooLong, .dateInFuture: focus = nil
            }
            return
        }
        let isSaved = if let editedRecord { update(editedRecord) } else { insert() }
        if isSaved { dismiss() } else { didFailToSave = true }
    }

    private func insert() -> Bool {
        let isDictated = if case .prefilled = request.mode { true } else { false }
        guard let transaction = draft.makeTransaction(source: isDictated ? .voice : .manual, now: .now) else { return false }
        return EntryContext.add(transaction, frequency: frequency, category: category, context: context, app: app, toasts: toasts)
    }

    private func update(_ record: TransactionRecord) -> Bool {
        let draft = draft
        var value = record.value
        value.amount = draft.amount
        value.kind = draft.kind
        value.date = draft.date
        value.merchant = draft.normalizedMerchant
        value.categoryID = draft.categoryID
        value.tags = Tags.normalized(draft.tags)
        value.listID = draft.listID
        value.accountID = draft.accountID
        value.status = .confirmed
        record.apply(value, now: .now)
        // Bitácora may have deleted it while it was open here; what the user just saved counts.
        record.deletedAt = nil
        if let frequency {
            // The movement becomes the first one of a new rule.
            let rule = RecurringRule(
                amount: value.amount,
                kind: value.kind,
                merchant: value.merchant,
                categoryID: value.categoryID,
                tags: value.tags,
                listID: value.listID,
                accountID: value.accountID,
                frequency: frequency,
                start: value.date
            )
            context.insert(RecurringRecord(rule))
            record.externalID = Recurrence.externalID(ruleID: rule.id, day: CalendarDay(containing: rule.start))
        }
        guard StoreActions.save(context, app: nil) else { return false }
        if frequency != nil { StoreActions.createDueRecurring(context: context) }
        app.play(.success)
        return true
    }
}

/// What the entry screens read from the store.
@MainActor
enum EntryContext {
    /// Recent movements of every list, newest first.
    static func history(in context: ModelContext) -> [CoreTransaction] {
        var descriptor = FetchDescriptor<TransactionRecord>(
            predicate: RecordQueries.activeTransactions,
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        descriptor.fetchLimit = 2_000
        return ((try? context.fetch(descriptor)) ?? []).map(\.value)
    }

    /// The list on screen, or Personal if it no longer exists.
    static func currentList(_ id: ListID, among records: [ListRecord]) -> ListID {
        records.contains { $0.id == id.rawValue } ? id : .personal
    }

    static func accounts(in context: ModelContext) -> [Account] {
        let records = try? context.fetch(FetchDescriptor<AccountRecord>(sortBy: [SortDescriptor(\.sortOrder)]))
        return (records ?? []).map(\.value)
    }

    /// The rule that created `transaction`, if it still exists.
    static func rule(of transaction: CoreTransaction, in context: ModelContext) -> RecurringRule? {
        guard let externalID = transaction.externalID,
              let rules = try? context.fetch(FetchDescriptor<RecurringRecord>()) else { return nil }
        return rules.first { externalID.hasPrefix(Recurrence.prefix(ruleID: $0.id)) }?.value
    }

    /// `StoreActions.add`, leaving the failure message to the sheet on screen (the app-level alert
    /// can't appear over it).
    static func add(
        _ transaction: CoreTransaction,
        frequency: RecurrenceFrequency?,
        category: SpendingCategory,
        context: ModelContext,
        app: AppModel,
        toasts: ToastCenter
    ) -> Bool {
        let isSaved = StoreActions.add(
            transaction, frequency: frequency, category: category, context: context, app: app, toasts: toasts
        )
        if !isSaved { app.saveFailed = false }
        return isSaved
    }
}

/// Outlined capsule for the category and the account.
private struct EntryCapsuleLabel: View {
    let emoji: String?
    let text: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 9) {
            if let emoji { Text(verbatim: emoji).font(.system(size: 20)) }
            Text(verbatim: text)
                .font(Theme.bodyBold)
                .contentTransition(.opacity)
            Image(systemName: systemImage).font(.system(size: 11, weight: .bold))
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 14)
        .frame(minHeight: 42)
        .background(Capsule().strokeBorder(Theme.ink, lineWidth: 1.5))
        .frame(minHeight: Theme.control)
        .contentShape(Capsule())
    }
}

/// "25 dic 2026 ⌄" on gray.
private struct EntryChipLabel: View {
    let text: String
    var systemImage: String?
    var isMenu = true

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 10, weight: .bold))
            }
            Text(verbatim: text)
                .font(Theme.font(12.5, .semibold, relativeTo: .caption))
                .lineLimit(1)
                .fixedSize()
            if isMenu {
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
        }
        .foregroundStyle(isMenu ? Theme.ink : Theme.inkSecondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.fill))
        .frame(minHeight: Theme.control)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Month calendar, up to today.
private struct EntryDateSheet: View {
    @Binding var date: Date
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "es_CO")
        calendar.timeZone = .bogota
        return calendar
    }()

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Fecha") { dismiss() }
            ScrollView {
                DatePicker("Fecha", selection: $date, in: ...max(.now, date), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    // The selected day has white text, which the light ink of dark mode would hide.
                    .tint(colorScheme == .dark ? Theme.coral : Theme.ink)
                    .environment(\.locale, Locale(identifier: "es_CO"))
                    .environment(\.calendar, Self.calendar)
                    .environment(\.timeZone, .bogota)
                    .padding(.horizontal, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .presentationDetents([.height(460), .large])
        .presentationCornerRadius(36)
        .presentationBackground(Theme.surface)
    }
}
