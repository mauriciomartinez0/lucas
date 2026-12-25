import Foundation
import Testing
@testable import PulsoCore

@Suite("Entry parser")
struct EntryParserTests {
    /// Friday, 3:30 p. m.
    let now = bogota(2026, 12, 25, 15, 30)

    func parse(_ text: String, history: [Transaction] = []) -> ParsedEntry {
        EntryParser.parse(text, history: history, now: now)
    }

    @Test(arguments: [
        ("Almuerzo 15 mil", "Almuerzo", 15_000),
        ("tacos por 23.500 pesos ayer", "Tacos", 23_500),
        ("quince mil en taxi", "Taxi", 15_000),
        ("$45.900 mercado #casa", "Mercado", 45_900),
        ("$ 45.900 mercado", "Mercado", 45_900),
        ("2 millones y medio de arriendo", "Arriendo", 2_500_000),
        ("arriendo un millón doscientos mil", "Arriendo", 1_200_000),
        ("arriendo un millón doscientos", "Arriendo", 1_200_000),
        ("arriendo dos millones quinientos", "Arriendo", 2_500_000),
        ("1,2 millones de arriendo", "Arriendo", 1_200_000),
        ("arriendo 1.2 millones", "Arriendo", 1_200_000),
        ("carro 45 millones 300 mil 500", "Carro", 45_300_500),
        ("medio millón en ropa", "Ropa", 500_000),
        ("un millón y medio en ropa", "Ropa", 1_500_000),
        ("cerveza 15 lucas", "Cerveza", 15_000),
        ("cerveza una luca y media", "Cerveza", 1_500),
        ("tenis 200 barras", "Tenis", 200_000),
        ("moto cinco palos", "Moto", 5_000_000),
        ("moto un palo y medio", "Moto", 1_500_000),
        ("café 15k", "Café", 15_000),
        ("café 7,5k", "Café", 7_500),
        ("café 8mil", "Café", 8_000),
        ("carro 1,16M", "Carro", 1_160_000),
        ("curso ciento veinte mil", "Curso", 120_000),
        ("curso veinticinco mil quinientos", "Curso", 25_500),
        ("curso treinta y dos mil", "Curso", 32_000),
        ("curso trescientos cuarenta y cinco mil pesos", "Curso", 345_000),
        ("bus mil quinientos", "Bus", 1_500),
        ("dulces mil pesos", "Dulces", 1_000),
        ("almuerzo 25 mil 500", "Almuerzo", 25_500),
        ("almuerzo 15000", "Almuerzo", 15_000),
        ("almuerzo $15,000", "Almuerzo", 15_000),
        ("almuerzo 1,234,500 pesos", "Almuerzo", 1_234_500),
        ("2 cafés 8 mil", "2 cafés", 8_000),
        ("compré dos cafés por ocho mil", "Dos cafés", 8_000),
        ("almuerzo 15 mil 2 personas", "Almuerzo 2 personas", 15_000),
        ("calle 80 almuerzo 20 mil", "Calle 80 almuerzo", 20_000),
        ("recarga 3001234567 20000", "Recarga 3001234567", 20_000),
        ("Mil Sabores 20 mil", "Mil Sabores", 20_000),
        ("2 barras de chocolate 8 mil", "2 barras de chocolate", 8_000),
        ("almuerzo por 15 mil con Ana", "Almuerzo con Ana", 15_000),
        ("chicle 200", "Chicle", 200),
        ("Uber a la 100 con 15 18 mil", "Uber a la 100 con 15", 18_000),
        ("gasté veintitrés mil quinientos pesos en tacos", "Tacos", 23_500),
        ("hoy compré dos empanadas a 3 mil", "Dos empanadas", 3_000),
        ("Uber 18 900", "Uber", 18_900),
        ("taxi 15 800", "Taxi", 15_800),
        ("taxi 15 800 pesos", "Taxi", 15_800),
        ("taxi 120 000", "Taxi", 120_000),
        ("almuerzo dieciocho novecientos", "Almuerzo", 18_900),
        ("almuerzo quince quinientos pesos", "Almuerzo", 15_500),
        ("calle 80 500 mil", "Calle 80", 500_000),
        ("taxi veinte y cinco mil", "Taxi", 25_000),
        ("dos cientos mil mercado", "Mercado", 200_000),
        ("1/2 libra de café 18 mil", "1/2 libra de café", 18_000),
        ("Pizza 1/2 y 1/2 45 mil", "Pizza 1/2 y 1/2", 45_000),
        ("3/4 de carne 25 mil", "3/4 de carne", 25_000),
    ])
    func amounts(text: String, title: String, pesos: Int64) {
        let entry = parse(text)
        #expect(entry.title == title)
        #expect(entry.amount == cop(pesos))
        #expect(entry.kind == .expense)
    }

