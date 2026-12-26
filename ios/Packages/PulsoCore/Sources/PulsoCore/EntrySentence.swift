import Foundation

/// The words of a sentence being parsed by `EntryParser`. Every `take…` method marks the words it
/// understood as used; `title` is what is left.
struct EntrySentence {
    private struct Word {
        /// As written, without commas at the edges.
        let text: String
        /// Lowercase, without accents nor punctuation at the edges ("Éxito," → "exito"). Keeps "$" and "#".
        let key: String
        var isUsed = false
    }

    private var words: [Word]
    /// The user talked about a transfer or deposit.
    private(set) var isTransfer = false

    init(_ text: String) {
        words = text.split(whereSeparator: \.isWhitespace).compactMap { raw in
            let text = raw.trimmingCharacters(in: CharacterSet(charactersIn: ",;:"))
            let key = Self.key(of: raw)
            return key.isEmpty ? nil : Word(text: text, key: key)
        }
    }

    private static func key(of word: some StringProtocol) -> String {
        withoutAccents(word.lowercased()).trimmingCharacters(in: CharacterSet(charactersIn: ",;:.!?¡¿\"'()“”«»-–"))
    }

    // MARK: Word access

    /// The key at `index`, or "" outside the sentence or if the word was already used.
    private func key(_ index: Int) -> String {
        words.indices.contains(index) && !words[index].isUsed ? words[index].key : ""
    }

    private mutating func use(_ range: Range<Int>) {
        for index in range.clamped(to: words.indices) { words[index].isUsed = true }
    }

    /// End of `phrase` ("cada mes") if it starts at `index`.
    private func end(of phrase: String, at index: Int) -> Int? {
        let parts = phrase.split(separator: " ")
        for (offset, part) in parts.enumerated() where key(index + offset) != part { return nil }
        return index + parts.count
    }

    private static func withoutAccents(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.decomposedStringWithCanonicalMapping.unicodeScalars
        where scalar.properties.generalCategory != .nonspacingMark {
            out.append(scalar)
        }
        return String(out)
    }

    // MARK: Tags

    /// "#cine", "# cine", "etiqueta cine", "hashtag cine", "etiquetas cine y viaje".
    mutating func takeTags() -> [String] {
        var found: [String] = []
        for index in words.indices where !words[index].isUsed {
            let word = key(index)
            var end = index
            if word.hasPrefix("#"), word.count > 1 {
                // "#cine#viaje" is two tags.
                found += words[index].text.split(separator: "#").map(String.init)
                end = index + 1
            } else if ["#", "etiqueta", "hashtag", "numeral"].contains(word), isTagWord(index + 1) {
                found.append(words[index + 1].text)
                end = index + 2
            } else if ["etiquetas", "hashtags"].contains(word), isTagWord(index + 1) {
                found.append(words[index + 1].text)
                end = index + 2
                while key(end) == "y", isTagWord(end + 1) {
                    found.append(words[end + 1].text)
                    end += 2
                }
            }
            guard end > index else { continue }
            use(index..<end)
            // "con etiqueta cine", "con la etiqueta cine"
            if ["la", "las"].contains(key(index - 1)), key(index - 2) == "con" { use((index - 2)..<index) }
            if ["con", "y"].contains(key(index - 1)) { use((index - 1)..<index) }
        }
        return Tags.normalized(found)
    }

    private func isTagWord(_ index: Int) -> Bool {
        key(index).first?.isLetter ?? false
    }

    // MARK: Frequency

    private static let frequencies: [(RecurrenceFrequency, [String])] = [
        (.biweekly, [
            "cada quincena", "cada 15 dias", "cada quince dias", "cada 2 semanas", "cada dos semanas",
            "todas las quincenas", "quincenal", "quincenales", "quincenalmente",
        ]),
        (.weekly, [
            "cada semana", "cada 8 dias", "cada ocho dias", "todas las semanas", "a la semana", "por semana",
            "semanal", "semanales", "semanalmente",
        ]),
        (.monthly, ["cada mes", "todos los meses", "al mes", "por mes", "mensual", "mensuales", "mensualmente"]),
        (.yearly, ["cada año", "todos los años", "al año", "por año", "anual", "anuales", "anualmente"]),
    ]

