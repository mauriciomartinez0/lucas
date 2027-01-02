import Foundation
import PulsoCore

/// A local record the way Bitácora stores it.
struct LinkExport {
    var table: LinkTable
    var localID: String
    /// When it last changed here.
    var changedAt: Date
    /// Compared with `Link.base` to know what changed.
    var tracked: JSONValue.Object
    /// Written only when the record is new on the server; from then on they belong to Bitácora.
    var initial: JSONValue.Object = [:]
    /// Written whenever something else changes.
    var stamps: JSONValue.Object = [:]
}

/// The links by both of their IDs.
struct LinkIndex {
    private(set) var byKey: [String: Link] = [:]
    private var byLocalID: [String: String] = [:]

    init(_ links: some Sequence<Link>) { for link in links { set(link) } }

    mutating func set(_ link: Link) {
        byKey[link.key] = link
        guard let localID = link.localID else { return }
        let local = Link.key(link.table.rawValue, localID)
        // After a deletion and a new start there can be two; the one that is alive counts.
        if let other = byLocalID[local].flatMap({ byKey[$0] }), other.key != link.key, other.localID == localID, link.isDeleted { return }
        byLocalID[local] = link.key
    }

    subscript(table: LinkTable, remote id: String) -> Link? { byKey[Link.key(table.rawValue, id)] }
    subscript(table: LinkTable, local id: String) -> Link? {
        byLocalID[Link.key(table.rawValue, id)].flatMap { byKey[$0] }.flatMap { $0.localID == id ? $0 : nil }
    }

    func remoteCategory(_ id: CategoryID) -> String { self[.categories, local: id.rawValue]?.remoteID ?? id.rawValue }

    /// «Sin categoría» is Otros here. A category that has not arrived keeps its ID and shows as Otros until it does.
    func localCategory(_ remoteID: String?) -> CategoryID {
        guard let remoteID else { return DefaultCategories.otherID }
        guard let link = self[.categories, remote: remoteID] else { return CategoryID(rawValue: remoteID) }
        return link.isDeleted ? DefaultCategories.otherID : CategoryID(rawValue: link.localID ?? remoteID)
    }
}

enum LinkMapping {
    static let origin: JSONValue = .string("lucas")

    // MARK: Movements

    static func table(_ kind: TransactionKind) -> LinkTable { kind == .income ? .incomes : .expenses }

    /// Only the Personal list is shared.
    static func isShared(_ movement: LinkSnapshot.Movement) -> Bool {
        movement.deletedAt == nil && movement.value.listID == .personal
    }

    static func export(_ t: Transaction, index: LinkIndex) -> LinkExport {
        let id = t.id.uuidString.lowercased()
        var tracked: JSONValue.Object = [
            "date": .string(LinkDates.day(t.date)),
            "at": .string(LinkDates.instant(t.date)),
            "amount": pesos(t.amount),
            "description": .string(t.merchant ?? ""),
            "categoryId": .string(index.remoteCategory(t.categoryID)),
            "origin": origin,
        ]
        if let note = t.note, !note.isEmpty { tracked["note"] = .string(note) }
        if !t.tags.isEmpty { tracked["tags"] = .array(t.tags.map(JSONValue.string)) }
        if let account = t.accountID { tracked["accountId"] = .string(account.rawValue) }
        if let external = t.externalID { tracked["externalId"] = .string(external) }
        var initial: JSONValue.Object = ["id": .string(id), "createdAt": milliseconds(t.createdAt)]
        if t.kind == .expense {
            initial["kind"] = .string("gasto")
            initial["pending"] = .number(0)
        }
        return LinkExport(table: table(t.kind), localID: id, changedAt: t.updatedAt, tracked: tracked, initial: initial)
    }