    @Test(arguments: [
        ("Regalo Navidad 2026", false), ("Bus calle 100", false), ("iPhone 128", false), ("Vuelo AV 9314", false),
        ("Taxi calle 72 con 11", false), ("Almuerzo 15 mil", true), ("Almuerzo 15000", true), ("Uber 18 900", true),
        ("Almuerzo $900", true), ("Almuerzo 45.900", true), ("Almuerzo", true),
    ])
    func amountCertainty(text: String, isCertain: Bool) {
        #expect(parse(text).isAmountCertain == isCertain)
    }

    @Test func fractionsAreNotDates() {
        for text in ["1/2 libra de café 18 mil", "3/4 de carne 25 mil", "pizza 1/2 y 1/2 45 mil"] {
            #expect(parse(text).date == now)
        }
        #expect(parse("taxi el 5/7 15 mil").date == bogota(2026, 7, 5, 15, 30))
        #expect(parse("taxi el 5/7 15 mil").title == "Taxi")
    }

    @Test func amountWithCents() {
        #expect(parse("pan 1.500,50").amount == Money(minorUnits: 150_050))
        #expect(parse("pan $1,500.50").amount == Money(minorUnits: 150_050))
    }

    @Test(arguments: ["2 cafés", "almuerzo", "", "   ", "almuerzo 0 pesos", "mercado 45.90.0", "tarjeta 1.2.3"])
    func noAmount(text: String) {
        #expect(parse(text).amount == nil)
    }

    @Test func rejectsHugeAmounts() {
        #expect(parse("casa 10.000 millones").amount == ManualEntryDraft.maxAmount)
        #expect(parse("casa 10.001 millones").amount == nil)
        #expect(parse("casa 99999999999999999999").amount == nil)
        #expect(parse("casa $99.999.999.999.999").amount == nil)
        #expect(parse("casa 999999999999999999999999999999999 pesos").amount == nil)
        #expect(parse("casa 10.001 millones").title == "Casa")
    }

    @Test(arguments: [
        ("taxi 15 mil", bogota(2026, 12, 25, 15, 30)),
        ("taxi hoy 15 mil", bogota(2026, 12, 25, 15, 30)),
        ("taxi 15 mil esta mañana", bogota(2026, 12, 25, 15, 30)),
        ("ayer taxi 15 mil", bogota(2026, 12, 24, 15, 30)),
        ("anoche taxi 15 mil", bogota(2026, 12, 24, 15, 30)),
        ("taxi anteayer 15 mil", bogota(2026, 12, 23, 15, 30)),
        ("taxi antier 15 mil", bogota(2026, 12, 23, 15, 30)),
        ("taxi antes de ayer 15 mil", bogota(2026, 12, 23, 15, 30)),
        ("taxi hace 3 días 15 mil", bogota(2026, 12, 22, 15, 30)),
        ("taxi hace una semana 15 mil", bogota(2026, 12, 18, 15, 30)),
        ("taxi el lunes 15 mil", bogota(2026, 12, 21, 15, 30)),
        ("taxi del sábado 15 mil", bogota(2026, 12, 19, 15, 30)),
        ("taxi el miércoles pasado 15 mil", bogota(2026, 12, 23, 15, 30)),
        // Said on a Friday.
        ("taxi el viernes 15 mil", bogota(2026, 12, 18, 15, 30)),
        ("taxi este viernes 15 mil", bogota(2026, 12, 25, 15, 30)),
        ("taxi el 5 de julio 15 mil", bogota(2026, 7, 5, 15, 30)),
        ("taxi el cinco de julio 15 mil", bogota(2026, 7, 5, 15, 30)),
        ("taxi el primero de diciembre 15 mil", bogota(2026, 12, 1, 15, 30)),
        ("taxi el 31 de diciembre 15 mil", bogota(2025, 12, 31, 15, 30)),
        ("taxi el 29 de febrero 15 mil", bogota(2024, 2, 29, 15, 30)),
        ("taxi el 5 de julio de 2024 15 mil", bogota(2024, 7, 5, 15, 30)),
        ("taxi 5/07 15 mil", bogota(2026, 7, 5, 15, 30)),
        ("taxi 5/07/25 15 mil", bogota(2025, 7, 5, 15, 30)),
    ])
    func dates(text: String, date: Date) {
        let entry = parse(text)
        #expect(entry.date == date)
        #expect(entry.title == "Taxi")
        #expect(entry.amount == cop(15_000))
    }