    mutating func takeFrequency() -> RecurrenceFrequency? {
        for index in words.indices {
            for (frequency, phrases) in Self.frequencies {
                for phrase in phrases {
                    if let end = end(of: Self.withoutAccents(phrase), at: index) {
                        use(index..<end)
                        if frequency == .monthly { takeDayOfMonth(before: index) }
                        return frequency
                    }
                }
            }
            // "cada lunes", "todos los lunes": the weekday itself is read by `takeDate`.
            for phrase in ["cada", "todos los"] {
                if let end = end(of: phrase, at: index), Self.weekday(key(end)) != nil {
                    use(index..<end)
                    repeatsOnWeekday = true
                    return .weekly
                }
            }
        }
        return nil
    }

    private var repeatsOnWeekday = false
    private var dayOfMonth: Int?

    /// "el 5 de cada mes", "los 15 de cada mes"
    private mutating func takeDayOfMonth(before index: Int) {
        guard key(index - 1) == "de" else { return }
        let start = index - 2
        let number = key(start) == "primero" ? 1 : EntryNumber.integer(from: start, key: key)?.0
        guard let number, (1...31).contains(number) else { return }
        dayOfMonth = number
        use(start..<index)
        var first = start
        while ["el", "los", "dia", "dias"].contains(key(first - 1)) {
            use((first - 1)..<first)
            first -= 1
        }
    }

    // MARK: Date

    private static let weekdays = ["domingo", "lunes", "martes", "miercoles", "jueves", "viernes", "sabado"]
    private static let months = [
        "enero", "febrero", "marzo", "abril", "mayo", "junio",
        "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre",
    ]

    /// 0 = Sunday. "sábados" and "domingos" count too.
    private static func weekday(_ key: String) -> Int? {
        weekdays.firstIndex(of: key) ?? weekdays.firstIndex { $0 + "s" == key }
    }

    /// The day the sentence mentions, at the time of `now`. `nil` when there is none.
    mutating func takeDate(now: Date, timeZone: TimeZone) -> Date? {
        let today = CalendarDay(containing: now, timeZone: timeZone)
        if let dayOfMonth, let day = latest(dayOfMonth, until: today) {
            return now.addingTimeInterval(day.start(in: timeZone).timeIntervalSince(today.start(in: timeZone)))
        }
        for index in words.indices {
            guard let (range, day) = day(at: index, today: today, timeZone: timeZone) else { continue }
            use(range)
            // "del lunes", "el pasado lunes", "este lunes", "el día 5 de julio"
            var start = range.lowerBound
            while ["el", "del", "este", "pasado", "dia"].contains(key(start - 1)) {
                use((start - 1)..<start)
                start -= 1
            }
            return now.addingTimeInterval(day.start(in: timeZone).timeIntervalSince(today.start(in: timeZone)))
        }
        return nil
    }

    /// The last time the month had a day `number`, today included.
    private func latest(_ number: Int, until today: CalendarDay) -> CalendarDay? {
        var month = Month(year: today.year, month: today.month)
        while let candidate = month {
            if number <= candidate.daysInMonth {
                let day = CalendarDay(year: candidate.year, month: candidate.month, day: number)
                if day <= today { return day }
            }
            month = candidate.previous
        }
        return nil
    }

