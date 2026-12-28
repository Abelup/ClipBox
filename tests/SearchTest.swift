import Foundation
import SQLite3

@main struct SearchTest {
    static func main() throws {
        let path = NSTemporaryDirectory() + UUID().uuidString
        defer { try? FileManager.default.removeItem(atPath: path) }
        var db: OpaquePointer?
        precondition(sqlite3_open(path, &db) == SQLITE_OK)
        let sql = """
        CREATE TABLE clips(id INTEGER PRIMARY KEY, content, type, updated_at, is_favorite);
        INSERT INTO clips VALUES(1,'100% ABC  中文','text','2026-01-20 10:20:00',1),
            (2,'abc','code','2026-01-20 10:20:00',0);
        CREATE TABLE snippets(id INTEGER PRIMARY KEY, title, content, tags, lang);
        INSERT INTO snippets VALUES(1,'片段','select 1','常用','sql');
        """
        precondition(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)
        let store = ClipStore(path: path)
        let rows = try store.search("abc", scope: 0)
        precondition(rows.map(\.id) == [2,1])
        let fav = try store.search("%", scope: 1)
        precondition(fav.count == 1 && fav[0].content == "100% ABC  中文")
        let snips = try store.search("常用", scope: 2)
        precondition(snips.first?.content == "select 1")
        try store.setFavorite(2, enabled: true)
        let both = try store.search("", scope: 1)
        precondition(both.count == 2)
        try store.setFavorite(2, enabled: false)
        let result = try store.search("' OR 1=1", scope: 0)
        precondition(result.isEmpty)
        print("Search checks passed")
    }
}