    @Test func impossibleOrFutureDatesStayInTheTitle() {
        for title in ["Evento 31 de junio", "Evento 5 de julio de 2030", "Evento 40/13"] {
            let entry = parse(title + " 20 mil")
            #expect(entry.date == now)
            #expect(entry.title == title)
            #expect(entry.amount == cop(20_000))
        }
        #expect(parse("pago a Domingo 20 mil").date == now)
    }

    @Test func datesUseTheGivenTimeZone() {
        // 11:30 p. m. in Bogota is already the 26th in UTC.
        let late = bogota(2026, 12, 25, 23, 30)
        #expect(EntryParser.parse("taxi ayer", history: [Transaction](), now: late).date == bogota(2026, 12, 24, 23, 30))
    }

    @Test(arguments: [
        ("me pagaron el sueldo 3 millones", "Sueldo", 3_000_000),
        ("me pagaron 200 mil", "", 200_000),
        ("recibí 50 mil de Ana", "Ana", 50_000),
        ("salario 4.500.000", "Salario", 4_500_000),
        ("ingreso freelance 800 mil", "Freelance", 800_000),
        ("ingreso 800 mil", "Ingreso", 800_000),
        ("vendí la bici por 300 mil", "Vendí la bici", 300_000),
        ("me consignaron 100 mil", "", 100_000),
        ("me transfirieron 80 mil ayer", "", 80_000),
        ("Juan me pagó 50 mil", "Juan", 50_000),
        ("me transfirió Ana 1 millón 300", "Ana", 1_300_000),
        ("Cobré 300 mil por un trabajo", "Trabajo", 300_000),
    ])
    func income(text: String, title: String, pesos: Int64) {
        let entry = parse(text)
        #expect(entry.kind == .income)
        #expect(entry.title == title)
        #expect(entry.amount == cop(pesos))
    }

    @Test(arguments: ["pagué el salario de Ana 1 millón", "ingreso al museo 20 mil", "almuerzo 20 mil",
        "Pago nómina empleada 1 millón", "pago salario empleada 1 millón", "tubo de cobre 20 mil"])
    func notIncome(text: String) {
        #expect(parse(text).kind == .expense)
    }

    @Test func transfersAreCategorized() {
        #expect(parse("me consignaron 100 mil").categoryID == DefaultCategories.transfersID)
        #expect(parse("le transferí a Juan 50 mil").categoryID == DefaultCategories.transfersID)
        #expect(parse("le transferí a Juan 50 mil").title == "Juan")
    }