    private func day(at index: Int, today: CalendarDay, timeZone: TimeZone) -> (Range<Int>, CalendarDay)? {
        func back(_ days: Int, _ end: Int) -> (Range<Int>, CalendarDay) {
            (index..<end, today.adding(days: -days, timeZone: timeZone))
        }
        for (phrase, days) in [
            ("hoy", 0), ("esta mañana", 0), ("esta tarde", 0), ("esta noche", 0),
            ("antes de ayer", 2), ("anteayer", 2), ("antier", 2), ("antiayer", 2), ("ayer", 1), ("anoche", 1),
        ] {
            if let end = end(of: Self.withoutAccents(phrase), at: index) { return back(days, end) }
        }
        // "hace 3 días", "hace una semana"
        if key(index) == "hace", let (count, next) = EntryNumber.integer(from: index + 1, key: key), (1...99).contains(count) {
            switch key(next) {
            case "dia", "dias": return back(count, next + 1)
            case "semana", "semanas": return back(count * 7, next + 1)
            default: break
            }
        }
        if let target = Self.weekday(key(index)) {
            // "a Domingo", "don Domingo": a person.
            if ["a", "con", "don", "de"].contains(key(index - 1)) { return nil }
            let current = Self.weekdays.firstIndex(of: Self.withoutAccents(SpanishDates.weekdayName(today, timeZone: timeZone)))!
            let days = (current - target + 7) % 7
            let includesToday = repeatsOnWeekday || key(index - 1) == "este"
            return back(days == 0 && !includesToday ? 7 : days, key(index + 1) == "pasado" ? index + 2 : index + 1)
        }
        return calendarDay(at: index, today: today)
    }

    /// "5 de julio", "cinco de julio de 2025", "5/07", "el 5/7", "5/07/26". Without a year, the latest one
    /// that is not in the future. "1/2 libra" and "3/4" are fractions.
    private func calendarDay(at index: Int, today: CalendarDay) -> (Range<Int>, CalendarDay)? {
        let dayNumber: Int
        let month: Int
        var year: Int?
        var end: Int
        let slashed = key(index).split(separator: "/", omittingEmptySubsequences: false).map { Int($0) }
        if slashed.count == 2 || slashed.count == 3, let first = slashed[0], let second = slashed[1] {
            guard slashed.count == 3 || key(index).split(separator: "/").last?.count == 2
                || ["el", "del", "dia"].contains(key(index - 1)) else { return nil }
            (dayNumber, month, end) = (first, second, index + 1)
            if slashed.count == 3 {
                guard let third = slashed[2] else { return nil }
                year = third < 100 ? 2000 + third : third
            }
        } else {
            let first = key(index) == "primero" ? (1, index + 1) : EntryNumber.integer(from: index, key: key)
            guard let (number, next) = first, key(next) == "de" else { return nil }
            let name = key(next + 1) == "setiembre" ? "septiembre" : key(next + 1)
            guard let position = Self.months.firstIndex(of: name) else { return nil }
            (dayNumber, month, end) = (number, position + 1, next + 2)
            if ["de", "del"].contains(key(end)), let value = Int(key(end + 1)), (1900...9999).contains(value) {
                year = value
                end += 2
            }
        }
        // Eight years back always reach a February 29.
        let years = year.map { [$0] } ?? (0...8).map { today.year - $0 }
        for candidate in years {
            guard let parsed = Month(year: candidate, month: month), (1...parsed.daysInMonth).contains(dayNumber) else { continue }
            let day = CalendarDay(year: candidate, month: month, day: dayNumber)
            if day <= today { return (index..<end, day) }
        }
        return nil
    }

    // MARK: Amount

    /// Takes the most explicit amount: "$"/"pesos"/"mil" win over slang and "45.900", and those over a bare
    /// number. Ties go to the first one, or to the largest among bare numbers.
    mutating func takeAmount() -> Money? {
        var best: EntryNumber.Amount?
        var index = 0
        while index < words.count {
            guard let candidate = EntryNumber.amount(from: index, key: key, text: { words[$0].text }) else {
                index += 1
                continue
            }
            if let current = best {
                if candidate.strength > current.strength
                    || (candidate.strength == .bare && current.strength == .bare && candidate.pesos > current.pesos) {
                    best = candidate
                }
            } else {
                best = candidate
            }
            index = max(index + 1, candidate.range.upperBound)
        }
        guard let best else { return nil }
        use(best.range)
        amountStart = best.range.lowerBound
        // "15000" and "18 900" can hardly be anything else; "2026" and "calle 128" can.
        isAmountCertain = best.strength > .bare || (best.pesos >= 10_000 && best.pesos.isMultiple(of: 50))
        return best.money
    }

