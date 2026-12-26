/// Default categories (es-CO) seeded on first launch.
///
/// IDs are stable strings and must never change: they are referenced by transactions,
/// budgets and sync. Names, emoji and colors may be restyled freely.
public enum DefaultCategories {
    public static let groceriesID: CategoryID = "default.mercado"
    public static let restaurantsID: CategoryID = "default.restaurantes"
    public static let transportID: CategoryID = "default.transporte"
    public static let homeID: CategoryID = "default.hogar"
    public static let utilitiesID: CategoryID = "default.servicios"
    public static let healthID: CategoryID = "default.salud"
    public static let entertainmentID: CategoryID = "default.entretenimiento"
    public static let shoppingID: CategoryID = "default.compras"
    public static let educationID: CategoryID = "default.educacion"
    public static let transfersID: CategoryID = "default.transferencias"
    /// Fallback for uncategorized transactions.
    public static let otherID: CategoryID = "default.otros"

    /// Pastel tints (docs/design/SPEC.md §2). The same tint is used in light and dark appearance,
    /// always with dark ink text on top. Change colors only here.
    public enum Palette {
        public static let groceries = "#E1F294"
        public static let restaurants = "#FDDBB5"
        public static let transport = "#FFD5D6"
        public static let home = "#EFE1C6"
        public static let utilities = "#FEF7E5"
        public static let health = "#FFCFC4"
        public static let entertainment = "#CBCAC6"
        public static let shopping = "#FED2DF"
        public static let education = "#CBE7FF"
        public static let transfers = "#CDEFD8"
        public static let other = "#E4DCF8"
        /// Extra swatch for custom categories only.
        public static let sky = "#C2EDFD"
    }

    /// All defaults in display order.
    public static let all: [SpendingCategory] = [
        make(groceriesID, "Mercado", "🥑", Palette.groceries, 0),
        make(restaurantsID, "Restaurantes", "🍔", Palette.restaurants, 1),
        make(transportID, "Transporte", "🚗", Palette.transport, 2),
        make(homeID, "Hogar", "🏠", Palette.home, 3),
        make(utilitiesID, "Servicios", "💡", Palette.utilities, 4),
        make(healthID, "Salud", "💊", Palette.health, 5),
        make(entertainmentID, "Entretenimiento", "🎮", Palette.entertainment, 6),
        make(shoppingID, "Compras", "🛍️", Palette.shopping, 7),
        make(educationID, "Educación", "📚", Palette.education, 8),
        make(transfersID, "Transferencias", "💸", Palette.transfers, 9),
        make(otherID, "Otros", "📦", Palette.other, 10),
    ]

    public static func category(for id: CategoryID) -> SpendingCategory? {
        all.first { $0.id == id }
    }

    private static func make(_ id: CategoryID, _ name: String, _ emoji: String, _ color: String, _ order: Int) -> SpendingCategory {
        SpendingCategory(id: id, name: name, emoji: emoji, colorHex: color, isDefault: true, isHidden: false, sortOrder: order)
    }
}
