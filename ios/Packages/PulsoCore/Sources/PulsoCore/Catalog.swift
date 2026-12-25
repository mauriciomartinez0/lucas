import Foundation

// MARK: - Category style options (design spec §2)

/// A color the category editor offers, with its VoiceOver name.
public struct CategorySwatch: Sendable, Hashable, Identifiable {
    public let hex: String
    public let name: String
    public var id: String { hex }
}

public enum CategoryStyleOptions {
    /// The 11 default tints plus sky blue.
    public static let swatches: [CategorySwatch] = [
        .init(hex: DefaultCategories.Palette.groceries, name: "Lima"),
        .init(hex: DefaultCategories.Palette.restaurants, name: "Durazno"),
        .init(hex: DefaultCategories.Palette.transport, name: "Rosa claro"),
        .init(hex: DefaultCategories.Palette.home, name: "Arena"),
        .init(hex: DefaultCategories.Palette.utilities, name: "Crema"),
        .init(hex: DefaultCategories.Palette.health, name: "Coral claro"),
        .init(hex: DefaultCategories.Palette.entertainment, name: "Gris"),
        .init(hex: DefaultCategories.Palette.shopping, name: "Rosado"),
        .init(hex: DefaultCategories.Palette.education, name: "Azul"),
        .init(hex: DefaultCategories.Palette.transfers, name: "Menta"),
        .init(hex: DefaultCategories.Palette.other, name: "Lavanda"),
        .init(hex: DefaultCategories.Palette.sky, name: "Celeste"),
    ]

    /// Emoji the editor suggests; the user can also type any other one.
    public static let emoji: [String] = [
        "🥑", "🍔", "🚗", "🏠", "💡", "💊", "🎮", "🛍️", "📚", "💸", "📦", "☕️",
        "🍺", "🍕", "🛒", "🚌", "🚕", "⛽️", "✈️", "🏨", "🎁", "💎", "👕", "💄",
        "💇", "🏋️", "⚽️", "🎬", "🎵", "🌐", "📱", "💻", "🐶", "🌱", "👶", "🎓",
        "🦷", "🔧", "🏦", "💼", "💰", "🧾",
    ]

    public static func swatchName(forHex hex: String) -> String? {
        swatches.first { $0.hex.caseInsensitiveCompare(hex) == .orderedSame }?.name
    }

    /// The last emoji in `text`, or `nil`. For a text field that must hold exactly one emoji.
    public static func singleEmoji(in text: String) -> String? {
        text.last { character in
            guard let first = character.unicodeScalars.first else { return false }
            // Digits, "#" and "*" are emoji only with a variation selector or keycap.
            return first.properties.isEmojiPresentation
                || (first.properties.isEmoji && character.unicodeScalars.count > 1)
        }.map(String.init)
    }
}

/// Styles stored by versions before the emoji redesign, and what replaces them.
public enum LegacyCategoryStyle {
    private static let tints: [String: String] = [
        "#2E8540": DefaultCategories.Palette.groceries,
        "#D9480F": DefaultCategories.Palette.restaurants,
        "#1C6DD0": DefaultCategories.Palette.transport,
        "#8B5E34": DefaultCategories.Palette.home,
        "#B7791F": DefaultCategories.Palette.utilities,
        "#D6336C": DefaultCategories.Palette.health,
        "#7048E8": DefaultCategories.Palette.entertainment,
        "#9C36B5": DefaultCategories.Palette.shopping,
        "#0B7285": DefaultCategories.Palette.education,
        "#7A828A": DefaultCategories.Palette.transfers,
        "#6C757D": DefaultCategories.Palette.other,
        "#099268": DefaultCategories.Palette.sky,
    ]

    private static let emoji: [String: String] = [
        "cart.fill": "🛒", "fork.knife": "🍔", "bus.fill": "🚌", "house.fill": "🏠", "bolt.fill": "💡",
        "cross.case.fill": "💊", "popcorn.fill": "🎬", "bag.fill": "🛍️", "book.fill": "📚",
        "arrow.left.arrow.right": "💸", "square.grid.2x2.fill": "📦", "car.fill": "🚗", "fuelpump.fill": "⛽️",
        "airplane": "✈️", "gift.fill": "🎁", "pawprint.fill": "🐶", "figure.run": "🏋️", "tshirt.fill": "👕",
        "wifi": "🌐", "phone.fill": "📱", "creditcard.fill": "💰", "banknote.fill": "💰", "heart.fill": "💊",
        "gamecontroller.fill": "🎮", "cup.and.saucer.fill": "☕️", "wrench.and.screwdriver.fill": "🔧",
        "graduationcap.fill": "🎓", "stethoscope": "💊", "building.columns.fill": "🏦",
    ]

    /// The pastel tint for a stored color; colors that are not legacy ones are returned unchanged.
    public static func tint(for hex: String) -> String { tints[hex.uppercased()] ?? hex }

    /// The emoji for a category stored with an SF Symbol.
    public static func emoji(categoryID: CategoryID, symbolName: String) -> String {
        DefaultCategories.category(for: categoryID)?.emoji ?? emoji[symbolName] ?? "📦"
    }
}