    private var amountStart: Int?
    private(set) var isAmountCertain = true

    // MARK: Direction

    /// Always income; removed from the title.
    private static let incomeVerbs = [
        "me pagaron", "me consignaron", "me transfirieron", "me depositaron", "me giraron", "me devolvieron",
        "me reembolsaron", "me dieron", "me regalaron", "me pago", "me consigno", "me transfirio", "me deposito",
        "me giro", "me devolvio", "me dio", "recibi", "gane",
    ]
    /// Income unless the user says they paid it ("pagué el salario de Ana").
    private static let incomeNouns: Set<String> = [
        "sueldo", "salario", "nomina", "honorarios", "reembolso", "mesada", "ingresos",
    ]
    private static let expenseVerbs = [
        "me gaste", "me compre", "me costo", "me salio", "me cobraron", "le pague", "le consigne", "le transferi",
        "le pase", "gaste", "pague", "compre", "costo", "cobraron", "consigne", "transferi", "gasto",
    ]
    private static let transferVerbs: Set<String> = [
        "me consignaron", "me transfirieron", "me depositaron", "me giraron",
        "me consigno", "me transfirio", "me deposito", "me giro",
        "le consigne", "le transferi", "le pase", "consigne", "transferi",
    ]

    mutating func takeKind() -> TransactionKind {
        var paid = false
        for index in words.indices {
            for verb in Self.incomeVerbs {
                guard let end = end(of: verb, at: index) else { continue }
                if Self.transferVerbs.contains(verb) { isTransfer = true }
                use(index..<end)
                dropArticle(at: end)
                return .income
            }
            if key(index) == "vendi" { return .income }
            // With its accent: "cobre" is also a metal.
            if key(index) == "cobre", words[index].text.lowercased().hasPrefix("cobr\u{E9}") {
                use(index..<(index + 1))
                dropArticle(at: index + 1)
                return .income
            }
            // "Pago nómina empleada"
            if key(index) == "pago", !words[..<index].contains(where: { !$0.isUsed }) { paid = true }
            for verb in Self.expenseVerbs {
                guard let end = end(of: verb, at: index) else { continue }
                // "gasto" and "costo" are also nouns: only a filler at the start.
                if ["gasto", "costo"].contains(verb), index > 0 { continue }
                paid = true
                if Self.transferVerbs.contains(verb) { isTransfer = true }
                // Kept inside a title ("libro que compré usado"), dropped at its edges or before the amount.
                let isFirst = !words[..<index].contains { !$0.isUsed }
                let isLast = !words[end...].contains { !$0.isUsed }
                if isFirst || isLast || end == amountStart {
                    use(index..<end)
                    dropArticle(at: end)
                }
                break
            }
        }
        if paid { return .expense }
        if words.contains(where: { !$0.isUsed && Self.incomeNouns.contains($0.key) }) { return .income }
        // "Ingreso freelance", "ingreso de la tienda"; but "ingreso al museo" is a ticket.
        if let first = words.firstIndex(where: { !$0.isUsed }), key(first) == "ingreso", !["a", "al"].contains(key(first + 1)) {
            if words[(first + 1)...].contains(where: { !$0.isUsed }) { use(first..<(first + 1)) }
            return .income
        }
        return .expense
    }

    // MARK: Account

    private static let accountNouns: Set<String> = ["cuenta", "tarjeta", "debito", "ahorros", "ahorro", "app", "banco"]

