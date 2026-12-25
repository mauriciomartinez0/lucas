import Foundation

/// Tags are stored without "#", lowercase, without spaces ("#Comida fuera" → "comidafuera").
/// Accents are kept: "café" and "cafe" are different tags.
public enum Tags {
    public static let maxLength = 24
    public static let maxCount = 10

    /// `nil` when nothing valid is left. Keeps letters, digits, "-" and "_".
    public static func normalize(_ raw: String) -> String? {
        let kept = raw.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return kept.isEmpty ? nil : String(kept.prefix(maxLength))
    }

    /// Normalized, without repeats, at most `maxCount`.
    public static func normalized(_ raw: some Sequence<String>) -> [String] {
        var result: [String] = []
        for tag in raw.lazy.compactMap(normalize) where !result.contains(tag) {
            result.append(tag)
            if result.count == maxCount { break }
        }
        return result
    }

    /// "#cine"
    public static func display(_ tag: String) -> String { "#" + tag }

    /// Tags used in `transactions`, most used first, then alphabetically. `excluding` are left out and,
    /// when `prefix` is not empty, only tags that start with it are returned.
    public static func suggestions(
        from transactions: some Sequence<Transaction>,
        prefix: String = "",
        excluding: [String] = [],
        limit: Int = 12
    ) -> [String] {
        let start = normalize(prefix) ?? ""
        var uses: [String: Int] = [:]
        for tag in transactions.lazy.flatMap(\.tags) where tag.hasPrefix(start) && !excluding.contains(tag) {
            uses[tag, default: 0] += 1
        }
        return uses.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit).map(\.key)
    }
}
