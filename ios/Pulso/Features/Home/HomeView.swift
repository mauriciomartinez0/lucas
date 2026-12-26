import PulsoCore
import SwiftData
import SwiftUI

/// The home screen (docs/design/SPEC.md §3.1): total, category bars and movements of one list and month.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Preferences.isAdvancedKey) private var isAdvanced = false

    @Query(filter: RecordQueries.activeTransactions, sort: \TransactionRecord.date, order: .reverse)
    private var records: [TransactionRecord]
    @Query(sort: \CategoryRecord.sortOrder) private var categoryRecords: [CategoryRecord]
    @Query(filter: RecordQueries.activeBudgets) private var budgetRecords: [BudgetRecord]
    @Query(sort: \ListRecord.sortOrder) private var listRecords: [ListRecord]
    @Query(sort: \AccountRecord.sortOrder) private var accountRecords: [AccountRecord]
    @Query private var transferRecords: [TransferRecord]

    /// Which bars the chart shows (advanced mode).
    @State private var kind: TransactionKind = .expense
    @State private var selectedCategory: CategoryID?
    @State private var search = HomeSearch.initial

    var body: some View {
        let content = makeContent()
        ScrollView {
            VStack(spacing: 0) {
                HomeTotal(content: content, kind: $kind, showCurrentMonth: showCurrentMonth)
                if !content.accounts.isEmpty && !content.isSearching {
                    HomeAccounts(balances: content.accounts) { app.sheet = .settings(.account($0)) }
                        .padding(.top, 10)
                        .transition(.opacity)
                }
                if content.showsBars {
                    HomeChart(
                        bars: content.bars,
                        categories: content.categories,
                        isColored: isAdvanced,
                        selection: content.category,
                        onTap: toggleCategory
                    )
                    .padding(.top, 20)
                    .transition(.opacity)
                }
                if content.groups.isEmpty {
                    emptyState(content)
                        .padding(.top, 48)
                } else {
                    HomeMovements(content: content, edit: edit, delete: delete)
                        .padding(.top, content.showsBars ? 40 : 32)
                }
            }
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) { header(content) }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HomeBottomBar(
                search: $search,
                suggestions: content.tagSuggestions,
                animation: spring,
                onAdd: { app.addMovement() },
                onVoice: { app.isVoicePresented = true }
            )
        }
        .background(Theme.background.ignoresSafeArea())
        .animation(spring, value: isAdvanced)
        .animation(spring, value: app.month)
        .animation(spring, value: app.listID)
        .animation(spring, value: kind)
        .onChange(of: app.month) { selectedCategory = nil }
        .onChange(of: app.listID) {
            selectedCategory = nil
            search = HomeSearch()
        }
        .onChange(of: kind) { selectedCategory = nil }
        .task(id: search.text + search.tags.joined(separator: " ")) {
            // Says how many results there are once typing pauses.
            guard UIAccessibility.isVoiceOverRunning, search.isActive, !search.isEmpty else { return }
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            let count = content.groups.reduce(0) { $0 + $1.transactions.count }
            Announcer.post(count == 0 ? String(localized: "Sin resultados") : MovementCount.text(count))
        }
        .onChange(of: isAdvanced) {
            kind = .expense
            selectedCategory = nil
        }
    }

    private var spring: Animation? { reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.18) }

    // MARK: Header

    private func header(_ content: HomeContent) -> some View {
        HStack(spacing: 8) {
            Button { app.sheet = .lists } label: {
                HStack(spacing: 6) {
                    Text(verbatim: content.list.name)
                        .font(Theme.bodyBold)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 16)
                .frame(minHeight: Theme.control)
                .background(FloatingSurface(Capsule()))
                .contentShape(Capsule())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel(Text("Lista: \(content.list.name)"))
            .accessibilityHint(Text("Cambia de lista"))
            .accessibilityShowsLargeContentViewer()
            Spacer(minLength: 8)
            FloatingCircleButton(systemImage: "calendar", label: "Periodo") { app.sheet = .period }
                .accessibilityValue(Text(verbatim: SpanishDates.monthYear(app.month)))
            FloatingCircleButton(systemImage: "gear", label: "Ajustes") { app.sheet = .settings() }
        }
        // The large content viewer covers bigger sizes; the header must stay on one line.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, Theme.margin)
        .padding(.top, 13)
        .background(alignment: .top) { HomeFade(edge: .top) }
    }

    // MARK: Empty states

    @ViewBuilder
    private func emptyState(_ content: HomeContent) -> some View {
        if content.isFiltering {
            EmptyState(emoji: "🔍", title: "Sin resultados", message: "Prueba con otra palabra o etiqueta.")
        } else if let id = content.category {
            // A budgeted category without spend.
            let category = content.categories[id]
            EmptyState(
                emoji: category.emoji,
                title: "Nada en \(category.name)",
                message: "No hay movimientos de esta categoría en el mes."
            )
        } else if app.month != Month(containing: .now) {
            EmptyState(
                emoji: "🗓️",
                title: "Nada en \(SpanishDates.monthName(app.month.month))",
                message: "No hay movimientos guardados en este mes."
            )
        } else if isAdvanced {
            EmptyState(
                emoji: "🌱",
                title: "Sin movimientos este mes",
                message: "Toca el micrófono o el + para agregar uno."
            )
        } else {
            EmptyState(
                emoji: "🌱",
                title: "Sin gastos este mes",
                message: "Toca el micrófono o el + para agregar uno."
            )
        }
    }

    // MARK: Actions

    private func showCurrentMonth() {
        app.month = Month(containing: .now)
    }

    private func toggleCategory(_ id: CategoryID) {
        app.play(.selection)
        withAnimation(spring) { selectedCategory = selectedCategory == id ? nil : id }
    }

    private func edit(_ id: UUID) {
        guard let record = records.first(where: { $0.id == id }) else { return }
        app.edit(record)
    }

    private func delete(_ id: UUID) {
        guard let record = records.first(where: { $0.id == id }) else { return }
        withAnimation(spring) {
            StoreActions.delete(record, context: context, app: app, toasts: toasts)
        }
    }

    // MARK: Data

    /// All derived data, computed once per body.
    private func makeContent() -> HomeContent {
        let lists = listRecords.map(\.value)
        let list = lists.first { $0.id == app.listID } ?? lists.first { $0.id == .personal } ?? .personal
        let transactions = records.lazy.filter { StoredList.id($0.listID) == list.id }.map(\.value)
        let inList = Array(transactions)
        let summary = HomeSummary(
            transactions: inList,
            budgets: isAdvanced ? budgetRecords.compactMap(\.value).filter { $0.listID == list.id } : [],
            month: app.month
        )
        let bars = summary.bars(isAdvanced ? kind : .expense)
        let isFiltering = search.isActive && !search.isEmpty
        let category = search.isActive ? nil : selectedCategory.flatMap { id in bars.contains { $0.id == id } ? id : nil }

        // Simple mode is only about spending. In advanced mode the list mixes both kinds, except while a
        // bar is selected: that bar counts one kind.
        let filter = TransactionFilter(
            month: isFiltering ? nil : app.month,
            categoryID: category,
            kind: isAdvanced ? (category == nil ? nil : kind) : .expense,
            tags: search.isActive ? search.tags : [],
            searchText: search.isActive ? search.text : ""
        )
        let groups = Analytics.dayGroups(filter.apply(inList))

        var spent = summary.spent
        var income = summary.income
        if isFiltering {
            spent = groups.reduce(.zero()) { $0.saturatingAdding($1.spent) }
            income = groups.reduce(.zero()) { $0.saturatingAdding($1.income) }
        }
        return HomeContent(
            list: list,
            month: app.month,
            isAdvanced: isAdvanced,
            isSearching: search.isActive,
            isFiltering: isFiltering,
            spent: spent,
            income: income,
            budget: summary.budget,
            bars: bars,
            category: category,
            categories: CategoryLookup(categoryRecords.map(\.value)),
            groups: groups,
            accounts: AccountLedger.balances(
                of: accountRecords.map(\.value),
                // Of every list: accounts are common to all of them.
                transactions: accountRecords.isEmpty ? [] : records.filter { $0.accountID != nil }.map(\.value),
                transfers: transferRecords.map(\.value)
            ),
            tagSuggestions: search.isActive
                ? Tags.suggestions(from: inList, prefix: search.text, excluding: search.tags) : []
        )
    }
}