    /// "con Nequi", "desde la cuenta de Nu", "con mi tarjeta débito"; for income, "a la cuenta Nu" and "en
    /// Nequi". A name without one of those prepositions stays in the title: "Pago tarjeta Nu" and "Zapatos
    /// en Falabella" say what was paid, not with what.
    mutating func takeAccount(_ accounts: [Account], kind: TransactionKind) -> AccountID? {
        let names = accounts.map { account in
            (id: account.id, words: account.name.split(whereSeparator: \.isWhitespace).map(Self.key(of:)).filter { !$0.isEmpty })
        }
        // "Tarjeta débito Nu" is also just "Nu", unless another account would be too.
        let short = names.map { name in
            (id: name.id, words: name.words.filter { !Self.accountNouns.contains($0) && !["de", "del"].contains($0) })
        }.filter { !$0.words.isEmpty }
        let unique = short.filter { name in short.count { $0.words == name.words } == 1 }
        // The longest name first: "Nu ahorros" before "Nu".
        let candidates = (names + unique).filter { !$0.words.isEmpty }.sorted { $0.words.count > $1.words.count }
        for (id, name) in candidates {
            for index in words.indices {
                guard let end = end(of: name.joined(separator: " "), at: index),
                      let start = accountPhraseStart(before: index, name: name, kind: kind) else { continue }
                use(start..<end)
                return id
            }
        }
        return nil
    }

    /// Where "con la cuenta de" starts, if it comes right before `index`.
    private func accountPhraseStart(before index: Int, name: [String], kind: TransactionKind) -> Int? {
        var start = index
        while Self.accountNouns.contains(key(start - 1))
            || (["de", "del"].contains(key(start - 1)) && Self.accountNouns.contains(key(start - 2))) { start -= 1 }
        if ["la", "el", "mi"].contains(key(start - 1)) { start -= 1 }
        let preposition = key(start - 1)
        let isKnown = switch kind {
        case .expense: ["con", "desde", "por"].contains(preposition) || (preposition == "en" && name == ["efectivo"])
        case .income: ["con", "por", "a", "en"].contains(preposition)
        }
        return isKnown ? start - 1 : nil
    }

    // MARK: Title

    private static let leadingConnectors: Set<String> = ["por", "en", "de", "del", "a", "al", "con", "para", "y", "que", "fue", "fueron"]
    private static let trailingConnectors: Set<String> = [
        "por", "en", "de", "del", "a", "al", "con", "para", "y", "que", "fue", "fueron", "me", "le",
        "el", "la", "los", "las", "un", "una", "unos", "unas",
    ]
    private static let articles: Set<String> = ["el", "la", "los", "las", "un", "una", "unos", "unas"]

    /// Drops a lowercase article after a removed verb or preposition: "pagué el arriendo" → "arriendo". Names
    /// keep theirs ("en El Corral"), and so do addresses ("en la 80").
    private mutating func dropArticle(at index: Int) {
        guard Self.articles.contains(key(index)), words[index].text == words[index].key,
              let next = key(index + 1).first, !next.isNumber else { return }
        use(index..<(index + 1))
    }

    /// The words nobody used, first letter uppercase.
    mutating func title(maxLength: Int) -> String {
        // "almuerzo por 15 mil con Ana" → "almuerzo con Ana"
        if let amountStart {
            var index = amountStart - 1
            while ["por", "de", "a", "en", "con", "como", "unos", "unas", "casi", "son", "fueron"].contains(key(index)) {
                use(index..<(index + 1))
                index -= 1
            }
        }
        while let first = words.firstIndex(where: { !$0.isUsed }), Self.leadingConnectors.contains(key(first)) {
            use(first..<(first + 1))
            dropArticle(at: first + 1)
        }
        while let last = words.lastIndex(where: { !$0.isUsed }), Self.trailingConnectors.contains(key(last)) {
            use(last..<(last + 1))
        }
        let text = words.lazy.filter { !$0.isUsed }.map(\.text).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " .,;:-–"))
        return String(text.prefix(maxLength)).trimmingCharacters(in: .whitespaces).capitalizedFirst
    }
}

