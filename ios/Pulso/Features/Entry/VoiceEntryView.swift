import PulsoCore
import SwiftData
import SwiftUI
import UIKit

/// Dictates a movement (docs/design/SPEC.md §3.3). The result opens in `app.sheetAfterVoice` once
/// this screen is gone.
struct VoiceEntryView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var dictation = Dictation()
    /// Changes to start listening again.
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 0) {
            if case .problem(let problem) = dictation.state {
                // Scrolls only when large text doesn't fit; the way out must stay reachable.
                GeometryReader { proxy in
                    ScrollView {
                        problemView(problem)
                            .padding(.horizontal, 32)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            } else {
                transcript
                    .padding(.horizontal, 32)
                    .frame(maxHeight: .infinity)
            }
            controls
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VoiceBackground())
        // Status bar and controls are drawn on dark colors in both appearances.
        .preferredColorScheme(.dark)
        .task(id: attempt) {
            #if DEBUG
            // The simulator has no on-device Spanish.
            if DemoData.screen == .voiceListening { return dictation.showSample() }
            #endif
            await letVoiceOverFinish()
            guard !Task.isCancelled else { return }
            await dictation.start(vocabulary: vocabulary())
        }
        .accessibilityAction(.magicTap) { Task { await finish() } }
        .accessibilityAction(.escape) { app.isVoicePresented = false }
        .onDisappear { dictation.stop() }
        .onChange(of: scenePhase) { _, phase in
            // The permission alerts only make the app inactive.
            if phase == .background { dictation.suspend() }
        }
        .onChange(of: dictation.state) { _, state in
            switch state {
            case .listening:
                app.play(.start)
            case .problem(let problem):
                Announcer.post(text(for: problem).title)
            default:
                break
            }
        }
    }

    private var transcript: some View {
        let isEmpty = dictation.transcript.isEmpty
        return Text(verbatim: isEmpty ? String(localized: "Cuéntame todo sobre tu movimiento") : dictation.transcript)
            .font(Theme.font(28, .semibold, relativeTo: .title))
            // The spec's 60 % falls under 3:1 on the coral area.
            .foregroundStyle(.white.opacity(isEmpty ? 0.75 : 1))
            .multilineTextAlignment(.center)
            .lineLimit(9)
            .minimumScaleFactor(0.6)
            .truncationMode(.head)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: dictation.transcript)
    }

    // MARK: Controls

    private var controls: some View {
        HStack {
            Button { app.isVoicePresented = false } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Theme.inkOnTint)
                    .frame(width: 52, height: 52)
                    .background {
                        Circle()
                            .fill(.white.opacity(0.38))
                            .strokeBorder(.white.opacity(0.35), lineWidth: 1)
                    }
                    .contentShape(Circle())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel(Text("Cerrar"))
            Spacer()
            if case .problem = dictation.state {} else {
                Button { Task { await finish() } } label: {
                    Group {
                        if dictation.state == .finishing {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "checkmark").font(.system(size: 22, weight: .semibold))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .background {
                        Circle()
                            .fill(Theme.voiceConfirm)
                            .strokeBorder(.white.opacity(0.35), lineWidth: 1)
                    }
                    .contentShape(Circle())
                }
                .buttonStyle(PressScaleStyle())
                .disabled(dictation.state == .preparing || dictation.state == .finishing)
                .accessibilityLabel(Text("Terminar"))
                .accessibilityHint(Text("Convierte lo que dijiste en un movimiento"))
            }
        }
        .frame(minHeight: 64)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }

    // MARK: Problems

    private func problemView(_ problem: Dictation.Problem) -> some View {
        let text = text(for: problem)
        return VStack(spacing: 10) {
            Text(verbatim: text.title)
                .font(Theme.font(28, .semibold, relativeTo: .title))
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: text.message)
                .font(Theme.font(17, .semibold))
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) {
                switch problem {
                case .microphoneDenied, .speechDenied:
                    capsuleButton("Abrir Ajustes", isProminent: true) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                case .unavailable, .interrupted, .noSpeech, .failed:
                    // "Unavailable" can be temporary: iOS downloads the language by itself.
                    capsuleButton("Intentar de nuevo", isProminent: problem != .unavailable) { attempt += 1 }
                }
                capsuleButton("Escribir", isProminent: problem == .unavailable) {
                    leave(for: .entry(EntryRequest(mode: .new)))
                }
            }
            .padding(.top, 16)
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
    }

    private func capsuleButton(_ title: LocalizedStringKey, isProminent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.bodyBold)
                .foregroundStyle(isProminent ? Theme.inkOnTint : .white)
                .padding(.horizontal, 24)
                .frame(minWidth: 190, minHeight: 50)
                .background {
                    Capsule()
                        .fill(.white.opacity(isProminent ? 1 : 0.16))
                        .strokeBorder(.white.opacity(0.45), lineWidth: 1)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
    }

    private func text(for problem: Dictation.Problem) -> (title: String, message: String) {
        switch problem {
        case .microphoneDenied:
            (String(localized: "Falta el permiso del micrófono"),
             String(localized: "Actívalo en Ajustes para dictar tus movimientos, o escríbelos."))
        case .speechDenied:
            (String(localized: "Falta el permiso de dictado"),
             String(localized: "Activa el reconocimiento de voz en Ajustes para dictar tus movimientos, o escríbelos."))
        case .unavailable:
            (String(localized: "El dictado no está disponible"),
             String(localized: "Tu iPhone no puede reconocer español sin enviar el audio a internet, y \(Brand.name) no lo envía. Puedes escribir el movimiento."))
        case .interrupted:
            (String(localized: "Se interrumpió el dictado"),
             String(localized: "Otra app o una llamada usó el micrófono."))
        case .noSpeech:
            (String(localized: "No te escuché"),
             String(localized: "Prueba con algo como “Almuerzo 15 mil”."))
        case .failed:
            (String(localized: "No pude escucharte"),
             String(localized: "Algo falló con el micrófono. Intenta de nuevo o escribe el movimiento."))
        }
    }

    // MARK: Actions

    /// Everything VoiceOver says while the microphone is on would end up in the movement.
    private func letVoiceOverFinish() async {
        guard UIAccessibility.isVoiceOverRunning else { return }
        let finished = Task {
            let announcements = NotificationCenter.default
                .notifications(named: UIAccessibility.announcementDidFinishNotification)
                .map { _ in true }
            for await _ in announcements { return }
        }
        Announcer.post(String(localized: "Habla cuando sientas la vibración. Al terminar, toca dos veces con dos dedos."))
        let limit = Task {
            try? await Task.sleep(for: .seconds(8))
            finished.cancel()
        }
        await withTaskCancellationHandler { await finished.value } onCancel: { finished.cancel() }
        limit.cancel()
    }

    private func finish() async {
        guard let text = await dictation.finish(), app.isVoicePresented else { return }
        let history = EntryContext.history(in: context)
        let accounts = EntryContext.accounts(in: context)
        var entry = EntryParser.parse(text, history: history, accounts: accounts, now: .now)
        if entry.accountID == nil {
            entry.accountID = AccountLedger.suggestedAccount(
                for: entry.title, kind: entry.kind, listID: app.listID, history: history, accounts: accounts
            )
        }
        let categories = (try? context.fetch(FetchDescriptor<CategoryRecord>())) ?? []
        if !categories.contains(where: { $0.id == entry.categoryID?.rawValue && !$0.isHidden }) { entry.categoryID = nil }
        leave(for: entry.amount == nil ? .entry(EntryRequest(mode: .prefilled(entry))) : .voiceReview(entry))
    }

    /// A sheet can't appear until this screen is gone.
    private func leave(for sheet: AppModel.Sheet) {
        app.sheetAfterVoice = sheet
        app.isVoicePresented = false
    }

    private func vocabulary() -> [String] {
        let categories = (try? context.fetch(FetchDescriptor<CategoryRecord>())) ?? []
        return EntryContext.accounts(in: context).map(\.name) + categories.map(\.name) + Tags.suggestions(from: EntryContext.history(in: context), limit: 40)
    }
}
