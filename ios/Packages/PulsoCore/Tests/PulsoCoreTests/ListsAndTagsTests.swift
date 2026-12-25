import Foundation
import Testing
@testable import PulsoCore

@Suite("Lists and tags")
struct ListsAndTagsTests {
    @Test func lists() throws {
        #expect(SpendingList.personal.id == .personal)
        #expect(ListID.personal.rawValue == "default.personal")
        #expect(ListID.newCustom() != ListID.newCustom())
        #expect(try JSONDecoder().decode(ListID.self, from: JSONEncoder().encode(ListID.personal)) == .personal)
        #expect(SpendingList.validName("  Empresa ") == "Empresa")
        #expect(SpendingList.validName(" \n ") == nil)
        #expect(SpendingList.validName(String(repeating: "a", count: 24)) != nil)
        #expect(SpendingList.validName(String(repeating: "a", count: 25)) == nil)
    }

    @Test(arguments: [
        ("#Cine", "cine"), ("comida fuera", "comidafuera"), ("Café", "café"), ("año_2026-b", "año_2026-b"),
        ("##", nil), ("", nil), ("🍔", nil), (" a.b,c ", "abc"),
    ] as [(String, String?)])
    func normalize(raw: String, expected: String?) {
        #expect(Tags.normalize(raw) == expected)
    }

    @Test func normalizedList() {
        #expect(Tags.normalize(String(repeating: "a", count: 40))?.count == Tags.maxLength)
        #expect(Tags.normalized(["b", "#B", "", "a"]) == ["b", "a"])
        #expect(Tags.normalized((0..<20).map { "t\($0)" }).count == Tags.maxCount)
        #expect(Tags.display("cine") == "#cine")
        // Stored separated by spaces.
        #expect(Tags.normalized(["a b\tc\n"]) == ["abc"])
    }

    @Test func suggestions() {
        func tagged(_ tags: String...) -> Transaction {
            var t = tx(1, .expense, bogota(2026, 12, 1))
            t.tags = tags
            return t
        }
        let all = [tagged("cine", "ana"), tagged("cine"), tagged("bar"), tagged("cita")]
        #expect(Tags.suggestions(from: all) == ["cine", "ana", "bar", "cita"])
        #expect(Tags.suggestions(from: all, prefix: "#Ci") == ["cine", "cita"])
        #expect(Tags.suggestions(from: all, excluding: ["cine"]) == ["ana", "bar", "cita"])
        #expect(Tags.suggestions(from: all, limit: 1) == ["cine"])
        #expect(Tags.suggestions(from: [Transaction]()).isEmpty)
    }
}