/// What the home screen shows, already filtered and added up.
struct HomeContent {
    let list: SpendingList
    let month: Month
    let isAdvanced: Bool
    let isSearching: Bool
    /// Searching with text or tags: movements of all months, and their totals.
    let isFiltering: Bool
    let spent: Money
    let income: Money
    let budget: BudgetProgress?
    let bars: [CategoryBar]
    /// The bar that filters the list.
    let category: CategoryID?
    let categories: CategoryLookup
    let groups: [DayGroup]
    let accounts: [AccountBalance]
    let tagSuggestions: [String]

    var balance: Money { income.saturatingSubtracting(spent) }

    /// With a single account there is nothing to tell apart.
    func accountName(_ id: AccountID?) -> String? {
        accounts.count > 1 ? accounts.first { $0.id == id }?.account.name : nil
    }

    var showsBars: Bool {
        guard !isSearching, !bars.isEmpty else { return false }
        // A month without movements shows the empty state, not a row of unused budgets.
        return category != nil || !groups.isEmpty
    }
}

struct HomeSearch {
    var isActive = false
    var text = ""
    var tags: [String] = []

    @MainActor static var initial: HomeSearch {
        #if DEBUG
        if DemoData.screen == .search { return HomeSearch(isActive: true, tags: ["cine"]) }
        #endif
        return HomeSearch()
    }

    var isEmpty: Bool { tags.isEmpty && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

/// Content fades into the background behind the header and the bottom bar.
struct HomeFade: View {
    let edge: VerticalEdge

    var body: some View {
        // At the bottom the content stays visible between the buttons and only fades below them.
        LinearGradient(
            stops: [
                .init(color: Theme.background, location: 0),
                .init(color: Theme.background.opacity(0.9), location: edge == .top ? 0.6 : 0.3),
                .init(color: Theme.background.opacity(0), location: 1),
            ],
            startPoint: edge == .top ? .top : .bottom,
            endPoint: edge == .top ? .bottom : .top
        )
        .padding(edge == .top ? .bottom : .top, edge == .top ? -18 : -28)
        .ignoresSafeArea(edges: edge == .top ? .top : .bottom)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
