/// Words that point to a default category, for titles the user has not written before.
enum CategoryKeywords {
    /// `key` is a `Dedupe.normalizeMerchant` result. Whole words only; the longest phrase wins ("uber eats" over
    /// "uber"), then the first one in the title. Plurals are matched too.
    static func category(forNormalized key: String) -> CategoryID? {
        let words = key.split(separator: " ").map(String.init)
        for length in stride(from: min(longest, words.count), through: 1, by: -1) {
            for start in 0...(words.count - length) {
                let phrase = words[start..<(start + length)]
                if let match = table[phrase.joined(separator: " ")] { return match }
                if let match = table[phrase.map(singular).joined(separator: " ")] { return match }
            }
        }
        return nil
    }

    /// "tacos" → "taco", "mercados" → "mercado", "peajes" → "peaje". Good enough to look up the table.
    private static func singular(_ word: String) -> String {
        word.count > 3 && word.hasSuffix("s") ? String(word.dropLast()) : word
    }

    private static let longest = 3

    private static let table: [String: CategoryID] = {
        var table: [String: CategoryID] = [:]
        for (id, phrases) in phrases {
            for phrase in phrases.split(separator: ",") {
                table[phrase.split(whereSeparator: \.isWhitespace).joined(separator: " ")] = id
            }
        }
        return table
    }()

    /// Normalized: lowercase, no accents, punctuation as spaces. Singular unless the plural ends otherwise.
    private static let phrases: [(CategoryID, String)] = [
        (DefaultCategories.groceriesID, """
        mercado, supermercado, super, exito, almacenes exito, carulla, jumbo, olimpica, d1, ara, isimo, makro, pricesmart,
        surtimax, surtimayorista, la 14, la vaquita, tienda, minimercado, plaza, verdura, fruta, fruver, legumbre,
        carne, carniceria, huevo, leche, pan, panaderia, arroz, aguacate, papel higienico, aseo, detergente
        """),
        (DefaultCategories.restaurantsID, """
        restaurante, almuerzo, desayuno, cena, comida, corrientazo, onces, cafe, cafeteria, tinto, juan valdez, oma, tostao,
        starbucks, hamburguesa, burger, burger king, mcdonald, corral, pizza, pizzeria, taco, sushi, perro caliente, empanada,
        arepa, bandeja paisa, helado, crepes, crepes waffles, kfc, frisby, subway, dominos, papa johns, rappi, ifood,
        didi food, uber eats, domicilio, cerveza, bar, trago, coctel, asado, asadero, pollo, jugo, postre, snack, propina
        """),
        (DefaultCategories.transportID, """
        taxi, uber, didi, cabify, indrive, yango, picap, bus, buseta, flota, metro, metrocable, transmilenio, sitp,
        tullave, civica, pasaje, transporte, gasolina, tanqueada, combustible, terpel, texaco, primax, esso, peaje, flypass,
        parqueadero, parking, moto, carro, taller, mecanico, llanta, soat, tecnomecanica, lavada carro, bicicleta, patineta,
        vuelo, tiquete, avion, avianca, latam, wingo, jetsmart
        """),
        (DefaultCategories.homeID, """
        arriendo, alquiler, administracion, hogar, casa, apartamento, apto, hipoteca, mueble, homecenter, easy, ikea, corona,
        ferreteria, pintura, plomero, electricista, cerrajero, trasteo, colchon, nevera, lavadora, empleada, cobija, vajilla
        """),
        (DefaultCategories.utilitiesID, """
        servicio, servicios publicos, luz, agua, gas, energia, acueducto, alcantarillado, enel, codensa, epm, emcali, vanti,
        etb, internet, wifi, celular, plan celular, recarga, claro, movistar, tigo, wom, virgin mobile, telefono, factura,
        recibo, recibo luz, recibo agua, recibo gas, icloud, google one
        """),
        (DefaultCategories.healthID, """
        farmacia, drogueria, drogas la rebaja, la rebaja, cruz verde, farmatodo, medicamento, medicina, pastilla, medico,
        doctor, doctora, cita medica, odontologo, odontologia, dentista, terapia, psicologo, psicologa, eps, prepagada,
        medicina prepagada, copago, examen medico, laboratorio, optica, gafas, vacuna, hospital, clinica, gimnasio, gym,
        smart fit, bodytech
        """),
        (DefaultCategories.entertainmentID, """
        cine, cine colombia, cinemark, cinepolis, procinal, pelicula, netflix, spotify, disney, disney plus, hbo,
        prime video, amazon prime, youtube, youtube premium, crunchyroll, concierto, teatro, boleta, tuboleta, museo, juego,
        videojuego, playstation, xbox, nintendo, steam, fiesta, discoteca, bolos, parque, paseo, viaje, hotel, airbnb, finca
        """),
        (DefaultCategories.shoppingID, """
        ropa, zapato, tenis, camisa, camiseta, pantalon, jean, vestido, chaqueta, bolso, reloj, zara, arturo calle, koaj,
        h m, adidas, nike, falabella, alkosto, ktronix, amazon, mercado libre, mercadolibre, temu, shein, aliexpress,
        centro comercial, regalo, maquillaje, perfume, peluqueria, barberia, corte pelo, audifono, computador, miniso
        """),
        (DefaultCategories.educationID, """
        universidad, colegio, matricula, semestre, pension colegio, curso, clase, diplomado, libro, libreria, panamericana,
        cuaderno, utiles, utiles escolares, papeleria, fotocopia, impresion, icetex, platzi, udemy, coursera, duolingo,
        ingles, educacion
        """),
        (DefaultCategories.transfersID, """
        transferencia, transfiya, consignacion, giro, nequi, daviplata, bre b, efecty, supergiros, retiro, retiro cajero,
        cajero, prestamo
        """),
    ]
}
