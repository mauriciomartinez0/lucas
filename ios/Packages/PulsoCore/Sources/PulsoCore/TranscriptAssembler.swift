/// Joins the partial results of live speech recognition. After a pause, some iOS versions start the text
/// over with only the new words; others keep the whole text.
public struct TranscriptAssembler: Sendable {
    private var previous = ""
    private var current = ""
    private var currentEnded = false

    public init() {}

    public var text: String { [previous, current].filter { !$0.isEmpty }.joined(separator: " ") }

    /// `endsUtterance`: the recognizer noticed a pause after `new`.
    public mutating func update(with new: String, endsUtterance: Bool) {
        if !new.isEmpty {
            if currentEnded, !Self.continues(current, new) { previous = text }
            current = new
            currentEnded = false
        }
        if endsUtterance { currentEnded = true }
    }

    /// `new` is `old` with more words, maybe with some rewritten ("quince mil" → "15 mil almuerzo"). When
    /// in doubt it is not: repeated words are easier to fix than lost ones.
    private static func continues(_ old: String, _ new: String) -> Bool {
        let old = words(old), new = words(new)
        guard new.count >= old.count else { return false }
        return zip(old, new).count { $0 == $1 } * 2 >= old.count
    }

    private static func words(_ text: String) -> [String] {
        text.split(separator: " ").compactMap { Dedupe.normalizeMerchant(String($0)) }
    }
}
