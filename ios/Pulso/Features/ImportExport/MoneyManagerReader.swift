import Foundation
import PulsoCore
import SQLite3

/// Reads a `.mmbak` file: the SQLite database of Money Manager (Realbyte) for iPhone.
enum MoneyManagerReader {
    /// The file is not a backup of Money Manager for iPhone, or it is damaged.
    struct UnreadableFile: Error {}

    /// True for any SQLite database; `read` finds out whether it is one of Money Manager.
    static func canRead(_ url: URL) throws -> Bool {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let signature = Data("SQLite format 3\0".utf8)
        return try file.read(upToCount: signature.count) == signature
    }

    /// Works on a temporary copy, so the user's file is never changed.
    static func read(_ url: URL) throws -> MoneyManagerBackup {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let copy = folder.appending(path: "backup.sqlite")
        try FileManager.default.copyItem(at: url, to: copy)

        var database: OpaquePointer?
        defer { sqlite3_close_v2(database) }
        // Not read-only: SQLite can't open a database in WAL mode without creating its side files.
        guard sqlite3_open_v2(copy.path(percentEncoded: false), &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
              let database else { throw UnreadableFile() }

        return MoneyManagerBackup(
            accounts: try rows("SELECT ZUID, ZNICNAME, ZGROUPUID, ZISDEL FROM ZASSET ORDER BY ZORDER, Z_PK", in: database) {
                .init(id: $0.text(0), name: $0.text(1), groupID: $0.text(2), isDeleted: $0.flag(3))
            },
            // Main categories first: a subcategory may have the same name.
            categories: try rows("SELECT ZUID, ZNAME, ZPUID FROM ZCATEGORY ORDER BY ZDOTYPE DESC, ZSTATUS, ZORDER, Z_PK", in: database) {
                .init(id: $0.text(0), name: $0.text(1), parentID: $0.text(2))
            },
            entries: try rows("""
                SELECT ZUID, ZDO_TYPE, ZAMOUNT, ZCURRENCYUID, ZDATE, ZCONTENT, ZMEMO, ZASSETUID, ZCATEGORYUID, ZTOASSETUID, ZTXUIDTRANS
                FROM ZINOUTCOME WHERE COALESCE(ZISDEL, 0) = 0 ORDER BY ZDATE, Z_PK
                """, in: database) {
                .init(
                    id: $0.text(0), type: $0.text(1), amount: $0.number(2),
                    // "COP_COP": the currency and the main one.
                    currencyCode: String($0.text(3).prefix(3)),
                    date: Date(timeIntervalSinceReferenceDate: $0.number(4)),
                    title: $0.text(5), note: $0.text(6), accountID: $0.text(7), categoryID: $0.text(8),
                    otherAccountID: $0.text(9), transferID: $0.text(10)
                )
            }
        )
    }

    private struct Row {
        let statement: OpaquePointer

        func text(_ column: Int32) -> String { sqlite3_column_text(statement, column).map { String(cString: $0) } ?? "" }
        func number(_ column: Int32) -> Double { sqlite3_column_double(statement, column) }
        func flag(_ column: Int32) -> Bool { sqlite3_column_int(statement, column) != 0 }
    }

    private static func rows<Value>(_ query: String, in database: OpaquePointer, _ make: (Row) -> Value) throws -> [Value] {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK, let statement else { throw UnreadableFile() }
        var values: [Value] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: values.append(make(Row(statement: statement)))
            case SQLITE_DONE: return values
            default: throw UnreadableFile()
            }
        }
    }
}
