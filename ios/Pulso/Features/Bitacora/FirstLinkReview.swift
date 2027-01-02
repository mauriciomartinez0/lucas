import BitacoraLink
import PulsoCore
import SwiftUI

/// What connecting would do, before anything is sent: what goes, what comes and what is the same in both apps.
struct FirstLinkReview: View {
    let first: FirstLink
    @Binding var choices: FirstLink.Choices

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            counts
            NavigationLink(value: SettingsSheet.Route.importExport) {
                SettingsRow(
                    emoji: "💾", title: Text("Guarda una copia antes"),
                    subtitle: Text("En Importar y exportar. Por si quieres volver atrás.")
                ) { RowChevron() }
            }
            .buttonStyle(PressScaleStyle())
            if !first.duplicates.isEmpty { duplicates }
            categories
        }
    }

    private var counts: some View {
        // Two that are different after all go and come.
        let different = choices.different.count
        return VStack(alignment: .leading, spacing: 10) {
            count(first.sending + different, "Van a Bitácora")
            count(first.receiving + different, "Llegan de Bitácora")
            if first.duplicates.count > different { count(first.duplicates.count - different, "Están en las dos y quedan como uno") }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.fill))
    }

    private func count(_ value: Int, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(text).font(Theme.font(13, relativeTo: .footnote)).foregroundStyle(Theme.inkSecondary)
            Text(verbatim: MovementCount.text(value)).font(Theme.font(20, .extraBold, relativeTo: .title3)).foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private var duplicates: some View {
        SettingsField(title: "¿Son el mismo movimiento?") {
            Text("Tienen el mismo monto y el mismo día. Apaga los que sean distintos.")
                .font(Theme.font(13, relativeTo: .footnote))
                .foregroundStyle(Theme.inkSecondary)
            LazyVStack(spacing: 18) {
                ForEach(first.duplicates) { duplicate in
                    Toggle(isOn: isSame(duplicate)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: "\(MoneyFormatter.spacedString(duplicate.movement.amount)) · \(day(duplicate.movement.date))")
                                .font(Theme.bodyBold)
                                .foregroundStyle(Theme.ink)
                            Text("Aquí: \(duplicate.movement.merchant ?? category(duplicate.movement.categoryID))")
                            Text("En Bitácora: \(duplicate.title ?? duplicate.categoryName ?? String(localized: "sin descripción"))")
                        }
                        .font(Theme.font(13, relativeTo: .footnote))
                        .foregroundStyle(Theme.inkSecondary)
                    }
                    .tint(Theme.green)
                }
            }
        }
    }

    private func isSame(_ duplicate: FirstLink.Duplicate) -> Binding<Bool> {
        Binding { !choices.different.contains(duplicate.id) } set: { isSame in
            if isSame { choices.different.remove(duplicate.id) } else { choices.different.insert(duplicate.id) }
        }
    }

    private func category(_ id: CategoryID) -> String { CategoryLookup(first.freeCategories)[id].name }

    private func day(_ date: Date) -> String { SpanishDates.mediumDay(CalendarDay(containing: date)) }

    // MARK: Categories

    private var categories: some View {
        SettingsField(title: "Categorías") {
            if !first.sharedCategories.isEmpty {
                Text("Se unen porque se llaman igual: \(first.sharedCategories.joined(separator: ", ")).")
                    .font(Theme.body)
                    .foregroundStyle(Theme.ink)
            }
            if !first.looseCategories.isEmpty {
                Text("Estas solo están en Bitácora. Si alguna es la misma que una de aquí, únelas: queda el nombre y el emoji de \(Brand.name).")
                    .font(Theme.font(13, relativeTo: .footnote))
                    .foregroundStyle(Theme.inkSecondary)
                ForEach(first.looseCategories) { loose in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: loose.name).font(Theme.bodyBold).foregroundStyle(Theme.ink)
                            Text(verbatim: MovementCount.text(loose.uses))
                                .font(Theme.font(13, relativeTo: .footnote))
                                .foregroundStyle(Theme.inkSecondary)
                        }
                        Spacer(minLength: 0)
                        picker(loose)
                    }
                    .frame(minHeight: Theme.control)
                }
            }
            if first.sharedCategories.isEmpty, first.looseCategories.isEmpty {
                Text("Las de \(Brand.name) pasan a Bitácora.").font(Theme.body).foregroundStyle(Theme.ink)
            }
        }
    }

    private func picker(_ loose: FirstLink.LooseCategory) -> some View {
        let joined = choices.joined[loose.id]
        // Each one of the app joins only one.
        let taken = Set(choices.joined.filter { $0.key != loose.id }.values)
        return Menu {
            Picker(selection: $choices.joined[loose.id]) {
                Text("Dejar aparte").tag(CategoryID?.none)
                ForEach(first.freeCategories.filter { !taken.contains($0.id) }) { category in
                    Text(verbatim: "\(category.emoji) \(category.name)").tag(CategoryID?.some(category.id))
                }
            } label: { Text(verbatim: loose.name) }
        } label: {
            HStack(spacing: 6) {
                if let joined { Text(verbatim: "\(CategoryLookup(first.freeCategories)[joined].emoji) \(category(joined))") } else { Text("Dejar aparte") }
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
            }
            .font(Theme.font(14, .bold, relativeTo: .subheadline))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: Theme.control)
            .background(Capsule().fill(Theme.fill))
        }
        .accessibilityLabel(Text(verbatim: loose.name))
    }
}
