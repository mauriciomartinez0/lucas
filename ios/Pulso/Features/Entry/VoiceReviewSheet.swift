import PulsoCore
import SwiftData
import SwiftUI
import UIKit

/// Short confirmation of a dictated movement (docs/design/SPEC.md §3.3).
struct VoiceReviewSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \CategoryRecord.sortOrder) private var categoryRecords: [CategoryRecord]
    @Query(sort: \ListRecord.sortOrder) private var listRecords: [ListRecord]
    @Query private var accountRecords: [AccountRecord]

    @State private var entry: ParsedEntry
    @State private var height: CGFloat = 330
    @State private var isPickingCategory = false
    @State private var isEditingTags = false
    @State private var error: ManualEntryError?
    @State private var didFailToSave = false

    init(entry: ParsedEntry) {
        _entry = State(initialValue: entry)
    }

    private var category: SpendingCategory {
        CategoryLookup(categoryRecords.map(\.value))[entry.categoryID ?? DefaultCategories.otherID]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 2) {
                    Text(verbatim: entry.title.isEmpty ? category.name : entry.title)
                        .font(Theme.font(28, .extraBold, relativeTo: .title))
                        .lineLimit(3)
                        .minimumScaleFactor(0.7)
                    amount
                    if let details {
                        Text(verbatim: details)
                            .font(Theme.font(13, relativeTo: .footnote))
                            .foregroundStyle(Theme.inkSecondary)
                            .padding(.top, 4)
                    }
                    if let error { FieldError(error: error).padding(.top, 6) }
                }
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 56)

                ViewThatFits(in: .horizontal) {
                    chips
                    ScrollView(.horizontal, showsIndicators: false) { chips }
                }
                .padding(.top, 24)

                Button(action: save) {
                    Text("Guardar")
                        .font(Theme.font(17, .bold))
                        .foregroundStyle(Theme.background)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Capsule().fill(Theme.primaryButton))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressScaleStyle())
                .padding(.horizontal, Theme.margin)
                .padding(.top, 24)
            }
            .padding(.top, 40)
            .padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Theme.fill))
                    .frame(width: Theme.control, height: Theme.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel(Text("Descartar"))
            .padding(.top, 12)
            .padding(.trailing, 14)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(36)
        .presentationBackground(Theme.surface)
        .sheet(isPresented: $isPickingCategory) {
            CategoryPickerSheet(selection: category.id) { entry.categoryID = $0 }
        }
        .sheet(isPresented: $isEditingTags) {
            TagEditorSheet(tags: $entry.tags)
        }
        .alert("No se pudo guardar", isPresented: $didFailToSave) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Intenta de nuevo. Si el problema sigue, reinicia la app.")
        }
    }

    private var amount: some View {
        let value = entry.amount ?? .zero()
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: MoneyFormatter.numberString(value))
                .font(Theme.font(28, .extraBold, relativeTo: .title))
            Text(verbatim: "$")
                .font(Theme.font(24, .light, relativeTo: .title))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: MoneyFormatter.spokenString(value)))
    }

    private var accountName: String? { accountRecords.first { $0.id == entry.accountID?.rawValue }?.name }

    /// Whatever will be saved that the chips don't show: "Ingreso · 24 dic 2026 · Cada mes · Nequi".
    private var details: String? {
        let day = CalendarDay(containing: entry.date)
        var parts: [String] = []
        if entry.kind == .income { parts.append(String(localized: "Ingreso")) }
        if day != CalendarDay(containing: .now) { parts.append(SpanishDates.mediumDay(day)) }
        if let frequency = entry.frequency { parts.append(frequency.displayName) }
        if let accountName { parts.append(accountName) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var chips: some View {
        HStack(spacing: 6) {
            chip(fill: Theme.tagChip) { isEditingTags = true } label: {
                Image(systemName: "tag")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.tagIcon)
                    .scaleEffect(x: -1)
                Text(verbatim: entry.tags.isEmpty
                    ? String(localized: "Etiquetas")
                    : String(localized: "Etiquetas") + " · \(entry.tags.count)")
            }
            .accessibilityLabel(Text("Etiquetas"))
            .accessibilityValue(Text(verbatim: entry.tags.map(Tags.display).joined(separator: ", ")))

            chip(fill: Theme.tint(category.colorHex).opacity(0.25)) { isPickingCategory = true } label: {
                Text(verbatim: category.emoji).font(.system(size: 18))
                Text(verbatim: category.name)
            }
            .accessibilityLabel(Text("Categoría"))
            .accessibilityValue(Text(verbatim: category.name))
            .accessibilityInputLabels([Text(verbatim: category.name), Text("Categoría")])

            chip(fill: Theme.surface) {
                app.sheet = .entry(EntryRequest(mode: .prefilled(entry)))
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .bold))
                Text("Más")
            }
            .accessibilityLabel(Text("Más opciones"))
            .accessibilityInputLabels([Text("Más"), Text("Más opciones")])
        }
        .padding(.horizontal, Theme.margin)
    }

    private func chip(
        fill: Color,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> some View
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6, content: label)
                .font(Theme.font(14, .bold, relativeTo: .subheadline))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(minHeight: 40)
                .background {
                    Capsule().fill(fill).strokeBorder(Theme.outline, lineWidth: 1)
                }
                .frame(minHeight: Theme.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
    }

    private func save() {
        let draft = ManualEntryDraft(
            amount: entry.amount ?? .zero(),
            kind: entry.kind,
            date: entry.date,
            merchant: entry.title,
            categoryID: category.id,
            tags: entry.tags,
            listID: EntryContext.currentList(app.listID, among: listRecords),
            accountID: entry.accountID
        )
        guard let transaction = draft.makeTransaction(source: .voice, now: .now) else {
            error = draft.validate(now: .now).first
            app.play(.error)
            if let error { Announcer.post(error.message) }
            return
        }
        let isSaved = EntryContext.add(
            transaction, frequency: entry.frequency, category: category, context: context, app: app, toasts: toasts
        )
        if isSaved { dismiss() } else { didFailToSave = true }
    }
}

/// The tag field of the entry screen in its own small sheet.
private struct TagEditorSheet: View {
    @Binding var tags: [String]

    private enum Field: Hashable { case tag }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @FocusState private var focus: Field?
    @State private var text = ""
    @State private var history: [CoreTransaction] = []

    var body: some View {
        let suggestions = Tags.suggestions(from: history, prefix: text, excluding: tags)
        VStack(spacing: 14) {
            SheetHeader(title: "Etiquetas") { dismiss() }
            TagField(tags: $tags, text: $text, focus: $focus, field: .tag)
                .padding(.horizontal, Theme.contentMargin)
            if !suggestions.isEmpty {
                TagSuggestions(suggestions: suggestions) { tag in
                    tags = TagEditing.adding(tag, to: tags)
                    text = ""
                }
            }
            Spacer(minLength: 0)
        }
        .onAppear {
            history = EntryContext.history(in: context)
            focus = .tag
        }
        .onDisappear { tags = TagEditing.adding(text, to: tags) }
        .presentationDetents([.height(210), .large])
        .presentationCornerRadius(36)
        .presentationBackground(Theme.surface)
    }
}