/// Numbers written with digits, words or both: "15 mil", "ciento veinte mil", "2 millones y medio".
enum EntryNumber {
    enum Strength: Int, Comparable {
        /// "15000", "mil"
        case bare
        /// "45.900", "15 lucas", "2 palos"
        case likely
        /// "$45.900", "15 mil", "20 pesos", "15k"
        case explicit

        static func < (a: Strength, b: Strength) -> Bool { a.rawValue < b.rawValue }
    }

    struct Amount {
        let range: Range<Int>
        let pesos: Decimal
        let strength: Strength

        /// `nil` when it is zero or over the maximum.
        var money: Money? {
            guard pesos > 0, pesos <= Decimal(ManualEntryDraft.maxAmount.minorUnits / Currency.cop.minorUnitsPerMajor) else { return nil }
            var minor = pesos * Decimal(Currency.cop.minorUnitsPerMajor)
            var rounded = Decimal()
            NSDecimalRound(&rounded, &minor, 0, .plain)
            return Int64(NSDecimalNumber(decimal: rounded).stringValue).map { Money(minorUnits: $0) }
        }
    }

    /// COP has no coin under 50: smaller bare numbers are quantities.
    private static let smallestBareAmount: Decimal = 50

    private static let units: [String: Int] = [
        "un": 1, "uno": 1, "una": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "siete": 7,
        "ocho": 8, "nueve": 9,
    ]
    private static let teens: [String: Int] = [
        "diez": 10, "once": 11, "doce": 12, "trece": 13, "catorce": 14, "quince": 15, "dieciseis": 16,
        "diecisiete": 17, "dieciocho": 18, "diecinueve": 19, "veinte": 20, "veintiun": 21, "veintiuno": 21,
        "veintiuna": 21, "veintidos": 22, "veintitres": 23, "veinticuatro": 24, "veinticinco": 25,
        "veintiseis": 26, "veintisiete": 27, "veintiocho": 28, "veintinueve": 29,
    ]
    private static let tens: [String: Int] = [
        "treinta": 30, "cuarenta": 40, "cincuenta": 50, "sesenta": 60, "setenta": 70, "ochenta": 80, "noventa": 90,
    ]
    private static let hundreds: [String: Int] = [
        "ciento": 100, "doscientos": 200, "trescientos": 300, "cuatrocientos": 400, "quinientos": 500,
        "seiscientos": 600, "setecientos": 700, "ochocientos": 800, "novecientos": 900,
        "doscientas": 200, "trescientas": 300, "cuatrocientas": 400, "quinientas": 500, "seiscientas": 600,
        "setecientas": 700, "ochocientas": 800, "novecientas": 900,
    ]
    /// `true` = slang.
    private static let thousandWords = ["mil": false, "luca": true, "lucas": true, "barra": true, "barras": true]
    private static let millionWords = ["millon": false, "millones": false, "palo": true, "palos": true]

    /// 0...999 in words, or digits without separators. Returns the value and the index after it.
    static func integer(from index: Int, key: (Int) -> String) -> (Int, Int)? {
        let word = key(index)
        if !word.isEmpty, word.count <= 9, word.allSatisfy({ $0.isASCII && $0.isNumber }) { return (Int(word)!, index + 1) }
        if word == "cien" { return (100, index + 1) }
        // "dos cientos"
        if ["cientos", "cientas"].contains(key(index + 1)), let unit = units[word], unit > 1 {
            if let (rest, end) = belowHundred(from: index + 2, key: key) { return (unit * 100 + rest, end) }
            return (unit * 100, index + 2)
        }
        if let hundred = hundreds[word] {
            if let (rest, end) = belowHundred(from: index + 1, key: key) { return (hundred + rest, end) }
            return (hundred, index + 1)
        }
        return belowHundred(from: index, key: key)
    }

