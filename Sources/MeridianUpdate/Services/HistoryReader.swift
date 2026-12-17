import Foundation
import SQLite3

struct QuoteSeries: Identifiable {
    let id: Int64
    let title: String
}

struct Quote: Identifiable {
    let id, open, high, low, close, volume: String
}

enum HistoryReader {
    static func markets(_ file: URL) throws -> [Market] {
        let entries: [(String, String, String, Bar)] = try query(file, """
            SELECT code, name, source, time, open, high, low, close, volume
            FROM daily ORDER BY code, time
            """) { s in
            func text(_ i: Int32) -> String { String(cString: sqlite3_column_text(s, i)) }
            let bar = Bar(day: text(3), open: sqlite3_column_double(s, 4),
                          high: sqlite3_column_double(s, 5), low: sqlite3_column_double(s, 6),
                          close: sqlite3_column_double(s, 7),
                          volume: sqlite3_column_type(s, 8) == SQLITE_NULL ? nil : sqlite3_column_double(s, 8))
            return (text(0), text(1), text(2), bar)
        }
        let order = ["NDX","GSPC","DJI","CSI300","HSI","N225"]
        return Dictionary(grouping: entries, by: { $0.0 }).map { key, rows in
            Market(id: key, name: rows[0].1, source: rows[0].2, bars: rows.map { $0.3 })
        }.sorted { (order.firstIndex(of: $0.id) ?? 99) < (order.firstIndex(of: $1.id) ?? 99) }
    }
    private static func query<T>(_ file: URL, _ sql: String, id: Int64? = nil,
                                 map: (OpaquePointer) -> T) throws -> [T] {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        sqlite3_busy_timeout(db, 1000)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if let id { sqlite3_bind_int64(statement, 1, id) }
        var values = [T]()
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: values.append(map(statement))
            case SQLITE_DONE: return values
            default: throw CocoaError(.fileReadUnknown)
            }
        }
    }

    static func series(_ file: URL) throws -> [QuoteSeries] {
        try query(file, """
            SELECT id, name, interval, source FROM series
            ORDER BY interval, CASE WHEN code='CSI300' AND source<>'akshare_sina' THEN 1 ELSE 0 END, id
            """) { s in
            let name = String(cString: sqlite3_column_text(s, 1))
            let interval = String(cString: sqlite3_column_text(s, 2)) == "1d" ? "日线" : "小时线"
            let source = String(cString: sqlite3_column_text(s, 3))
            let label = ["yahoo": "Yahoo Finance", "csindex": "中证指数", "akshare_sina": "AKShare · 新浪"][source] ?? source
            return QuoteSeries(id: sqlite3_column_int64(s, 0), title: "\(name) · \(interval) · \(label)")
        }
    }

    static func prices(_ file: URL, id: Int64) throws -> [Quote] {
        try query(file, """
            SELECT time,open,high,low,close,volume FROM bars WHERE series_id=? ORDER BY time DESC
            """, id: id) { s in
            func field(_ i: Int32) -> String {
                guard let value = sqlite3_column_text(s, i) else { return "—" }
                return String(cString: value)
            }
            return Quote(id: field(0), open: field(1), high: field(2), low: field(3),
                         close: field(4), volume: field(5))
        }
    }
}
