import BitacoraLink
import PulsoCore
import SwiftUI

/// Ajustes → Bitácora: signing in, the first connection and how the sync is going.
struct BitacoraView: View {
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts

    @State private var first: FirstLink?
    @State private var choices = FirstLink.Choices()
    @State private var email = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var failure: String?
    @State private var isConfirmingSignOut = false

    var body: some View {
        SettingsPage(title: "Bitácora") {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let first {
                        FirstLinkReview(first: first, choices: $choices)
                    } else {
                        switch app.link.status {
                        case .signedOut, .expired: signIn
                        case .unconfirmed: unconfirmed
                        case .idle, .syncing, .offline, .failed, .wrongDate: connected
                        }
                    }
                    if let failure {
                        Text(verbatim: failure)
                            .font(Theme.body)
                            .foregroundStyle(Theme.negativeText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, Theme.contentMargin)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                mainButton
                    .padding(.horizontal, Theme.contentMargin)
                    .padding(.vertical, 12)
                    .background(Theme.surface)
            }
        }
        .onAppear { if email.isEmpty { email = app.link.email ?? "" } }
        .confirmationDialog("¿Cerrar sesión?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
            Button("Cerrar sesión", role: .destructive) { Task { await app.link.signOut() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Tus datos se quedan en las dos apps y dejan de sincronizarse. Si vuelves a entrar, siguen donde iban.")
        }
    }

    @ViewBuilder
    private var mainButton: some View {
        if first != nil {
            button("Conectar", working: "Conectando…", action: connect)
        } else {
            switch app.link.status {
            case .signedOut, .expired:
                button("Entrar", working: "Entrando…", isEnabled: email.contains("@") && !password.isEmpty, action: enter)
            case .unconfirmed: button("Revisar y conectar", working: "Revisando…", action: review)
            case .syncing: button("Sincronizar ahora", working: "Sincronizando…", isEnabled: false) {}
            default: button("Sincronizar ahora", working: "Sincronizando…") { await app.link.syncNow() }
            }
        }
    }

    private func button(
        _ title: LocalizedStringKey, working: LocalizedStringKey, isEnabled: Bool = true, action: @escaping () async -> Void
    ) -> some View {
        SettingsPrimaryButton(title: isWorking ? working : title, isEnabled: isEnabled && !isWorking) {
            failure = nil
            isWorking = true
            Task {
                await action()
                isWorking = false
            }
        }
    }

    // MARK: Pages

    @ViewBuilder
    private var signIn: some View {
        if app.link.status == .expired {
            SettingsRow(emoji: "🔑", title: Text("Entra de nuevo"), subtitle: Text("La sesión terminó. Tus datos siguen aquí."))
        } else {
            VStack(alignment: .leading, spacing: 20) {
                SettingsRow(
                    emoji: "🔗", title: Text("Un gasto, las dos apps"),
                    subtitle: Text("Lo que anotas aquí aparece en Bitácora, y al revés. Es opcional.")
                )
                SettingsRow(
                    emoji: "🤫", title: Text("Solo la lista Personal"),
                    subtitle: Text("También van tus categorías, los recurrentes y el saldo de tus cuentas. Las demás listas se quedan aquí.")
                )
            }
        }
        SettingsField(title: "Tu cuenta de Bitácora") {
            field {
                TextField(text: $email, prompt: Text("Correo").foregroundStyle(Theme.inkSecondary)) { Text("Correo") }
                    .keyboardType(.emailAddress)
                    .textContentType(.username)
            }
            field {
                SecureField(text: $password, prompt: Text("Contraseña").foregroundStyle(Theme.inkSecondary)) { Text("Contraseña") }
                    .textContentType(.password)
            }
            Text("Es la misma con la que entras en Bitácora. Antes de compartir algo verás un resumen.")
                .font(Theme.font(13, relativeTo: .footnote))
                .foregroundStyle(Theme.inkSecondary)
        }
    }

    private func field(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .font(Theme.bodyBold)
            .foregroundStyle(Theme.ink)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.fill))
    }

    @ViewBuilder
    private var unconfirmed: some View {
        SettingsRow(
            emoji: "⏳", title: Text("Falta confirmar"),
            subtitle: Text("Ya entraste, pero todavía no se comparte nada. Revisa qué hay en las dos apps y conéctalas.")
        )
        account
    }

    @ViewBuilder
    private var connected: some View {
        SettingsRow(
            emoji: isInTrouble ? "⚠️" : "✅",
            title: Text(verbatim: LinkTexts.status(app.link.status, lastSyncAt: app.link.lastSyncAt)),
            subtitle: Text("Se sincroniza solo al abrir la app y después de cada cambio.")
        )
        .accessibilityElement(children: .combine)
        account
        Text("Se comparten la lista Personal, las categorías, los recurrentes y el saldo de tus cuentas. Si pasas un movimiento a otra lista, sale de Bitácora y sigue aquí.")
            .font(Theme.font(13, relativeTo: .footnote))
            .foregroundStyle(Theme.inkSecondary)
    }

    private var isInTrouble: Bool { [.offline, .failed, .wrongDate].contains(app.link.status) }

    private var account: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let email = app.link.email {
                SettingsRow(emoji: "👤", title: Text("Cuenta"), subtitle: Text(verbatim: email))
                    .accessibilityElement(children: .combine)
            }
            Button { isConfirmingSignOut = true } label: {
                SettingsRow(emoji: "🚪", title: Text("Cerrar sesión"), titleColor: Theme.negativeText)
            }
            .buttonStyle(PressScaleStyle())
            .disabled(isWorking)
        }
    }

    // MARK: Actions

    private func enter() async {
        await attempt {
            first = try await app.link.signIn(email: email, password: password)
            password = ""
            if first == nil { toasts.show(String(localized: "Conectado con Bitácora")) }
        }
    }

    private func review() async { await attempt { first = try await app.link.review() } }

    private func connect() async {
        guard let first else { return }
        await attempt {
            try await app.link.confirm(first, choices)
            self.first = nil
            choices = .init()
            app.play(.success)
            toasts.show(String(localized: "Conectado con Bitácora"))
        }
    }

    private func attempt(_ work: () async throws -> Void) async {
        do { try await work() } catch {
            failure = LinkTexts.error(error)
            app.play(.error)
            Announcer.post(LinkTexts.error(error))
        }
    }
}