    @Test(arguments: [
        ("Netflix cada mes 38 mil", "Netflix", RecurrenceFrequency.monthly),
        ("Netflix 38 mil al mes", "Netflix", .monthly),
        ("gimnasio mensual 90 mil", "Gimnasio", .monthly),
        ("gimnasio 90 mil todos los meses", "Gimnasio", .monthly),
        ("clase de inglés cada semana 60 mil", "Clase de inglés", .weekly),
        ("aseo semanal 80 mil", "Aseo", .weekly),
        ("cuota cada quincena 100 mil", "Cuota", .biweekly),
        ("cuota cada 15 días 100 mil", "Cuota", .biweekly),
        ("cuota quincenal 100 mil", "Cuota", .biweekly),
        ("SOAT cada año 600 mil", "SOAT", .yearly),
        ("dominio anual 60 mil", "Dominio", .yearly),
    ])
    func frequencies(text: String, title: String, frequency: RecurrenceFrequency) {
        let entry = parse(text)
        #expect(entry.frequency == frequency)
        #expect(entry.title == title)
        #expect(entry.amount != nil)
    }

    @Test func repeatsOnADayOfTheMonth() {
        let entry = parse("arriendo 900 mil el 5 de cada mes")
        #expect(entry.title == "Arriendo")
        #expect(entry.amount == cop(900_000))
        #expect(entry.frequency == .monthly)
        #expect(entry.date == bogota(2026, 12, 5, 15, 30))
        #expect(parse("arriendo el día 28 de cada mes 900 mil").date == bogota(2026, 11, 28, 15, 30))
        #expect(parse("arriendo el 31 de cada mes 900 mil").date == bogota(2026, 10, 31, 15, 30))
        #expect(parse("arriendo el 40 de cada mes 900 mil").date == now)
    }

    @Test func repeatsOnAWeekday() {
        let entry = parse("fútbol todos los viernes 20 mil")
        #expect(entry.frequency == .weekly)
        #expect(entry.date == now)
        #expect(entry.title == "Fútbol")
        #expect(parse("fútbol cada lunes 20 mil").date == bogota(2026, 12, 21, 15, 30))
        #expect(parse("almuerzo 20 mil").frequency == nil)
    }

    @Test func tags() {
        #expect(parse("palomitas 20 mil #cine #Viaje").tags == ["cine", "viaje"])
        #expect(parse("palomitas #cine 20 mil").title == "Palomitas")
        #expect(parse("palomitas 20 mil etiqueta cine").tags == ["cine"])
        #expect(parse("palomitas 20 mil con la etiqueta cine").title == "Palomitas")
        #expect(parse("palomitas 20 mil hashtag cine").tags == ["cine"])
        #expect(parse("palomitas 20 mil etiquetas cine y viaje").tags == ["cine", "viaje"])
        #expect(parse("palomitas 20 mil etiquetas cine y viaje").title == "Palomitas")
        #expect(parse("palomitas 20 mil #cine #cine").tags == ["cine"])
        // A tag is never read as an amount or date.
        #expect(parse("fiesta #2026 #ayer").amount == nil)
        #expect(parse("fiesta #ayer").date == now)
    }

    @Test(arguments: [
        ("gasté 15 mil en taxi", "Taxi"),
        ("me gasté 15 mil en un taxi", "Taxi"),
        ("pagué el arriendo 900 mil", "Arriendo"),
        ("compré un café 5 mil", "Café"),
        ("compré pan en El Corral 5 mil", "Pan en El Corral"),
        ("gasté 35 mil en El Corral", "El Corral"),
        ("gasté 35 mil en el corral", "Corral"),
        ("El Corral 35 mil", "El Corral"),
        ("gasté 9 mil en la 80", "La 80"),
        ("el almuerzo me costó 15 mil", "El almuerzo"),
        ("en el Éxito gasté 45 mil en mercado", "Éxito en mercado"),
        ("Dr. García 80 mil.", "Dr. García"),
        ("almuerzo, 15 mil.", "Almuerzo"),
        ("15 mil", ""),
        ("gasté 15 mil pesos", ""),
        ("gasto de oficina 15 mil", "Oficina"),
    ])
    func titles(text: String, title: String) {
        #expect(parse(text).title == title)
    }

