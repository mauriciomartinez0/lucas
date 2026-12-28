import PulsoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Ajustes → Importar y exportar: saves everything to a file, and brings the data of one of those files or of a
/// backup of Money Manager after showing what it would change.
struct ImportExportView: View {
    private enum Failure {
        case unknownFile, newerVersion, notSaved
    }

    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var plan: ImportPlan?
    @State private var isChoosingFile = false
    @State private var exported: ExportedFile?
    @State private var isExporting = false
    @State private var failure: Failure?

    var body: some View {
        SettingsPage(title: "Importar y exportar") {
            ScrollView {
                VStack(spacing: 20) {
                    if let plan {
                        if plan.isEmpty {
                            EmptyState(
                                emoji: "✅",
                                title: "Ya tienes todo",
                                message: "Ese archivo no trae nada que no esté en la app."
                            )
                        } else {
                            ImportSummary(plan: plan)
                        }
                    } else {
                        cards
                    }
                }
                .padding(.horizontal, Theme.contentMargin)
                .padding(.vertical, 12)
            }
            .safeAreaInset(edge: .bottom) {
                if let plan {
                    Group {
                        if plan.isEmpty {
                            SettingsPrimaryButton(title: "Listo") { self.plan = nil }
                        } else {
                            SettingsPrimaryButton(title: "Importar todo") { store(plan) }
                        }
                    }
                    .padding(.horizontal, Theme.contentMargin)
                    .padding(.vertical, 12)
                    .background(Theme.surface)
                }
            }
        }
        // The system doesn't know the ".mmbak" extension.
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure: failure = .unknownFile
            }
        }
        .alert(failureTitle, isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }) {
            Button("OK", role: .cancel) {}
        } message: {
            failureMessage
        }
        #if DEBUG
        .onAppear {
            if let url = DemoData.fileToImport { read(url) }
        }
        #endif
    }

    @ViewBuilder
    private var cards: some View {
        ActionCard(
            emoji: "📥",
            title: "Importar",
            text: "Trae los datos de una copia de \(Brand.name) o de Money Manager para iPhone (.mmbak). Verás un resumen antes de guardar.",
            button: "Elegir archivo"
        ) { isChoosingFile = true }
        ActionCard(
            emoji: "📤",
            title: "Exportar",
            text: "Guarda en un archivo una copia de todo: movimientos, cuentas, traslados, categorías, listas, presupuestos y recurrentes. La puedes importar aquí o en otro iPhone.",
            button: "Guardar copia",
            action: export
        )
        // On its own view: two file panels on the same one interfere.
        .fileExporter(
            isPresented: $isExporting, document: exported, contentType: .json, defaultFilename: ExportedFile.name(for: .now)
        ) { result in
            switch result {
            case .success:
                app.play(.success)
                toasts.show(String(localized: "Copia guardada"))
            case .failure:
                failure = .notSaved
            }
            exported = nil
        }
        Text("Los archivos se leen y se crean en tu iPhone. La copia no tiene contraseña: guárdala en un lugar privado, como iCloud Drive. Lo que dejes en la carpeta de \(Brand.name) se borra si borras la app.")
            .font(Theme.font(13, relativeTo: .footnote))
            .foregroundStyle(Theme.inkSecondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
    }

    private var failureTitle: LocalizedStringKey {
        failure == .notSaved ? "No se pudo guardar la copia" : "No se pudo leer el archivo"
    }

    private var failureMessage: Text {
        switch failure {
        case .newerVersion: Text("Esa copia es de una versión más nueva de \(Brand.name). Actualiza la app e intenta de nuevo.")
        case .notSaved: Text("Revisa que haya espacio e intenta de nuevo, o elige otra carpeta.")
        case .unknownFile, nil: Text("Elige una copia de \(Brand.name) (termina en .json) o de Money Manager para iPhone (termina en .mmbak).")
        }
    }

    private func read(_ url: URL) {
        do {
            plan = try ImportExportActions.plan(for: url, context: context)
        } catch AppBackup.ReadError.newerVersion {
            failure = .newerVersion
        } catch {
            failure = .unknownFile
        }
    }

    private func store(_ plan: ImportPlan) {
        guard ImportExportActions.apply(plan, context: context, app: app) else { return }
        app.play(.success)
        toasts.show(String(localized: "Listo: ya tienes tus datos"))
        dismiss()
    }

    private func export() {
        do {
            exported = ExportedFile(data: try ImportExportActions.backup(context).fileData())
            isExporting = true
        } catch {
            failure = .notSaved
        }
    }
}

/// A copy of the app's data on its way to Archivos.
private struct ExportedFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }

    /// "Lucas 2026-12-28".
    static func name(for date: Date) -> String {
        "\(Brand.name) \(date.formatted(Date.ISO8601FormatStyle(timeZone: .bogota).year().month().day()))"
    }
}

private struct ActionCard: View {
    let emoji: String
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    let button: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                EmojiCircle(emoji: emoji, tint: Theme.surface)
                Text(title)
                    .font(Theme.font(18, .bold))
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(text)
                .font(Theme.font(15))
                .foregroundStyle(Theme.inkSecondary)
            SettingsPrimaryButton(title: button, action: action)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.fill))
    }
}
