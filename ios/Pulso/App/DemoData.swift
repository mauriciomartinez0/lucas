#if DEBUG
import PulsoCore
import SwiftData
import SwiftUI

/// Sample data and a starting screen for the CI screenshots: `-demo home-advanced`.
///
/// Debug builds only. The data lives in memory, so nothing the user stored is changed.
@MainActor
enum DemoData {
    enum Screen: String {
        case homeSimple = "home-simple"
        case homeAdvanced = "home-advanced"
        case search
        case entryNew = "entry-new"
        case entryEdit = "entry-edit"
        case voice
        case voiceListening = "voice-listening"
        case toast, undo
        case voiceReview = "voice-review"
        case lists
        case period
        case settings, categories, budgets, recurring
        case accounts, account
        case accountNew = "account-new"
        case transfer
        case importExport = "import-export"
        case bitacora
        case importPreview = "import"
        case importDone = "import-done"
        case copyPreview = "import-copy"
        case copyDone = "import-copy-done"
        case onboarding
    }

    /// `-demo <screen>` in the launch arguments.
    static let screen = UserDefaults.standard.string(forKey: "demo").flatMap(Screen.init(rawValue:))

    /// Where the CI puts a made-up backup of Money Manager (.github/scripts/demo_backup.sql).
    private static let backupURL = URL.documentsDirectory.appending(path: "demo.mmbak")
    /// The demo data, exported by the app itself.
    private static let copyURL = URL.temporaryDirectory.appending(path: "demo.json")

    /// What ImportExportView reads as soon as it appears.
    static var fileToImport: URL? {
        switch screen {
        case .importPreview: backupURL
        case .copyPreview: copyURL
        default: nil
        }
    }

    /// The app's state for `screen`, over an in-memory store.
    static func makeApp(for screen: Screen, now: Date = .now) -> AppModel {
        setPreferences(for: screen)
        let app = AppModel()
        do {
            let container = try makeContainer()
            fill(container.mainContext, now: now)
            try container.mainContext.save()
            app.container = container
        } catch {
            fatalError("Demo store: \(error)")
        }
        switch screen {
        // HomeView reads `.search` itself.
        case .homeSimple, .homeAdvanced, .search, .onboarding, .toast, .undo: break
        case .entryNew: app.addMovement()
        case .entryEdit:
            let records = try? app.container?.mainContext.fetch(FetchDescriptor<TransactionRecord>())
            if let record = records?.first(where: { $0.merchant == "Taxi al aeropuerto" }) { app.edit(record) }
        case .voice, .voiceListening: app.isVoicePresented = true
        case .voiceReview:
            app.sheet = .voiceReview(ParsedEntry(
                title: "Tacos afuera", amount: pesos(23_500), date: now,
                categoryID: DefaultCategories.restaurantsID, tags: ["cena"], accountID: debit
            ))
        case .lists: app.sheet = .lists
        case .period: app.sheet = .period
        case .settings: app.sheet = .settings()
        case .categories: app.sheet = .settings(.categories)
        case .budgets: app.sheet = .settings(.budgets)
        case .recurring: app.sheet = .settings(.recurring)
        // AccountsView opens the editors of the last two.
        case .accounts, .accountNew, .transfer: app.sheet = .settings(.accounts)
        case .account: app.sheet = .settings(.account(debit))
        case .importExport, .importPreview: app.sheet = .settings(.importExport)
        case .bitacora: app.sheet = .settings(.bitacora)
        case .importDone:
            if let context = app.container?.mainContext, let plan = try? ImportExportActions.plan(for: backupURL, context: context),
               ImportExportActions.apply(plan, context: context, app: app) {
                app.sheet = .settings(.accounts)
            }
        case .copyPreview, .copyDone:
            do {
                try moveToEmptyStore(app, importing: screen == .copyDone)
            } catch {
                fatalError("Export and import: \(error)")
            }
            if screen == .copyPreview { app.sheet = .settings(.importExport) }
        }
        return app
    }

