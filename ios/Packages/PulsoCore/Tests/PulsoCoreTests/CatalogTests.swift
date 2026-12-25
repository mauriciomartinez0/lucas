import Foundation
import Testing
@testable import PulsoCore

@Suite("Catalog, ordering, filters")
struct CatalogTests {
    @Test func styleOptions() {
        #expect(CategoryStyleOptions.swatches.count == 12)
        #expect(Set(CategoryStyleOptions.swatches.map(\.hex)).count == 12)
        #expect(Set(CategoryStyleOptions.emoji).count == CategoryStyleOptions.emoji.count)
        for emoji in CategoryStyleOptions.emoji {
            #expect(CategoryStyleOptions.singleEmoji(in: emoji) == emoji)
        }
        // Every default style is offered by the editor.
        for category in DefaultCategories.all {
            #expect(CategoryStyleOptions.swatchName(forHex: category.colorHex) != nil)
            #expect(CategoryStyleOptions.emoji.contains(category.emoji))
        }
        #expect(CategoryStyleOptions.swatchName(forHex: "#e1f294") == "Lima")
        #expect(CategoryStyleOptions.swatchName(forHex: "#000000") == nil)
    }

    @Test(arguments: [
        ("🍔", "🍔"), ("abc🍔", "🍔"), ("🍔🚗", "🚗"), ("🍔 x", "🍔"), ("❤️", "❤️"), ("👨‍👩‍👧", "👨‍👩‍👧"), ("👍🏽", "👍🏽"), ("🇨🇴", "🇨🇴"),
        ("1️⃣", "1️⃣"), ("", nil), ("abc", nil), ("1", nil), ("#", nil), ("*", nil), ("ñ", nil), ("©", nil),
    ] as [(String, String?)])
    func singleEmoji(text: String, expected: String?) {
        #expect(CategoryStyleOptions.singleEmoji(in: text) == expected)
    }

    @Test func legacyStyles() {
        #expect(LegacyCategoryStyle.tint(for: "#2E8540") == DefaultCategories.Palette.groceries)
        #expect(LegacyCategoryStyle.tint(for: "#2e8540") == DefaultCategories.Palette.groceries)
        #expect(LegacyCategoryStyle.tint(for: "#099268") == DefaultCategories.Palette.sky)
        // New tints and unknown colors are left alone, so restyling twice is harmless.
        for swatch in CategoryStyleOptions.swatches {
            #expect(LegacyCategoryStyle.tint(for: swatch.hex) == swatch.hex)
        }
        #expect(LegacyCategoryStyle.tint(for: "#123456") == "#123456")

        #expect(LegacyCategoryStyle.emoji(categoryID: DefaultCategories.transportID, symbolName: "bus.fill") == "🚗")
        #expect(LegacyCategoryStyle.emoji(categoryID: "custom", symbolName: "pawprint.fill") == "🐶")
        #expect(LegacyCategoryStyle.emoji(categoryID: "custom", symbolName: "nope") == "📦")
    }

    @Test func categoryOrder() {
        var categories = Array(DefaultCategories.all.reversed())
        #expect(CategoryOrdering.sorted(categories) == DefaultCategories.all)
        // Same position: by ID.
        for index in categories.indices { categories[index].sortOrder = 0 }
        #expect(CategoryOrdering.sorted(categories).map(\.id) == categories.map(\.id).sorted())
    }

    @Test func nameValidation() {
        let all = DefaultCategories.all
        #expect(CategoryNameValidation.validate("  ", among: all, excluding: nil) == .empty)
        #expect(CategoryNameValidation.validate(String(repeating: "a", count: 25), among: all, excluding: nil) == .tooLong)
        #expect(CategoryNameValidation.validate(String(repeating: "a", count: 24), among: all, excluding: nil) == nil)
        #expect(CategoryNameValidation.validate("educacion", among: all, excluding: nil) == .duplicate)
        #expect(CategoryNameValidation.validate("Educación", among: all, excluding: DefaultCategories.educationID) == nil)
        #expect(CategoryNameValidation.validate("Mascotas", among: all, excluding: nil) == nil)
    }

