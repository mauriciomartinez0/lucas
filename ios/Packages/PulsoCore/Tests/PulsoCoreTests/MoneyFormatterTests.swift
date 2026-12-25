import Testing
@testable import PulsoCore

@Suite("MoneyFormatter")
struct MoneyFormatterTests {
    @Test("full format", arguments: [
        (Int64(0), "$0"),
        (1, "$0,01"),
        (50, "$0,50"),
        (100, "$1"),
        (99_900, "$999"),
        (100_000, "$1.000"),
        (4_590_000, "$45.900"),
        (4_590_050, "$45.900,50"),
        (4_590_005, "$45.900,05"),
        (-1_200_000, "-$12.000"),
        (-1, "-$0,01"),
        (123_456_789_00, "$123.456.789"),
        (Int64.max, "$92.233.720.368.547.758,07"),
        (Int64.min, "-$92.233.720.368.547.758,08"),
    ])
    func full(minor: Int64, expected: String) {
        #expect(MoneyFormatter.string(Money(minorUnits: minor)) == expected)
    }

    @Test func alwaysShowFraction() {
        #expect(MoneyFormatter.string(cop(45_900), alwaysShowFraction: true) == "$45.900,00")
        #expect(MoneyFormatter.string(.zero(), alwaysShowFraction: true) == "$0,00")
    }

    @Test("compact format", arguments: [
        (Int64(0), "$0"),
        (950, "$950"),
        (999, "$999"),
        (1_000, "$1 mil"),
        (1_049, "$1 mil"),
        (1_050, "$1,1 mil"),
        (4_500, "$4,5 mil"),
        (9_949, "$9,9 mil"),
        (9_950, "$10 mil"),
        (45_900, "$46 mil"),
        (950_000, "$950 mil"),
        (999_499, "$999 mil"),
        (999_500, "$1 M"),
        (1_000_000, "$1 M"),
        (1_200_000, "$1,2 M"),
        (1_250_000, "$1,3 M"),
        (12_500_000, "$13 M"),
        (1_250_000_000, "$1.250 M"),
        (-12_000, "-$12 mil"),
        (-1_200_000, "-$1,2 M"),
    ])
    func compact(pesos: Int64, expected: String) {
        #expect(MoneyFormatter.compactString(cop(pesos)) == expected)
    }

    @Test func compactRoundsCents() {
        #expect(MoneyFormatter.compactString(Money(minorUnits: 94_950)) == "$950")
        #expect(MoneyFormatter.compactString(Money(minorUnits: 49)) == "$0")
        #expect(MoneyFormatter.compactString(Money(minorUnits: -49)) == "$0")
        #expect(MoneyFormatter.compactString(Money(minorUnits: 99_950)) == "$1 mil")
    }

    @Test func compactExtremes() {
        #expect(MoneyFormatter.compactString(Money(minorUnits: .max)) == "$92.233.720.369 M")
        #expect(MoneyFormatter.compactString(Money(minorUnits: .min)) == "-$92.233.720.369 M")
    }
}

@Suite("Keypad parsing")
struct KeypadParsingTests {
    @Test("valid input", arguments: [
        ("45900", Int64(4_590_000)),
        ("45.900", 4_590_000),
        ("45900,5", 4_590_050),
        ("45900,50", 4_590_050),
        ("45.900,05", 4_590_005),
        ("45900,", 4_590_000),
        ("0", 0),
        ("0,01", 1),
        ("007", 700),
        ("1.000.000", 100_000_000),
        ("  $ 45.900 ", 4_590_000),
        ("$12000", 1_200_000),
        ("92233720368547758,07", Int64.max),
    ])
    func valid(input: String, minor: Int64) throws {
        #expect(try MoneyFormatter.parseKeypadInput(input) == Money(minorUnits: minor))
    }

    @Test("invalid input", arguments: [
        ("", MoneyParseError.empty),
        ("   ", .empty),
        ("$", .empty),
        (",5", .invalidFormat),
        ("1,2,3", .invalidFormat),
        ("-12000", .invalidCharacter),
        ("12a", .invalidCharacter),
        ("1 000", .invalidCharacter),
        ("12,5a", .invalidCharacter),
        ("٤٥", .invalidCharacter),
        ("45.9", .invalidGrouping),
        ("4590.0", .invalidGrouping),
        ("1234.567", .invalidGrouping),
        (".900", .invalidGrouping),
        ("45..900", .invalidGrouping),
        ("45.900.", .invalidGrouping),
        ("45900,505", .tooManyFractionDigits),
        ("92233720368547758,08", .overflow),
        ("99999999999999999999", .overflow),
    ])
    func invalid(input: String, error: MoneyParseError) {
        #expect(throws: error) { try MoneyFormatter.parseKeypadInput(input) }
    }

    @Test("format then parse round-trips", arguments: [Int64(0), 1, 4_590_050, 123_456_789_00, Int64.max])
    func roundTrip(minor: Int64) throws {
        let money = Money(minorUnits: minor)
        #expect(try MoneyFormatter.parseKeypadInput(MoneyFormatter.string(money)) == money)
    }

    @Test func listAndHeroFormats() {
        #expect(MoneyFormatter.spacedString(cop(70_000)) == "$\u{00A0}70.000")
        #expect(MoneyFormatter.spacedString(cop(-24_600)) == "-$\u{00A0}24.600")
        #expect(MoneyFormatter.spacedString(Money(minorUnits: -2_460_050)) == "-$\u{00A0}24.600,50")
        #expect(MoneyFormatter.numberString(cop(3_646_350)) == "3.646.350")
        #expect(MoneyFormatter.numberString(cop(-3_646_350)) == "-3.646.350")
        #expect(MoneyFormatter.numberString(.zero()) == "0")
    }

    @Test(arguments: [
        (0, "0"), (950, "950"), (999, "999"), (1_000, "1k"), (1_499, "1k"), (1_500, "2k"), (829_000, "829k"),
        (999_499, "999k"), (999_500, "1M"), (1_000_000, "1M"), (1_004_999, "1M"), (1_005_000, "1,01M"),
        (1_100_000, "1,1M"), (1_160_000, "1,16M"), (9_994_999, "9,99M"), (9_995_000, "10M"), (12_340_000, "12,3M"),
        (99_949_999, "99,9M"), (99_950_000, "100M"), (1_250_400_000, "1.250M"), (-829_000, "-829k"), (-1_160_000, "-1,16M"),
    ] as [(Int64, String)])
    func bar(pesos: Int64, expected: String) {
        #expect(MoneyFormatter.barString(cop(pesos)) == expected)
    }

    @Test func barRoundsCentsAndSurvivesExtremes() {
        #expect(MoneyFormatter.barString(Money(minorUnits: 99_950)) == "1k")
        #expect(MoneyFormatter.barString(Money(minorUnits: -49)) == "0")
        #expect(MoneyFormatter.barString(Money(minorUnits: .max)) == "92.233.720.369M")
        #expect(MoneyFormatter.barString(Money(minorUnits: .min)) == "-92.233.720.369M")
    }
}
