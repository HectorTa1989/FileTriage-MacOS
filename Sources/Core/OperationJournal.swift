import Foundation
import SQLite3

/// Confined to OperationEngine. Every state transition and event is committed together.
final class OperationJournal {
    private var database: OpaquePointer?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            let error = failure(); sqlite3_close(database); database = nil; throw error
        }
        sqlite3_busy_timeout(database, 5_000)
        do {
            try execute("PRAGMA journal_mode=WAL;")
            try execute("PRAGMA synchronous=FULL;")
            try execute("CREATE TABLE IF NOT EXISTS operations (id TEXT PRIMARY KEY, updated REAL NOT NULL, payload TEXT NOT NULL);")
            try execute("CREATE TABLE IF NOT EXISTS events (sequence INTEGER PRIMARY KEY AUTOINCREMENT, operation_id TEXT NOT NULL, date REAL NOT NULL, payload TEXT NOT NULL);")
            try execute("PRAGMA user_version=1;")
        } catch { sqlite3_close(database); database = nil; throw error }
    }

    deinit { sqlite3_close(database) }

    private func failure() -> TriageError {
        TriageError("Journal: \(database.map { String(cString: sqlite3_errmsg($0)) } ?? "Could not open database")")
    }

    private func execute(_ sql: String) throws {
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else { throw failure() }
    }

    private func statement(_ sql: String) throws -> OpaquePointer {
        var result: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &result, nil) == SQLITE_OK, let result else { throw failure() }
        return result
    }

    private func bind(_ text: String, to stmt: OpaquePointer, at index: Int32) throws {
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_bind_text(stmt, index, text, -1, transient) == SQLITE_OK else { throw failure() }
    }

    func save(_ operation: TriageOperation) throws {
        let payload = String(decoding: try encoder.encode(operation), as: UTF8.self)
        try execute("BEGIN IMMEDIATE;")
        do {
            let update = try statement("INSERT INTO operations(id,updated,payload) VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET updated=excluded.updated,payload=excluded.payload;")
            defer { sqlite3_finalize(update) }
            try bind(operation.id.uuidString, to: update, at: 1)
            sqlite3_bind_double(update, 2, operation.updatedAt.timeIntervalSince1970)
            try bind(payload, to: update, at: 3)
            guard sqlite3_step(update) == SQLITE_DONE else { throw failure() }
            let event = try statement("INSERT INTO events(operation_id,date,payload) VALUES(?,?,?);")
            defer { sqlite3_finalize(event) }
            try bind(operation.id.uuidString, to: event, at: 1)
            sqlite3_bind_double(event, 2, operation.updatedAt.timeIntervalSince1970)
            try bind(payload, to: event, at: 3)
            guard sqlite3_step(event) == SQLITE_DONE else { throw failure() }
            try execute("COMMIT;")
        } catch { try? execute("ROLLBACK;"); throw error }
    }

    func all() throws -> [TriageOperation] {
        let query = try statement("SELECT payload FROM operations ORDER BY updated DESC;")
        defer { sqlite3_finalize(query) }
        var result: [TriageOperation] = []
        while true {
            let status = sqlite3_step(query)
            if status == SQLITE_DONE { return result }
            guard status == SQLITE_ROW, let text = sqlite3_column_text(query, 0) else { throw failure() }
            // Fail closed on corrupt rows instead of silently hiding an interrupted operation.
            result.append(try decoder.decode(TriageOperation.self, from: Data(String(cString: text).utf8)))
        }
    }
}
