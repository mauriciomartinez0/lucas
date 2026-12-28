import Foundation

/// Identifier of a list ("Personal", "Empresa"…). User-created lists use a lowercase UUID string.
public struct ListID: RawRepresentable, Sendable, Hashable, Codable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }

    /// The list every movement belongs to unless another one is chosen. It can be renamed, not deleted.
    public static let personal = ListID(rawValue: "default.personal")

    public static func newCustom() -> ListID { ListID(rawValue: UUID().uuidString.lowercased()) }

    public init(from decoder: any Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// A separate set of movements, budgets and recurring rules. Categories are common to all lists.
public struct SpendingList: Sendable, Hashable, Codable, Identifiable {
    public static let maxNameLength = 24
    public static let personal = SpendingList(id: .personal, name: "Personal", emoji: "🤫", sortOrder: 0)

    public var id: ListID
    public var name: String
    public var emoji: String
    public var sortOrder: Int

    public init(id: ListID, name: String, emoji: String, sortOrder: Int) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.sortOrder = sortOrder
    }

    /// The trimmed name, or `nil` if it is empty or too long.
    public static func validName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.count > maxNameLength ? nil : trimmed
    }
}
