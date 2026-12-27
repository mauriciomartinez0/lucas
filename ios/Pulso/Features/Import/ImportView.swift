import PulsoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Ajustes → Traer datos: reads a backup of Money Manager, shows what it would change and stores it.
struct ImportView: View {
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var plan: ImportPlan?
    @State private var isChoosingFile = false
    @State private var readFailed = false

    var body: some View {
        SettingsPage(title: "Traer datos") {
            ScrollView {
                VStack(spacing: 24) {
                    if let plan, !plan.isEmpty {
                        ImportSummary(plan: plan)
                    } else {
                        introduction(isUpToDate: plan != nil)
                    }
                }
                .padding(.horizontal, Theme.contentMargin)
                .padding(.vertical, 12)
            }
            .safeAreaInset(edge: .bottom) { button }
        }
        // The system doesn't know the ".mmbak" extension.
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure: readFailed = true
            }
        }
        .alert("No se pudo leer el archivo", isPresented: $readFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Elige una copia de seguridad de Money Manager para iPhone. Su nombre termina en .mmbak.")
        }
        #if DEBUG
        .onAppear {
            if DemoData.screen == .importPreview { read(DemoData.backupURL) }
        }
        #endif
    }

    private func introduction(isUpToDate: Bool) -> some View {
        VStack(spacing: 0) {
            if isUpToDate {
                EmptyState(
                    emoji: "✅",
                    title: "Ya tienes todo",
                    message: "Ese archivo no trae nada que no esté en la app."
                )
            } else {
                EmptyState(
                    emoji: "📥",
                    title: "Trae tu historial de Money Manager",
                    message: "Haz una copia de seguridad en esa app, guárdala en Archivos y elígela aquí. Vienen tus movimientos, cuentas, categorías y traslados."
                )
            }
            Text("Antes de guardar verás un resumen. El archivo se lee en tu iPhone y no se envía a ningún lado.")
                .font(Theme.font(13, relativeTo: .footnote))
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
        }
    }

    private var button: some View {
        Group {
            if let plan, !plan.isEmpty {
                SettingsPrimaryButton(title: "Traer todo") { store(plan) }
            } else {
                SettingsPrimaryButton(title: "Elegir archivo") { isChoosingFile = true }
            }
        }
        .padding(.horizontal, Theme.contentMargin)
        .padding(.vertical, 12)
        .background(Theme.surface)
    }

    private func read(_ url: URL) {
        do {
            plan = try ImportActions.plan(for: url, context: context)
        } catch {
            plan = nil
            readFailed = true
        }
    }

    private func store(_ plan: ImportPlan) {
        guard ImportActions.apply(plan, context: context, app: app) else { return }
        app.play(.success)
        toasts.show(String(localized: "Listo: ya tienes tu historial"))
        dismiss()
    }
}

private struct ImportSummary: View {
    let plan: ImportPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            card
            VStack(spacing: 20) {
                if !plan.completed.isEmpty {
                    SettingsRow(
                        emoji: "🔗",
                        title: Text("\(plan.completed.count) ya estaban en la app"),
                        subtitle: Text("No se repiten: quedan con el título, el monto, la categoría y la cuenta de Money Manager.")
                    )
                }
                if !plan.transfers.isEmpty {
                    SettingsRow(
                        emoji: "🔄",
                        title: plan.transfers.count == 1 ? Text("1 traslado") : Text("\(plan.transfers.count) traslados"),
                        subtitle: Text("Entre tus cuentas. No son gastos ni ingresos.")
                    )
                }
                if !plan.categories.isEmpty {
                    SettingsRow(
                        emoji: "🗂️",
                        title: plan.categories.count == 1 ? Text("1 categoría nueva") : Text("\(plan.categories.count) categorías nuevas"),
                        subtitle: Text(verbatim: plan.categories.map(\.name).joined(separator: ", "))
                    )
                }
                if plan.alreadyImported > 0 {
                    SettingsRow(
                        emoji: "✅",
                        title: Text("\(plan.alreadyImported) ya los habías traído"),
                        subtitle: Text("Se quedan como están.")
                    )
                }
                if plan.skipped > 0 {
                    SettingsRow(
                        emoji: "⚠️",
                        title: plan.skipped == 1 ? Text("1 no se puede traer") : Text("\(plan.skipped) no se pueden traer"),
                        subtitle: Text("Están en otra moneda o no tienen un monto válido.")
                    )
                }
            }
            if !plan.balances.isEmpty {
                SettingsField(title: "Así quedan tus cuentas") {
                    VStack(spacing: 20) {
                        ForEach(plan.balances) { AccountRow(item: $0, showsChevron: false) }
                    }
                    Text("Las correcciones de saldo que hiciste en Money Manager van en el saldo inicial, no como gastos.")
                        .font(Theme.font(13, relativeTo: .footnote))
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
        }
    }

    private var card: some View {
        let count = plan.added.count + plan.completed.count
        return VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: MovementCount.text(count))
                .font(Theme.font(30, .extraBold, relativeTo: .title))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let dates = plan.dates {
                Text("Del \(day(dates.lowerBound)) al \(day(dates.upperBound))")
                    .font(Theme.font(13, relativeTo: .footnote))
                    .foregroundStyle(Theme.inkSecondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.fill))
        .accessibilityElement(children: .combine)
    }

    private func day(_ date: Date) -> String { SpanishDates.mediumDay(CalendarDay(containing: date)) }
}