    private static func makeContainer() throws -> ModelContainer {
        let schema = SharedStore.schema
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: configuration)
        try StoreSeeder.prepare(container.mainContext)
        return container
    }

    /// Exports the demo data and starts with an empty store, as in a new iPhone. After importing, stops the app
    /// unless everything is the same: the CI reports it as a crash.
    private static func moveToEmptyStore(_ app: AppModel, importing: Bool) throws {
        guard let old = app.container else { return }
        // Something of the user's own in what every app has.
        for record in try old.mainContext.fetch(FetchDescriptor<CategoryRecord>()) where record.id == DefaultCategories.educationID.rawValue {
            record.name = "Universidad"
            record.isHidden = true
        }
        let original = try ImportExportActions.backup(old.mainContext)
        try original.fileData().write(to: copyURL)
        let new = try makeContainer()
        app.container = new
        guard importing else { return }
        let plan = try ImportExportActions.plan(for: copyURL, context: new.mainContext)
        precondition(ImportExportActions.apply(plan, context: new.mainContext, app: app))
        let copy = try ImportExportActions.backup(new.mainContext)
        precondition(Set(copy.lists) == Set(original.lists))
        precondition(Set(copy.accounts) == Set(original.accounts))
        precondition(Set(copy.categories) == Set(original.categories))
        precondition(Set(copy.transactions) == Set(original.transactions) && copy.transactions.count == original.transactions.count)
        precondition(Set(copy.transfers) == Set(original.transfers))
        precondition(Set(copy.budgets) == Set(original.budgets))
        precondition(Set(copy.recurring) == Set(original.recurring))
        let again = try ImportExportActions.plan(for: copyURL, context: new.mainContext)
        precondition(again.isEmpty)
    }

    /// The banner of `screen`, if it is about one.
    static func showBanner(in toasts: ToastCenter) {
        switch screen {
        case .toast:
            let transaction = CoreTransaction(
                amount: pesos(23_500), date: .now, merchant: "Tacos afuera",
                categoryID: DefaultCategories.restaurantsID, tags: ["cena"]
            )
            let category = CategoryLookup(DefaultCategories.all)[transaction.categoryID]
            toasts.show("Movimiento guardado", saved: .init(category: category, transaction: transaction), seconds: 60)
        case .undo:
            toasts.show("Movimiento eliminado", seconds: 60) {}
        default:
            break
        }
    }

    /// Overrides for this process only (the argument domain is never written to disk).
    private static func setPreferences(for screen: Screen) {
        let defaults = UserDefaults.standard
        var values = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        values[Preferences.hasSeenOnboardingKey] = screen != .onboarding
        values[Preferences.isAdvancedKey] = screen != .homeSimple
        values[Preferences.listIDKey] = ListID.personal.rawValue
        defaults.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        defaults.setVolatileDomain(values, forName: UserDefaults.argumentDomain)
    }

    // MARK: Data

    private static let debit = AccountID(rawValue: "demo.debito")
    private static let savings = AccountID(rawValue: "demo.ahorros")

    private static func pesos(_ value: Int64) -> Money { Money(minorUnits: value * 100) }

    private static func fill(_ context: ModelContext, now: Date) {
        let month = Month(containing: now)

        /// `daysAgo` at the given time, but never before this month or after `now`.
        func date(_ daysAgo: Int, _ hour: Int) -> Date {
            let day = CalendarDay(containing: now).adding(days: -daysAgo).start().addingTimeInterval(Double(hour) * 3_600)
            return min(max(day, month.range().lowerBound.addingTimeInterval(Double(hour) * 60)), now)
        }

        func add(
            _ title: String, _ amount: Int64, _ category: CategoryID, _ date: Date, _ tags: [String] = [],
            kind: TransactionKind = .expense, list: ListID = .personal, externalID: String? = nil,
            account: AccountID? = debit
        ) {
            context.insert(TransactionRecord(CoreTransaction(
                amount: pesos(amount), kind: kind, date: date, merchant: title, categoryID: category,
                externalID: externalID, tags: tags, listID: list, accountID: account
            )))
        }

        // Expenses: 3.853.650, 218.650 over a budget of 3.635.000. Income: 7.500.000.
        let internetRule = UUID()
        add("Factura de agua", 123_000, DefaultCategories.utilitiesID, date(0, 9), ["casa"])
        add("Tacos afuera", 84_000, DefaultCategories.restaurantsID, date(0, 13), ["cena"])
        add("Noche de cine", 70_000, DefaultCategories.entertainmentID, date(1, 20), ["cine"])
        add("Compra de videojuego", 100_000, DefaultCategories.entertainmentID, date(1, 16), ["cine"])
        add("Mercado de la semana", 186_400, DefaultCategories.groceriesID, date(2, 11))
        add("Taxi al aeropuerto", 54_250, DefaultCategories.transportID, date(3, 6), ["viaje"])
        add("Zapatos", 329_000, DefaultCategories.shoppingID, date(3, 17), ["ropa"])
        add("Almuerzo con el equipo", 246_000, DefaultCategories.restaurantsID, date(4, 13), ["trabajo"])
        add("Energía", 486_000, DefaultCategories.utilitiesID, date(5, 10), ["casa"])
        add("Gasolina", 160_000, DefaultCategories.transportID, date(6, 8), ["carro"])
        add("Concierto", 395_000, DefaultCategories.entertainmentID, date(7, 21), ["musica"])
        add("Farmacia", 133_000, DefaultCategories.healthID, date(8, 18))
        add("Audífonos", 380_000, DefaultCategories.shoppingID, date(9, 15), ["trabajo"])
        add("Cena de cumpleaños", 312_000, DefaultCategories.restaurantsID, date(10, 20), ["cena"])
        add("Frutas y verduras", 82_000, DefaultCategories.groceriesID, date(11, 9))
        let internetDate = date(12, 8)
        add("Internet y celular", 189_000, DefaultCategories.utilitiesID, internetDate, ["casa"],
            externalID: Recurrence.externalID(ruleID: internetRule, day: CalendarDay(containing: internetDate)))
        add("Gas", 82_000, DefaultCategories.utilitiesID, date(13, 8), ["casa"])
        add("Camisa", 120_000, DefaultCategories.shoppingID, date(14, 12), ["ropa"])
        add("Café", 42_000, DefaultCategories.restaurantsID, date(15, 10))
        add("Administración", 280_000, DefaultCategories.utilitiesID, date(16, 9), ["casa"])
        add("Nómina", 7_000_000, DefaultCategories.transfersID, date(17, 7), ["trabajo"], kind: .income)
        add("Proyecto freelance", 500_000, DefaultCategories.otherID, date(18, 7), ["trabajo"], kind: .income)

        // Balances: Débito 4.502.350 and Ahorros 6.000.000.
        let balanceDate = month.range().lowerBound.addingTimeInterval(-3_600)
        context.insert(AccountRecord(Account(
            id: debit, name: "Débito", emoji: "💳", knownBalance: pesos(2_000_000), balanceDate: balanceDate, sortOrder: 0
        )))
        context.insert(AccountRecord(Account(
            id: savings, name: "Ahorros", emoji: "🐷", knownBalance: pesos(5_000_000), balanceDate: balanceDate, sortOrder: 1
        )))
        context.insert(TransferRecord(AccountTransfer(amount: pesos(1_000_000), from: debit, to: savings, date: date(1, 8))))

        // Earlier months, for the period grid.
        var earlier = month
        for (index, total) in [3_120_000, 2_745_000, 3_410_000, 2_980_000].enumerated() {
            earlier = earlier.previous
            let start = earlier.range().lowerBound
            add("Mercado", Int64(total) * 2 / 5, DefaultCategories.groceriesID, start.addingTimeInterval(864_000 + Double(index)))
            add("Arriendo", Int64(total) * 3 / 5, DefaultCategories.homeID, start.addingTimeInterval(432_000 + Double(index)))
        }

        let limits: [(CategoryID, Int64)] = [
            (DefaultCategories.utilitiesID, 1_000_000), (DefaultCategories.shoppingID, 900_000),
            (DefaultCategories.restaurantsID, 750_000), (DefaultCategories.entertainmentID, 500_000),
            (DefaultCategories.groceriesID, 250_000), (DefaultCategories.transportID, 160_000),
            (DefaultCategories.healthID, 75_000),
        ]
        for (category, limit) in limits {
            context.insert(BudgetRecord(Budget(categoryID: category, monthlyLimit: pesos(limit), startMonth: month)))
        }

        let company = ListID(rawValue: "demo.empresa")
        context.insert(ListRecord(SpendingList(id: company, name: "Empresa", emoji: "💼", sortOrder: 1)))
        add("Hosting", 96_000, DefaultCategories.utilitiesID, date(2, 9), list: company)
        add("Papelería", 48_000, DefaultCategories.shoppingID, date(4, 9), list: company)

        // Rules that owe nothing: otherwise opening the app would add movements and change the totals.
        func rule(_ id: UUID, _ title: String, _ amount: Int64, _ category: CategoryID, start: Date, kind: TransactionKind = .expense) {
            var rule = RecurringRule(
                id: id, amount: pesos(amount), kind: kind, merchant: title, categoryID: category,
                frequency: .monthly, start: start
            )
            rule.lastCreated = Recurrence.dueTransactions(of: rule, now: now).last?.date ?? start
            context.insert(RecurringRecord(rule))
        }
        rule(internetRule, "Internet y celular", 189_000, DefaultCategories.utilitiesID, start: internetDate)
        rule(UUID(), "Gimnasio", 120_000, DefaultCategories.healthID, start: date(1, 7))
        rule(UUID(), "Nómina", 7_000_000, DefaultCategories.transfersID, start: date(17, 7), kind: .income)
    }
}
#endif
