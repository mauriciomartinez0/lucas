import BitacoraLink
import PulsoCore
import SwiftData
import SwiftUI
import UIKit

/// Ajustes (docs/design/SPEC.md §3.4).
struct SettingsSheet: View {
    enum Route: Hashable {
        case accounts, account(AccountID), categories, budgets, recurring, importExport, bitacora, privacy
    }

    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Preferences.isAdvancedKey) private var isAdvanced = false
    @Query private var categories: [CategoryRecord]
    @Query(filter: RecordQueries.activeBudgets) private var budgets: [BudgetRecord]
    @Query private var rules: [RecurringRecord]
    @Query(sort: \AccountRecord.sortOrder) private var accounts: [AccountRecord]

    @State private var path: [Route]
    @State private var isIntroductionPresented = false
    @State private var isConfirmingErase = false
    @State private var isTypingConfirmation = false
    @State private var confirmationText = ""
    @State private var eraseFailed = false

    init(route: Route? = nil) {
        let path: [Route] = switch route {
        case nil: []
        // One account sits on top of the list of accounts.
        case .account(let id): [.accounts, .account(id)]
        case let route?: [route]
        }
        _path = State(initialValue: path)
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                SheetHeader(title: "Ajustes") { dismiss() }
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        modeCard
                        pages
                        eraseRow
                        footer
                    }
                    .padding(.horizontal, Theme.contentMargin)
                    .padding(.top, 14)
                    .padding(.bottom, 24)
                }
            }
            .background(Theme.surface.ignoresSafeArea())
            .background(SwipeBackEnabler())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .accounts: AccountsView()
                case .account(let id): AccountDetailView(id: id)
                case .categories: CategoriesView()
                case .budgets: BudgetsView()
                case .recurring: RecurringView()
                case .importExport: ImportExportView()
                case .bitacora: BitacoraView()
                case .privacy: PrivacyView()
                }
            }
        }
        // The home screen's banner is behind this sheet.
        .toastHost()
        .saveFailureAlert()
        .settingsSheetStyle()
        .presentationDetents([Theme.fullSheet])
        .presentationDragIndicator(.hidden)
        .fullScreenCover(isPresented: $isIntroductionPresented) {
            OnboardingView { isIntroductionPresented = false }
        }
    }

    // MARK: Sections

    private var modeCard: some View {
        Toggle(isOn: $isAdvanced) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Modo avanzado")
                    .font(Theme.bodyBold)
                    .foregroundStyle(Theme.ink)
                Text("Agrega ingresos, balance, presupuestos y colores. Apagado, solo ves lo que gastas.")
                    .font(Theme.font(13, relativeTo: .footnote))
                    .foregroundStyle(Theme.inkSecondary)
            }
        }
        .tint(Theme.green)
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.fill))
    }

    private var pages: some View {
        VStack(spacing: 20) {
            link(
                .accounts, emoji: "💳", title: "Cuentas",
                subtitle: accounts.isEmpty
                    ? Text("Tus bancos, tarjetas y efectivo")
                    : Text(verbatim: accounts.map(\.name).joined(separator: ", "))
            )
            link(.categories, emoji: "🗂️", title: "Categorías", subtitle: visibleCategories == 1 ? Text("1 visible") : Text("\(visibleCategories) visibles"))
            if isAdvanced {
                link(
                    .budgets, emoji: "🎯", title: "Presupuestos",
                    subtitle: hasBudgets ? Text("Límites por categoría") : Text("Ponle un límite a una categoría")
                )
            }
            link(
                .recurring, emoji: "🔁", title: "Movimientos recurrentes",
                subtitle: activeRules
            )
            link(
                .importExport, emoji: "📦", title: "Importar y exportar",
                subtitle: Text("Guarda una copia o trae tus datos")
            )
            link(
                .bitacora, emoji: "📓", title: "Bitácora",
                subtitle: Text(verbatim: LinkTexts.status(app.link.status, lastSyncAt: app.link.lastSyncAt))
            )
            SettingsRow(
                emoji: "🇨🇴", title: Text("Moneda"),
                subtitle: Text("Peso colombiano (COP), la única por ahora")
            )
            .accessibilityElement(children: .combine)
            link(.privacy, emoji: "🔒", title: "Cómo protegemos tus datos", subtitle: nil)
            Button {
                isIntroductionPresented = true
            } label: {
                SettingsRow(emoji: "👋", title: Text("Ver introducción")) { RowChevron() }
            }
            .buttonStyle(PressScaleStyle())
        }
    }

    private func link(_ route: Route, emoji: String, title: LocalizedStringKey, subtitle: Text?) -> some View {
        NavigationLink(value: route) {
            SettingsRow(emoji: emoji, title: Text(title), subtitle: subtitle) { RowChevron() }
        }
        .buttonStyle(PressScaleStyle())
    }

    private var eraseRow: some View {
        Button {
            isConfirmingErase = true
        } label: {
            SettingsRow(emoji: "🗑️", title: Text("Borrar todos los datos"), titleColor: Theme.negativeText)
        }
        .buttonStyle(PressScaleStyle())
        .confirmationDialog("¿Borrar todos los datos?", isPresented: $isConfirmingErase, titleVisibility: .visible) {
            Button("Continuar", role: .destructive) {
                confirmationText = ""
                isTypingConfirmation = true
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se eliminan de este iPhone todos tus movimientos, cuentas, listas, presupuestos, recurrentes y categorías propias. No se puede deshacer.")
                + (app.link.status == .signedOut ? Text(verbatim: "") : Text(" También se cierra la conexión con Bitácora, que conserva lo que ya tiene."))
        }
        .alert("Confirma que quieres borrar todo", isPresented: $isTypingConfirmation) {
            TextField("BORRAR", text: $confirmationText)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Button("Borrar todo", role: .destructive, action: eraseAll)
                .disabled(!confirmationMatches)
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Escribe BORRAR para confirmar.")
        }
        .alert("No se pudieron borrar los datos", isPresented: $eraseFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Reinicia la app e intenta de nuevo.")
        }
    }

    private var footer: some View {
        VStack(spacing: 4) {
            Text(verbatim: "\(Brand.name) \(versionText)")
                .font(Theme.captionBold)
                .contextMenu {
                    Button {
                        UIPasteboard.general.string = versionText
                    } label: {
                        Label("Copiar versión", systemImage: "doc.on.doc")
                    }
                }
            Text("Tipografía Nunito, con licencia SIL Open Font License.")
                .font(Theme.caption)
            if !SharedStore.usesAppGroup {
                Text("El widget no puede leer tus datos en esta instalación: falta el App Group.")
                    .font(Theme.caption)
            }
        }
        .foregroundStyle(Theme.inkSecondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    // MARK: Values

    private var visibleCategories: Int { categories.count { !$0.isHidden } }

    private var activeRules: Text {
        switch rules.count {
        case 0: Text("Ninguno")
        case 1: Text("1 activo")
        default: Text("\(rules.count) activos")
        }
    }

    private var hasBudgets: Bool { budgets.contains { StoredList.id($0.listID) == app.listID } }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }

    private var confirmationMatches: Bool {
        confirmationText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "BORRAR"
    }

    private func eraseAll() {
        guard confirmationMatches else { return }
        confirmationText = ""
        guard StoreActions.eraseAll(app: app) else {
            eraseFailed = true
            return
        }
        // The views are rebuilt for the new store; this sheet must not come back with them.
        app.sheet = nil
        app.play(.success)
        toasts.show(String(localized: "Se borraron todos los datos"))
    }
}

/// "Cómo protegemos tus datos".
private struct PrivacyView: View {
    var body: some View {
        SettingsPage(title: "Tus datos") {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    block(
                        "Se quedan en tu iPhone",
                        "No necesitas registrarte. Si usas la copia de seguridad de iCloud, Apple los incluye en ella."
                    )
                    block(
                        "Solo salen si conectas Bitácora",
                        "Es opcional. Entonces la lista Personal, las categorías, los recurrentes y el saldo de tus cuentas se guardan también en tu cuenta de Bitácora, en internet. Las demás listas no salen de aquí."
                    )
                    block(
                        "Tu voz tampoco sale",
                        "Cuando dictas un movimiento, el iPhone convierte tu voz en texto sin internet. El audio no se guarda."
                    )
                    block("Tú decides", "Puedes guardar una copia de tus datos o borrarlos todos cuando quieras desde Ajustes.")
                }
                .padding(.horizontal, Theme.contentMargin)
                .padding(.vertical, 12)
            }
        }
    }

    private func block(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.font(18, .bold)).foregroundStyle(Theme.ink)
            Text(text).font(Theme.body).foregroundStyle(Theme.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
