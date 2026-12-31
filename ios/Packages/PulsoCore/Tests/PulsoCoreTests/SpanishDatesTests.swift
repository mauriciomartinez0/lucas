import Foundation
import Testing
@testable import PulsoCore

@Suite("SpanishDates")
struct SpanishDatesTests {
    // 2026-11-23 is a Monday.
    private let now = bogota(2026, 11, 28, 18, 30)

    @Test func monthNames() {
        #expect(SpanishDates.monthName(11) == "noviembre")
        #expect(SpanishDates.shortMonthName(10) == "oct")
        #expect(SpanishDates.monthYear(month(2026, 11)) == "Noviembre 2026")
        #expect(SpanishDates.monthYear(month(2027, 1)) == "Enero 2027")
    }

    @Test func dayHeaders() {
        let today = CalendarDay(containing: now)
        #expect(SpanishDates.dayHeader(today, today: today) == "Hoy")
        #expect(SpanishDates.dayHeader(CalendarDay(containing: bogota(2026, 11, 27)), today: today) == "Ayer")
        #expect(SpanishDates.dayHeader(CalendarDay(containing: bogota(2026, 11, 23)), today: today) == "Lunes 23 de noviembre")
        #expect(SpanishDates.dayHeader(CalendarDay(containing: bogota(2025, 11, 24)), today: today) == "Lunes 24 de noviembre de 2025")
        #expect(SpanishDates.dayHeader(CalendarDay(containing: bogota(2026, 11, 25)), today: today) == "Miércoles 25 de noviembre")
        let jan1 = CalendarDay(containing: bogota(2027, 1, 1))
        #expect(SpanishDates.dayHeader(CalendarDay(containing: bogota(2026, 12, 31)), today: jan1) == "Ayer")
    }

    @Test func times() {
        #expect(SpanishDates.time(bogota(2026, 11, 28, 14, 15)) == "2:15 p. m.")
        #expect(SpanishDates.time(bogota(2026, 11, 28, 9, 5)) == "9:05 a. m.")
        #expect(SpanishDates.time(bogota(2026, 11, 28, 12, 0)) == "12:00 p. m.")
        #expect(SpanishDates.time(bogota(2026, 11, 28, 0, 7)) == "12:07 a. m.")
    }

    @Test func relativeLabels() {
        #expect(SpanishDates.relativeShort(bogota(2026, 11, 28, 14, 15), now: now) == "Hoy, 2:15 p. m.")
        #expect(SpanishDates.relativeShort(bogota(2026, 11, 27, 14, 15), now: now) == "Ayer")
        #expect(SpanishDates.relativeShort(bogota(2026, 11, 24, 14, 15), now: now) == "24 nov")
        #expect(SpanishDates.relativeShort(bogota(2025, 11, 24, 14, 15), now: now) == "24 nov 2025")
        #expect(SpanishDates.dateTimeCaption(bogota(2026, 11, 28, 14, 15), now: now) == "Hoy, 2:15 p. m.")
        #expect(SpanishDates.dateTimeCaption(bogota(2026, 11, 27, 14, 15), now: now) == "Ayer, 2:15 p. m.")
        #expect(SpanishDates.dateTimeCaption(bogota(2026, 11, 24, 14, 15), now: now) == "24 nov, 2:15 p. m.")
        #expect(SpanishDates.longDateTime(bogota(2026, 11, 23, 14, 15), now: now) == "Lunes 23 de noviembre, 2:15 p. m.")
    }

    @Test func midnightBoundaryUsesBogota() {
        // 04:30 UTC on the 28th is still the 27th in Bogota.
        let utc = Date(timeIntervalSince1970: bogota(2026, 11, 27, 23, 30).timeIntervalSince1970)
        #expect(CalendarDay(containing: utc).day == 27)
        #expect(CalendarDay(containing: bogota(2026, 11, 30)).adding(days: 1) == CalendarDay(containing: bogota(2026, 12, 1)))
    }

    @Test func pillFormats() {
        #expect(SpanishDates.numericDay(CalendarDay(containing: bogota(2026, 7, 5))) == "5/07/26")
        #expect(SpanishDates.numericDay(CalendarDay(containing: bogota(2009, 12, 25))) == "25/12/09")
        #expect(SpanishDates.mediumDay(CalendarDay(containing: bogota(2026, 12, 25))) == "25 dic 2026")
    }

    @Test func dayPillNamesTheDaysOfThisWeek() {
        func pill(_ day: Date, today: Date) -> String {
            SpanishDates.dayPill(CalendarDay(containing: day), today: CalendarDay(containing: today))
        }
        // Thursday; its week goes from Monday 28 to Sunday 3 January.
        let thursday = bogota(2026, 12, 31, 18, 30)
        #expect(pill(bogota(2026, 12, 31), today: thursday) == "jueves 31/12/26")
        #expect(pill(bogota(2026, 12, 30), today: thursday) == "miércoles 30/12/26")
        #expect(pill(bogota(2026, 12, 28), today: thursday) == "lunes 28/12/26")
        #expect(pill(bogota(2026, 12, 27), today: thursday) == "27/12/26")
        #expect(pill(bogota(2027, 1, 3), today: thursday) == "domingo 3/01/27")
        #expect(pill(bogota(2027, 1, 4), today: thursday) == "4/01/27")
        #expect(pill(bogota(2025, 12, 30), today: thursday) == "30/12/25")

        // Sunday still belongs to the week that ends; Monday starts another.
        let sunday = bogota(2027, 1, 3, 23, 59)
        #expect(pill(bogota(2026, 12, 28), today: sunday) == "lunes 28/12/26")
        let monday = bogota(2027, 1, 4, 0, 1)
        #expect(pill(bogota(2027, 1, 4), today: monday) == "lunes 4/01/27")
        #expect(pill(bogota(2027, 1, 3), today: monday) == "3/01/27")
    }
}