    @Test func titleLength() {
        let entry = parse(String(repeating: "largo ", count: 60) + "15 mil")
        #expect(entry.title.count <= ManualEntryDraft.maxMerchantLength)
        #expect(entry.amount == cop(15_000))
    }

    @Test func everythingAtOnce() {
        let entry = parse("Ayer pagué 38.900 pesos de Netflix cada mes #casa")
        #expect(entry == ParsedEntry(
            title: "Netflix", amount: cop(38_900), kind: .expense, date: bogota(2026, 12, 24, 15, 30),
            categoryID: DefaultCategories.entertainmentID, tags: ["casa"], frequency: .monthly
        ))
    }

    @Test(arguments: [
        ("Almuerzo", DefaultCategories.restaurantsID), ("Tacos", DefaultCategories.restaurantsID),
        ("Uber", DefaultCategories.transportID), ("Uber Eats", DefaultCategories.restaurantsID),
        ("Taxi al aeropuerto", DefaultCategories.transportID), ("Mercado", DefaultCategories.groceriesID),
        ("Mercado Libre", DefaultCategories.shoppingID), ("Éxito Calle 80", DefaultCategories.groceriesID),
        ("D1", DefaultCategories.groceriesID), ("Arriendo", DefaultCategories.homeID),
        ("Recibo de la luz", DefaultCategories.utilitiesID), ("Factura EPM", DefaultCategories.utilitiesID),
        ("Farmatodo", DefaultCategories.healthID), ("Gimnasio", DefaultCategories.healthID),
        ("Cine Colombia", DefaultCategories.entertainmentID), ("McDonald's", DefaultCategories.restaurantsID),
        ("Zapatos", DefaultCategories.shoppingID), ("Matrícula", DefaultCategories.educationID),
        ("Nequi a Juan", DefaultCategories.transfersID),
    ])
    func keywords(title: String, category: CategoryID) {
        #expect(EntryParser.suggestCategory(for: title, history: [Transaction]()) == category)
    }

    @Test func keywordsMatchWholeWords() {
        for title in ["", "  ", "Barranquilla", "Aguardiente", "Busco", "xyz"] {
            #expect(EntryParser.suggestCategory(for: title, history: [Transaction]()) == nil)
        }
    }

    @Test func historyWinsOverKeywords() {
        let history = [
            tx(1, .expense, bogota(2026, 11, 1), category: DefaultCategories.homeID, merchant: "Almuerzo"),
            tx(1, .expense, bogota(2026, 11, 9), category: DefaultCategories.educationID, merchant: "almuerzo"),
            tx(1, .expense, bogota(2026, 11, 5), category: DefaultCategories.healthID, merchant: "Almuerzo"),
            tx(1, .income, bogota(2026, 11, 20), category: DefaultCategories.otherID, merchant: "Almuerzo"),
        ]
        #expect(parse("ALMUERZO 15 mil", history: history).categoryID == DefaultCategories.educationID)
        #expect(EntryParser.suggestCategory(for: "Almuerzo", kind: .income, history: history) == DefaultCategories.otherID)
        #expect(parse("almuerzo familiar 15 mil", history: history).categoryID == DefaultCategories.restaurantsID)
    }

    @Test func incomeIgnoresPurchaseKeywords() {
        #expect(EntryParser.suggestCategory(for: "Libro", kind: .income, history: [Transaction]()) == nil)
        #expect(EntryParser.suggestCategory(for: "Nequi", kind: .income, history: [Transaction]()) == DefaultCategories.transfersID)
    }

    @Test func survivesOddInput() {
        for text in ["$", "$$$", "#", "# #", "mil", "y", "medio", "y y y", "🍔🍔", "🍔 15 mil", "1/2/3/4", "/", "5 de", "hace", "cada", "$ $ 5 mil", "-15000", "de de de", "etiqueta", "etiquetas", "٣ mil", "½ mil"] {
            _ = parse(text)
        }
        #expect(parse("🍔 15 mil").title == "🍔")
        #expect(parse("🍔 15 mil").amount == cop(15_000))
        #expect(parse("#").title.count <= 1)
    }
}