    @Test func filterAndSearch() {
        let nov = month(2026, 11)
        let work = ListID.newCustom()
        var a = tx(10_000, .expense, bogota(2026, 11, 5), category: DefaultCategories.groceriesID, merchant: "Éxito Calle 80")
        a.tags = ["casa", "café"]
        var b = tx(20_000, .income, bogota(2026, 11, 6), category: DefaultCategories.transfersID, merchant: nil)
        b.note = "Nómina"
        b.listID = work
        var c = tx(30_000, .expense, bogota(2026, 10, 6), category: DefaultCategories.groceriesID, merchant: "D1")
        c.tags = ["casa"]
        let all = [a, b, c]

        #expect(TransactionFilter().apply(all) == all)
        #expect(TransactionFilter(month: nov).apply(all) == [a, b])
        #expect(TransactionFilter(listID: .personal).apply(all) == [a, c])
        #expect(TransactionFilter(listID: work).apply(all) == [b])
        #expect(TransactionFilter(listID: .personal, month: nov).apply(all) == [a])
        #expect(TransactionFilter(categoryID: DefaultCategories.groceriesID).apply(all) == [a, c])
        #expect(TransactionFilter(month: nov, kind: .income).apply(all) == [b])
        #expect(TransactionFilter(month: nov, kind: .expense).apply(all) == [a])
        #expect(TransactionFilter(tags: ["casa"]).apply(all) == [a, c])
        #expect(TransactionFilter(tags: ["casa", "café"]).apply(all) == [a])
        #expect(TransactionFilter(tags: ["cas"]).apply(all).isEmpty)
        #expect(TransactionFilter(tags: ["casa"], searchText: "d1").apply(all) == [c])
        #expect(TransactionFilter(searchText: "exito").apply(all) == [a])
        #expect(TransactionFilter(searchText: "NOMINA").apply(all) == [b])
        #expect(TransactionFilter(searchText: "calle-80").apply(all) == [a])
        #expect(TransactionFilter(searchText: "cafe").apply(all) == [a])
        #expect(TransactionFilter(searchText: "#casa").apply(all) == [a, c])
        #expect(TransactionFilter(searchText: "zz").apply(all).isEmpty)
        #expect(TransactionSearch.matches(a, query: "  "))
    }

    @Test func merchantSuggestions() {
        let txs = [
            tx(1, .expense, bogota(2026, 11, 1), category: DefaultCategories.groceriesID, merchant: "Éxito"),
            tx(1, .expense, bogota(2026, 11, 3), category: DefaultCategories.homeID, merchant: "éxito"),
            tx(1, .expense, bogota(2026, 11, 2), category: DefaultCategories.groceriesID, merchant: "Almacenes Éxito"),
            tx(1, .expense, bogota(2026, 11, 2), category: DefaultCategories.restaurantsID, merchant: "Exótico Bar"),
            tx(1, .expense, bogota(2026, 11, 2), category: DefaultCategories.transportID, merchant: "Uber"),
        ]
        let s = MerchantSuggestions.suggestions(for: "ex", from: txs)
        #expect(s == [
            MerchantSuggestion(merchant: "éxito", categoryID: DefaultCategories.homeID),
            MerchantSuggestion(merchant: "Almacenes Éxito", categoryID: DefaultCategories.groceriesID),
            MerchantSuggestion(merchant: "Exótico Bar", categoryID: DefaultCategories.restaurantsID),
        ])
        #expect(MerchantSuggestions.suggestions(for: "exito", from: txs).map(\.merchant) == ["Almacenes Éxito"])
        #expect(MerchantSuggestions.suggestions(for: "", from: txs).isEmpty)
        #expect(MerchantSuggestions.suggestions(for: "e", from: txs, limit: 1).count == 1)
    }
}