    private static func belowHundred(from index: Int, key: (Int) -> String) -> (Int, Int)? {
        let word = key(index)
        if let ten = tens[word] {
            // Only with "y": in "calle ochenta cinco mil" they are two numbers.
            if key(index + 1) == "y", let unit = units[key(index + 2)] { return (ten + unit, index + 3) }
            return (ten, index + 1)
        }
        // "veinte y cinco"
        if word == "veinte", key(index + 1) == "y", let unit = units[key(index + 2)] { return (20 + unit, index + 3) }
        return (teens[word] ?? units[word]).map { ($0, index + 1) }
    }

    /// People leave "mil" out: "dieciocho novecientos" is 18.900, which dictation may also write "18 900".
    private static func impliedThousands(_ value: Decimal, before index: Int, key: (Int) -> String) -> (Decimal, Int)? {
        let word = key(index)
        let isWritten = word.count == 3 && word.allSatisfy { $0.isASCII && $0.isNumber }
        guard value >= 1, value <= (isWritten ? 999 : 99), value == value.wholePart,
              isWritten || hundreds[word] != nil,
              let (rest, end) = integer(from: index, key: key), !isUnit(key(end)) else { return nil }
        return (value * 1_000 + Decimal(rest), end)
    }

    /// An amount that starts exactly at `index`.
    static func amount(from index: Int, key: (Int) -> String, text: (Int) -> String) -> Amount? {
        var start = index
        var hasSymbol = false
        if key(index) == "$" {
            hasSymbol = true
            start += 1
        }
        var end = start
        var total: Decimal = 0
        var strength = Strength.bare
        var isBareUnit = false

        // Multiplier of the first unit: "15", "1,2", "ciento veinte", "medio" or nothing ("mil").
        var multiplier: Decimal?
        var isGrouped = false
        if let number = Digits(key(start).isEmpty ? "" : text(start), beforeMillions: millionWords[key(start + 1)] != nil) {
            hasSymbol = hasSymbol || number.hasSymbol
            isGrouped = number.isGrouped
            end = start + 1
            if number.scale > 1 {
                total = number.value * number.scale
                strength = .explicit
                return finish()
            }
            multiplier = number.value
        } else if let (value, next) = integer(from: start, key: key) {
            multiplier = Decimal(value)
            end = next
        } else if ["medio", "media"].contains(key(start)), isUnit(key(start + 1)) {
            multiplier = Decimal(string: "0.5")
            end = start + 1
        }

        if let isSlang = millionWords[key(end)] {
            isBareUnit = multiplier == nil
            total = (multiplier ?? 1) * 1_000_000
            strength = isSlang ? .likely : .explicit
            end += 1
            if key(end) == "y", ["medio", "media"].contains(key(end + 1)) {
                total += 500_000
                end += 2
            } else if let (rest, next) = remainder(from: end, key: key, text: text) {
                // "dos millones quinientos" is how people say 2.500.000.
                let isThousands = thousandWords[key(next)] != nil
                if isThousands || (rest % 10 == 0 && rest >= 10) {
                    total += Decimal(rest) * 1_000
                    end = isThousands ? next + 1 : next
                    isBareUnit = false
                    if isThousands { takeBelowThousand() }
                }
            }
        } else if let isSlang = thousandWords[key(end)] {
            isBareUnit = multiplier == nil
            total = (multiplier ?? 1) * 1_000
            strength = isSlang ? .likely : .explicit
            end += 1
            if key(end) == "y", ["medio", "media"].contains(key(end + 1)) {
                total += 500
                end += 2
            } else {
                takeBelowThousand()
            }
        } else if let multiplier, !isGrouped, let (value, next) = impliedThousands(multiplier, before: end, key: key) {
            total = value
            end = next
        } else if let multiplier {
            total = multiplier
            strength = isGrouped ? .likely : .bare
        } else {
            return nil
        }
        // "Mil Sabores 20 mil": a unit alone is probably part of a name.
        if isBareUnit { strength = .bare }
        return finish()

        /// "…mil quinientos", "…mil 500". Multiples of 50 only: "15 mil 2 personas".
        func takeBelowThousand() {
            guard let (rest, next) = remainder(from: end, key: key, text: text), rest >= 50, rest % 50 == 0,
                  !isUnit(key(next)) else { return }
            total += Decimal(rest)
            end = next
            isBareUnit = false
        }

        func finish() -> Amount? {
            if ["pesos", "peso", "pesitos", "cop"].contains(key(end)) {
                hasSymbol = true
                end += 1
            }
            if hasSymbol { strength = .explicit }
            if strength == .bare {
                guard total >= smallestBareAmount, !isPhoneNumber(key(start)) else { return nil }
            }
            return Amount(range: index..<end, pesos: total, strength: strength)
        }
    }