    /// The movement a record of Bitácora describes, or `nil` if the app should not show it: a payment still pending,
    /// or something it can't read.
    static func movement(
        _ data: JSONValue.Object, table: LinkTable, id: UUID, onto local: Transaction?, changedAt: Date, index: LinkIndex
    ) -> Transaction? {
        guard data["pending"]?.flag != true, let amount = data["amount"]?.number, let money = money(amount), money.isPositive,
              money <= ManualEntryDraft.maxAmount, let day = data["date"]?.string else { return nil }
        let createdAt = data["createdAt"]?.number.flatMap(date(milliseconds:))
        guard let date = LinkDates.date(on: day, at: data["at"]?.string.flatMap(LinkDates.parse), or: createdAt) else { return nil }

        var t = local ?? Transaction(id: id, amount: money, date: date, createdAt: createdAt ?? date)
        t.amount = money
        t.kind = table == .incomes ? .income : .expense
        // The server keeps milliseconds; the same moment must not lose the rest.
        if LinkDates.instant(t.date) != LinkDates.instant(date) { t.date = date }
        t.merchant = title(data["description"]?.string)
        t.note = data["note"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        t.tags = Tags.normalized(data["tags"]?.array?.compactMap(\.string) ?? [])
        t.accountID = data["accountId"]?.string.map(AccountID.init(rawValue:))
        t.externalID = data["externalId"]?.string ?? t.externalID
        // Without a category there, it stays where it is if that place is Otros.
        t.categoryID = index.localCategory(data["categoryId"]?.string)
        t.listID = .personal
        t.updatedAt = changedAt
        return t
    }

    /// Bitácora writes «Sin descripción» when the user leaves it empty.
    static func title(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty, text != "Sin descripción" else { return nil }
        return text
    }

    /// The ID of a movement here. Bitácora uses UUIDs; any other ID gives always the same one.
    static func movementID(_ remoteID: String) -> UUID {
        if let id = UUID(uuidString: remoteID) { return id }
        func hash(_ seed: UInt64) -> UInt64 {
            remoteID.utf8.reduce(seed) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        }
        var bytes = withUnsafeBytes(of: (hash(0xcbf2_9ce4_8422_2325).bigEndian, hash(0x6c62_272e_07bb_0142).bigEndian)) { Array($0) }
        bytes[6] = bytes[6] & 0x0f | 0x80
        bytes[8] = bytes[8] & 0x3f | 0x80
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    // MARK: Categories

    static func export(_ c: SpendingCategory, updatedAt: Date) -> LinkExport {
        LinkExport(
            table: .categories, localID: c.id.rawValue, changedAt: updatedAt,
            tracked: [
                "name": .string(c.name), "emoji": .string(c.emoji), "color": .string(c.colorHex),
                "hidden": .number(c.isHidden ? 1 : 0), "order": .number(Double(c.sortOrder)),
                "lucasId": .string(c.id.rawValue), "origin": origin,
            ],
            initial: [
                "id": .string(c.id.rawValue), "budget": .number(0), "tone": .string(tone(c.colorHex)),
                // Bitácora lists the categories by age.
                "createdAt": .number(Double(Int(updatedAt.timeIntervalSince1970 * 1000) + c.sortOrder)),
            ]
        )
    }

    static func category(_ data: JSONValue.Object, id: CategoryID, onto local: SpendingCategory?, nextOrder: Int) -> SpendingCategory? {
        guard let name = data["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        var c = local ?? SpendingCategory(
            id: id, name: name, emoji: "🏷️", colorHex: tint(data["tone"]?.string), sortOrder: nextOrder
        )
        c.name = name
        if let emoji = data["emoji"]?.string.flatMap(CategoryStyleOptions.singleEmoji) { c.emoji = emoji }
        if let color = data["color"]?.string, color.wholeMatch(of: #/#[0-9A-Fa-f]{6}/#) != nil { c.colorHex = color }
        if let hidden = data["hidden"] { c.isHidden = hidden.flag }
        if let order = data["order"]?.number.flatMap(Int.init(exactly:)) { c.sortOrder = order }
        return c
    }

    /// Bitácora paints with four colors.
    private static func tone(_ hex: String) -> String {
        switch hex.uppercased() {
        case DefaultCategories.Palette.groceries, DefaultCategories.Palette.transfers: "verde"
        case DefaultCategories.Palette.other, DefaultCategories.Palette.education, DefaultCategories.Palette.sky: "lila"
        case DefaultCategories.Palette.entertainment: "gris"
        default: "arena"
        }
    }

    private static func tint(_ tone: String?) -> String {
        switch tone {
        case "verde": DefaultCategories.Palette.transfers
        case "lila": DefaultCategories.Palette.other
        case "arena": DefaultCategories.Palette.home
        default: DefaultCategories.Palette.entertainment
        }
    }

    // MARK: What only this app writes

    /// Bitácora only shows the balance: it depends on every list and on the transfers, which are not shared.
    static func export(_ b: AccountBalance, now: Date) -> LinkExport {
        LinkExport(
            table: .accounts, localID: b.account.id.rawValue, changedAt: now,
            tracked: [
                "name": .string(b.account.name), "emoji": .string(b.account.emoji), "balance": pesos(b.balance),
                "order": .number(Double(b.account.sortOrder)), "origin": origin,
                // Sent once a day even if nothing moved, so Bitácora can say how recent the balance is.
                "day": .string(LinkDates.day(now)),
            ],
            initial: ["id": .string(b.account.id.rawValue)],
            stamps: ["updatedAt": milliseconds(now)]
        )
    }

    /// Bitácora announces the next ones; this app is the one that creates them.
    static func export(_ r: RecurringRule, now: Date, index: LinkIndex) -> LinkExport {
        let id = r.id.uuidString.lowercased()
        let days = Recurrence.upcomingDays(of: r, through: now.addingTimeInterval(62 * 86_400))
        return LinkExport(
            table: .recurring, localID: id, changedAt: now,
            tracked: [
                "kind": .string(r.kind == .income ? "ingreso" : "gasto"), "amount": pesos(r.amount),
                "description": .string(r.merchant ?? ""), "categoryId": .string(index.remoteCategory(r.categoryID)),
                "frequency": .string(r.frequency.rawValue), "next": .array(days.map { .string(LinkDates.text($0)) }), "origin": origin,
            ],
            initial: ["id": .string(id)]
        )
    }

    // MARK: Values

    static func pesos(_ money: Money) -> JSONValue {
        .number(Double(money.minorUnits) / Double(money.currency.minorUnitsPerMajor))
    }

    static func money(_ pesos: Double) -> Money? {
        let minor = (pesos * Double(Currency.cop.minorUnitsPerMajor)).rounded()
        return Int64(exactly: minor).map { Money(minorUnits: $0) }
    }

    static func milliseconds(_ date: Date) -> JSONValue { .number((date.timeIntervalSince1970 * 1000).rounded()) }

    private static func date(milliseconds: Double) -> Date? {
        // Up to the year 9999; a wrong number must not become a date the calendar can't handle.
        (0..<253_402_300_800_000).contains(milliseconds) ? Date(timeIntervalSince1970: milliseconds / 1000) : nil
    }
}

/// Days as «2027-01-31», in Bogota, and instants as ISO 8601.
enum LinkDates {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .bogota
        return calendar
    }()

    static func day(_ date: Date) -> String { text(CalendarDay(containing: date)) }

    static func text(_ day: CalendarDay) -> String {
        func pad(_ value: Int, _ width: Int) -> String {
            let digits = String(value)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }
        return "\(pad(day.year, 4))-\(pad(day.month, 2))-\(pad(day.day, 2))"
    }

    private static let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    /// To the nearest millisecond. The style cuts instead of rounding, hence the small push.
    static func instant(_ date: Date) -> String {
        let milliseconds = (date.timeIntervalSince1970 * 1000).rounded()
        return Date(timeIntervalSince1970: (milliseconds + 0.4) / 1000).formatted(style)
    }

    static func parse(_ text: String) -> Date? {
        (try? Date(text, strategy: style)) ?? (try? Date(text, strategy: .iso8601))
    }

    /// The moment of a movement on `day`. If its time was of another day, the day was corrected later and the time
    /// still holds. Without a time, the one when it was written down counts if it was that same day; if not, noon.
    static func date(on day: String, at moment: Date?, or createdAt: Date?) -> Date? {
        let parts = day.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard day.utf8.count == 10, parts.count == 3, let year = parts[0], let month = parts[1], let number = parts[2] else { return nil }
        var components = DateComponents(year: year, month: month, day: number, hour: 12)
        guard let noon = calendar.date(from: components), self.day(noon) == day else { return nil }
        if let moment {
            if self.day(moment) == day { return moment }
            let time = calendar.dateComponents([.hour, .minute, .second], from: moment)
            (components.hour, components.minute, components.second) = (time.hour, time.minute, time.second)
            return calendar.date(from: components)
        }
        if let createdAt, self.day(createdAt) == day { return createdAt }
        return noon
    }
}
