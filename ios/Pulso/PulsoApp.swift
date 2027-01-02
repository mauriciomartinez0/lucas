import PulsoCore
import SwiftData
import SwiftUI

@main
struct PulsoApp: App {
    @State private var app = AppModel()
    @State private var toasts = ToastCenter()

    init() {
        #if DEBUG
        if let screen = DemoData.screen {
            _app = State(initialValue: DemoData.makeApp(for: screen))
            return
        }
        #endif
        SharedStore.removeSpikeStore()
        AutomationCleanup.removeGmailCredentials()
        AutomationCleanup.cancelBackgroundRefresh()
        // Idempotent; a failure here only means defaults appear on the next launch.
        if let container = try? SharedStore.container() {
            try? StoreSeeder.prepare(container.mainContext)
        }
    }

    var body: some Scene {
        WindowGroup {
            StoreHost()
                .environment(app)
                .environment(toasts)
                .tint(Theme.ink)
        }
    }
}

/// Injects the current store; a new container (after erasing all data) rebuilds every view so no
/// query or context keeps pointing at the deleted store.
struct StoreHost: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if let container = app.container {
            RootView()
                .modelContainer(container)
                .id(ObjectIdentifier(container))
        } else {
            // The store could not be opened (damaged, or before the first unlock). Nothing is deleted.
            LoadErrorView { app.reopenStore() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { app.reopenStore() }
                }
        }
    }
}

/// The only screen, plus everything presented over it.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Preferences.hasSeenOnboardingKey) private var hasSeenOnboarding = false

    var body: some View {
        @Bindable var app = app
        HomeView()
            .toastHost()
            .sheet(item: $app.sheet) {
                guard app.opensVoiceAfterSheet else { return }
                app.opensVoiceAfterSheet = false
                app.isVoicePresented = true
            } content: { sheet in
                Group {
                    switch sheet {
                    case .entry(let request): EntrySheet(request: request)
                    case .voiceReview(let entry): VoiceReviewSheet(entry: entry)
                    case .lists: ListsSheet()
                    case .period: PeriodSheet()
                    case .settings(let route): SettingsSheet(route: route)
                    }
                }
                .tint(Theme.ink)
            }
            .fullScreenCover(isPresented: $app.isVoicePresented) {
                guard let next = app.sheetAfterVoice else { return }
                app.sheetAfterVoice = nil
                app.sheet = next
            } content: {
                VoiceEntryView()
            }
            .fullScreenCover(isPresented: $app.isOnboardingPresented) {
                OnboardingView {
                    hasSeenOnboarding = true
                    app.isOnboardingPresented = false
                }
            }
            .saveFailureAlert()
            .sensoryFeedback(trigger: app.haptic) { _, new in new?.feedback }
            .onOpenURL { app.handle(url: $0) }
            .onChange(of: scenePhase, initial: true) { _, phase in
                switch phase {
                case .active:
                    StoreActions.createDueRecurring(context: context)
                    #if DEBUG
                    if DemoData.screen != nil { break }
                    #endif
                    app.link.start()
                case .background: app.link.stop()
                default: break
                }
            }
            // Nothing that arrives is stored while a movement is being written; now it can be.
            .onChange(of: app.sheet == nil && !app.isVoicePresented) { _, isFree in
                if isFree { app.link.appDidSave() }
            }
            .onAppear {
                if !hasSeenOnboarding { app.isOnboardingPresented = true }
                #if DEBUG
                DemoData.showBanner(in: toasts)
                #endif
            }
    }
}