    /// 1...999 after a larger unit, optionally after "y".
    private static func remainder(from index: Int, key: (Int) -> String, text: (Int) -> String) -> (Int, Int)? {
        let start = key(index) == "y" ? index + 1 : index
        guard let (value, end) = integer(from: start, key: key), (1...999).contains(value) else { return nil }
        // "15 mil y 2 cafés": after "y", only a number followed by a unit continues the amount.
        if start != index, !isUnit(key(end)) { return nil }
        return (value, end)
    }

    private static func isUnit(_ word: String) -> Bool { thousandWords[word] != nil || millionWords[word] != nil }

    /// Colombian mobile number.
    private static func isPhoneNumber(_ word: String) -> Bool { word.count == 10 && word.first == "3" }

    /// One word with digits: "45.900", "$45.900,50", "15,000", "1,2", "15k", "20mil", "1,16M".
    private struct Digits {
        var value: Decimal = 0
        /// 1, 1.000 ("k", "mil") or 1.000.000 ("M").
        var scale: Decimal = 1
        var hasSymbol = false
        /// Has thousands separators.
        var isGrouped = false

        init?(_ word: String, beforeMillions: Bool) {
            var text = word.trimmingCharacters(in: CharacterSet(charactersIn: ".!?¡¿\"'()“”«»-–"))
            if text.hasPrefix("$") {
                hasSymbol = true
                text.removeFirst()
            }
            for (suffix, scale) in [("mil", 1_000), ("k", 1_000), ("K", 1_000), ("M", 1_000_000)] as [(String, Decimal)]
            where text.hasSuffix(suffix) {
                text.removeLast(suffix.count)
                self.scale = scale
                break
            }
            guard text.first?.isNumber ?? false, text.count <= 20,
                  text.allSatisfy({ ($0.isASCII && $0.isNumber) || $0 == "." || $0 == "," }) else { return nil }

            let groups = text.split(omittingEmptySubsequences: false) { $0 == "." || $0 == "," }
            guard !groups.contains(where: \.isEmpty) else { return nil }
            guard groups.count > 1 else {
                value = Decimal(string: text)!
                return
            }
            // The last separator marks decimals when 1-2 digits follow it, or when it is the only one, a
            // comma, and "millones" comes next ("2,345 millones"). Any other separator groups thousands:
            // dictation in other Spanish variants writes "15,000".
            let separators = text.filter { !$0.isNumber }
            let hasDecimals = groups.last!.count < 3
                || (separators == "," && (beforeMillions || scale == 1_000_000))
            let integer = hasDecimals ? groups.dropLast() : groups[...]
            guard integer.first!.count <= 3 || integer.count == 1, integer.dropFirst().allSatisfy({ $0.count == 3 }),
                  Set(separators.prefix(integer.count - 1)).count <= 1 else { return nil }
            isGrouped = integer.count > 1
            value = Decimal(string: integer.joined() + (hasDecimals ? "." + groups.last! : ""))!
        }
    }
}

private extension Decimal {
    var wholePart: Decimal {
        var value = self, result = Decimal()
        NSDecimalRound(&result, &value, 0, .down)
        return result
    }

    func isMultiple(of other: Decimal) -> Bool { (self / other).wholePart * other == self }
}