// MARK: - Category ordering and validation

public enum CategoryOrdering {
    /// User order: `sortOrder`, then ID.
    public static func sorted(_ categories: some Sequence<SpendingCategory>) -> [SpendingCategory] {
        categories.sorted { $0.sortOrder != $1.sortOrder ? $0.sortOrder < $1.sortOrder : $0.id < $1.id }
    }
}

public enum CategoryNameIssue: String, Sendable, Hashable, CaseIterable {
    case empty
    case tooLong
    case duplicate
}

public enum CategoryNameValidation {
    public static let maxLength = 24

    /// Checks a category name after trimming. Duplicates compare case-, accent- and punctuation-insensitively
    /// against every other category (hidden ones included).
    public static func validate(
        _ name: String,
        among categories: some Sequence<SpendingCategory>,
        excluding id: CategoryID?
    ) -> CategoryNameIssue? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        guard trimmed.count <= maxLength else { return .tooLong }
        let key = Dedupe.normalizeMerchant(trimmed) ?? trimmed.lowercased()
        for other in categories where other.id != id {
            if (Dedupe.normalizeMerchant(other.name) ?? other.name.lowercased()) == key { return .duplicate }
        }
        return nil
    }
}

// MARK: - Filtering, search and suggestions

/// What the home list shows. All conditions must hold.
public struct TransactionFilter: Sendable, Hashable {
    /// `nil` = all lists.
    public var listID: ListID?
    /// `nil` = all months.
    public var month: Month?
    /// `nil` = all categories.
    public var categoryID: CategoryID?
    /// `nil` = expenses and income.
    public var kind: TransactionKind?
    /// Movements must have every one of these tags (normalized).
    public var tags: [String]
    public var searchText: String

    public init(
        listID: ListID? = nil,
        month: Month? = nil,
        categoryID: CategoryID? = nil,
        kind: TransactionKind? = nil,
        tags: [String] = [],
        searchText: String = ""
    ) {
        self.listID = listID
        self.month = month
        self.categoryID = categoryID
        self.kind = kind
        self.tags = tags
        self.searchText = searchText
    }

    public func matches(_ t: Transaction, timeZone: TimeZone = .bogota) -> Bool {
        matches(t, range: month?.range(in: timeZone), query: Dedupe.normalizeMerchant(searchText))
    }

    /// `range` and `query` are the same for every movement, and slow to compute.
    private func matches(_ t: Transaction, range: Range<Date>?, query: String?) -> Bool {
        if let listID, t.listID != listID { return false }
        if let range, !range.contains(t.date) { return false }
        if let categoryID, t.categoryID != categoryID { return false }
        if let kind, t.kind != kind { return false }
        guard tags.allSatisfy(t.tags.contains) else { return false }
        return query.map { TransactionSearch.matches(t, normalizedQuery: $0) } ?? true
    }

    public func apply(_ transactions: some Sequence<Transaction>, timeZone: TimeZone = .bogota) -> [Transaction] {
        let range = month?.range(in: timeZone)
        let query = Dedupe.normalizeMerchant(searchText)
        return transactions.filter { matches($0, range: range, query: query) }
    }
}

public enum TransactionSearch {
    /// Case-, accent- and punctuation-insensitive substring match on merchant, note and tags
    /// ("exito" finds "Éxito"). An empty query matches everything.
    public static func matches(_ t: Transaction, query: String) -> Bool {
        Dedupe.normalizeMerchant(query).map { matches(t, normalizedQuery: $0) } ?? true
    }

    static func matches(_ t: Transaction, normalizedQuery q: String) -> Bool {
        if let merchant = t.merchant.flatMap(Dedupe.normalizeMerchant), merchant.contains(q) { return true }
        if let note = t.note.flatMap(Dedupe.normalizeMerchant), note.contains(q) { return true }
        return t.tags.contains { Dedupe.normalizeMerchant($0)?.contains(q) ?? false }
    }
}

public struct MerchantSuggestion: Sendable, Hashable {
    /// As the user last wrote it.
    public let merchant: String
    /// Category of the most recent transaction with this merchant.
    public let categoryID: CategoryID
}

public enum MerchantSuggestions {
    /// Up to `limit` previously used merchants whose normalized name, or one of its words, starts with
    /// the query; most recently used first. Exact matches of the query are left out.
    public static func suggestions(
        for query: String,
        from transactions: some Sequence<Transaction>,
        limit: Int = 3
    ) -> [MerchantSuggestion] {
        guard limit > 0, let q = Dedupe.normalizeMerchant(query) else { return [] }
        let ordered = transactions.sorted { $0.date != $1.date ? $0.date > $1.date : $0.createdAt > $1.createdAt }
        var seen = Set<String>()
        var result: [MerchantSuggestion] = []
        for t in ordered {
            guard let merchant = t.merchant, let key = Dedupe.normalizeMerchant(merchant) else { continue }
            guard seen.insert(key).inserted else { continue }
            guard key != q, key.hasPrefix(q) || key.contains(" " + q) else { continue }
            result.append(MerchantSuggestion(merchant: merchant, categoryID: t.categoryID))
            if result.count == limit { break }
        }
        return result
    }
}
