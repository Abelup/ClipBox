import AppKit
import CryptoKit
import Foundation
import SQLite3
import SwiftUI

struct ClipRow: Identifiable, Equatable {
    let id: Int
    let title: String
    let content: String
    let kind: String
    let lang: String
    let date: String
    let favorite: Bool
    let tags: String
    let descriptionText: String
    let byteSize: Int

    init(
        id: Int,
        title: String,
        content: String,
        kind: String,
        date: String,
        favorite: Bool,
        lang: String = "plaintext",
        tags: String = "",
        descriptionText: String = "",
        byteSize: Int = 0
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.kind = kind
        self.lang = lang
        self.date = date
        self.favorite = favorite
        self.tags = tags
        self.descriptionText = descriptionText
        self.byteSize = byteSize
    }

    var isImage: Bool { kind == "image" }

    var kindLabel: String {
        ["text": "文本", "color": "颜色", "code": "代码", "url": "链接", "json": "JSON", "image": "图片"][kind] ?? kind.uppercased()
    }

    var symbol: String {
        switch kind {
        case "code", "json": return "chevron.left.forwardslash.chevron.right"
        case "color": return "paintpalette"
        case "url": return "link"
        case "image": return "photo"
        case "text": return "text.alignleft"
        default: return "bookmark"
        }
    }

    var isPath: Bool {
        guard !isImage else { return false }
        let s = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.contains("\n") else { return false }
        return s.hasPrefix("/") || s.hasPrefix("~/") || s.hasPrefix("./")
    }

    var lineCount: Int {
        guard !content.isEmpty, !isImage else { return 0 }
        return content.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
    }

    var formattedByteSize: String {
        let bytes = byteSize > 0 ? byteSize : content.utf8.count
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return String(format: "%.0f KB", Double(bytes) / 1024.0) }
        return String(format: "%.1f MB", Double(bytes) / (1024.0 * 1024.0))
    }

    var displayMetaDate: String {
        guard !date.isEmpty else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        guard let parsed = formatter.date(from: String(date.prefix(19))) else {
            return String(date.dropFirst(5).prefix(11))
        }
        let now = Date()
        let diff = now.timeIntervalSince(parsed)
        if diff >= -60 && diff < 60 { return "刚刚" }
        if diff >= 60 && diff < 3600 { return "\(Int(diff / 60)) 分钟前" }
        let cal = Calendar.current
        let hm = DateFormatter()
        hm.locale = Locale(identifier: "en_US_POSIX")
        hm.dateFormat = "HH:mm"
        if cal.isDateInToday(parsed) { return "今天 \(hm.string(from: parsed))" }
        if cal.isDateInYesterday(parsed) { return "昨天 \(hm.string(from: parsed))" }
        return String(date.dropFirst(5).prefix(11))
    }

    var swatchColor: Color? {
        guard kind == "color" else { return nil }
        let s = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") {
            let hex = String(s.dropFirst())
            var value: UInt64 = 0
            guard Scanner(string: hex).scanHexInt64(&value) else { return nil }
            switch hex.count {
            case 3:
                let r = Double((value >> 8) & 0xF) / 15.0
                let g = Double((value >> 4) & 0xF) / 15.0
                let b = Double(value & 0xF) / 15.0
                return Color(red: r, green: g, blue: b)
            case 6:
                let r = Double((value >> 16) & 0xFF) / 255.0
                let g = Double((value >> 8) & 0xFF) / 255.0
                let b = Double(value & 0xFF) / 255.0
                return Color(red: r, green: g, blue: b)
            case 8:
                let r = Double((value >> 24) & 0xFF) / 255.0
                let g = Double((value >> 16) & 0xFF) / 255.0
                let b = Double((value >> 8) & 0xFF) / 255.0
                let a = Double(value & 0xFF) / 255.0
                return Color(red: r, green: g, blue: b, opacity: a)
            default:
                return nil
            }
        }
        return nil
    }
}

struct ClipCounts: Equatable {
    let history: Int
    let favorites: Int
    let snippets: Int
}

struct ClipStore {
    let path: String
    enum Failure: Error { case unavailable }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    static let maxImageBytes = 20 * 1024 * 1024 // 20 MB cap

    var imagesDirectory: URL {
        URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("images")
    }

    private static let imageLock = NSLock()

    private func managedImage(_ path: String) -> URL? {
        let name = (path as NSString).lastPathComponent
        let file = imagesDirectory.appendingPathComponent(name)
        guard path == "images/" + name || path == file.path,
              name.range(of: #"^img_[0-9a-f]{64}\.png$"#, options: .regularExpression) != nil,
              (try? imagesDirectory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
              let info = try? file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey]),
              info.isRegularFile == true, info.isSymbolicLink == false else { return nil }
        return file
    }

    func resolveImageURL(for row: ClipRow) -> URL? {
        row.isImage ? managedImage(row.content) : nil
    }

    func exportImage(_ row: ClipRow, to destination: URL) throws {
        guard let source = resolveImageURL(for: row),
              source.standardizedFileURL != destination.standardizedFileURL else { throw Failure.unavailable }
        let bytes = try Data(contentsOf: source)
        guard !bytes.isEmpty else { throw Failure.unavailable }
        try bytes.write(to: destination, options: .atomic)
    }

    func loadImage(for row: ClipRow) -> NSImage? {
        guard let url = resolveImageURL(for: row) else { return nil }
        return NSImage(contentsOf: url)
    }

    private func withDB<T>(write: Bool = false, create: Bool = false, _ run: (OpaquePointer) throws -> T) throws -> T {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        var flags = write ? SQLITE_OPEN_READWRITE : SQLITE_OPEN_READONLY
        if create { flags |= SQLITE_OPEN_CREATE }
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK, let db else {
            throw Failure.unavailable
        }
        sqlite3_busy_timeout(db, 500)
        return try run(db)
    }

    private func statement<T>(_ sql: String, write: Bool = false,
                              run: (OpaquePointer) throws -> T) throws -> T {
        try withDB(write: write) { db in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
                throw Failure.unavailable
            }
            defer { sqlite3_finalize(stmt) }
            return try run(stmt)
        }
    }

    func initSchemaIfNeeded() throws {
        guard path != ":memory:" else { return }
        try? FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        try withDB(write: true, create: true) { db in
            let firstRun = !tableHasColumn(db, table: "snippets", column: "id")
            let ddl = """
            CREATE TABLE IF NOT EXISTS clips (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                content TEXT NOT NULL,
                content_hash TEXT UNIQUE,
                type TEXT DEFAULT 'text',
                lang TEXT DEFAULT 'plaintext',
                char_count INTEGER DEFAULT 0,
                line_count INTEGER DEFAULT 0,
                is_favorite INTEGER DEFAULT 0,
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
            CREATE TABLE IF NOT EXISTS snippets (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                title TEXT NOT NULL,
                content TEXT NOT NULL,
                lang TEXT DEFAULT 'shell',
                tags TEXT DEFAULT '',
                description TEXT DEFAULT '',
                created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            );
            """
            guard sqlite3_exec(db, ddl, nil, nil, nil) == SQLITE_OK else {
                throw Failure.unavailable
            }
            guard firstRun else { return }
            var countStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM snippets", -1, &countStmt, nil) == SQLITE_OK,
               let cs = countStmt {
                defer { sqlite3_finalize(cs) }
                if sqlite3_step(cs) == SQLITE_ROW && sqlite3_column_int64(cs, 0) == 0 {
                    let seed = """
                    INSERT INTO snippets (title, content, lang, tags, description) VALUES
                    ('Git 撤销最近一次 Commit (保留修改)', 'git reset --soft HEAD~1', 'shell', 'git,常用', '撤销已提交但未推送的 commit，工作区改动保留'),
                    ('Docker 清理无用容器与镜像', 'docker system prune -a --volumes -f', 'shell', 'docker,运维', '清理停止的容器、悬空镜像及未挂载数据卷'),
                    ('Mac 查找占用端口的进程并终止', 'lsof -ti :8080 | xargs kill -9', 'shell', 'mac,运维', '快速释放被占用的开发端口');
                    """
                    _ = sqlite3_exec(db, seed, nil, nil, nil)
                }
            }
        }
    }

    static func detectTypeAndLang(_ text: String) -> (type: String, lang: String) {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return ("text", "plaintext") }

        if s.range(of: #"^https?://[^\s/$.?#].[^\s]*$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return ("url", "url")
        }
        if s.range(of: #"^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$"#, options: .regularExpression) != nil ||
           s.range(of: #"^rgba?\(\s*\d+\s*,\s*\d+\s*,\s*\d+(?:\s*,\s*[\d.]+\s*)?\)$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return ("color", "css")
        }
        if (s.hasPrefix("{") && s.hasSuffix("}")) || (s.hasPrefix("[") && s.hasSuffix("]")),
           let data = s.data(using: .utf8),
           (try? JSONSerialization.jsonObject(with: data)) != nil {
            return ("json", "json")
        }
        if s.range(of: #"\b(def |class |import |from \w+ import |if __name__ ==|print\(|elif )"#, options: .regularExpression) != nil {
            return ("code", "python")
        }
        if s.hasPrefix("#!/bin") ||
           s.range(of: #"\b(curl |chmod |docker |git |kubectl |grep |sudo |mkdir |npm |pnpm |yarn |swiftc )"#, options: .regularExpression) != nil {
            return ("code", "shell")
        }
        if s.range(of: #"\b(const |let |var |function|=>|export |console\.log)"#, options: .regularExpression) != nil {
            return ("code", "javascript")
        }
        if s.range(of: #"\b(SELECT |INSERT INTO |UPDATE |DELETE FROM |CREATE TABLE |DROP TABLE |JOIN |WHERE )"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return ("code", "sql")
        }
        if s.hasPrefix("<") && s.hasSuffix(">") && s.contains("</") {
            return ("code", "html")
        }
        if s.contains("\n") || s.count > 120 {
            return ("text", "markdown")
        }
        return ("text", "plaintext")
    }

    private static func sha256(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func nowString() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: Date())
    }

    @discardableResult
    func saveClip(_ content: String) throws -> Bool {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, content.utf8.count <= 1_000_000 else { return false }
        let hash = Self.sha256(Data(content.utf8))
        let (kind, lang) = Self.detectTypeAndLang(content)
        let charCount = content.count
        let lineCount = content.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        let ts = Self.nowString()

        let sql = """
        INSERT INTO clips (content, content_hash, type, lang, char_count, line_count, is_favorite, created_at, updated_at)
        VALUES (?1, ?2, ?3, ?4, ?5, ?6, 0, ?7, ?7)
        ON CONFLICT(content_hash) DO UPDATE SET updated_at = ?7
        """
        return try statement(sql, write: true) { s in
            sqlite3_bind_text(s, 1, content, -1, Self.transient)
            sqlite3_bind_text(s, 2, hash, -1, Self.transient)
            sqlite3_bind_text(s, 3, kind, -1, Self.transient)
            sqlite3_bind_text(s, 4, lang, -1, Self.transient)
            sqlite3_bind_int64(s, 5, Int64(charCount))
            sqlite3_bind_int64(s, 6, Int64(lineCount))
            sqlite3_bind_text(s, 7, ts, -1, Self.transient)
            guard sqlite3_step(s) == SQLITE_DONE else { throw Failure.unavailable }
            return true
        }
    }

    @discardableResult
    func saveImage(pngData: Data, width: Int, height: Int) throws -> Bool {
        Self.imageLock.lock()
        defer { Self.imageLock.unlock() }
        guard !pngData.isEmpty, pngData.count <= Self.maxImageBytes else { return false }
        try FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        guard try imagesDirectory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else { throw Failure.unavailable }

        let hash = "img_" + Self.sha256(pngData)
        let relPath = "images/\(hash).png"
        let fullURL = imagesDirectory.appendingPathComponent("\(hash).png")
        if !FileManager.default.fileExists(atPath: fullURL.path) {
            try pngData.write(to: fullURL, options: .atomic)
        }
        guard managedImage(relPath) != nil else { throw Failure.unavailable }

        let dims = width > 0 && height > 0 ? "\(width)×\(height)" : "png"
        let ts = Self.nowString()
        let sql = """
        INSERT INTO clips (content, content_hash, type, lang, char_count, line_count, is_favorite, created_at, updated_at)
        VALUES (?1, ?2, 'image', ?3, ?4, 1, 0, ?5, ?5)
        ON CONFLICT(content_hash) DO UPDATE SET updated_at = ?5
        """
        return try statement(sql, write: true) { s in
            sqlite3_bind_text(s, 1, relPath, -1, Self.transient)
            sqlite3_bind_text(s, 2, hash, -1, Self.transient)
            sqlite3_bind_text(s, 3, dims, -1, Self.transient)
            sqlite3_bind_int64(s, 4, Int64(pngData.count))
            sqlite3_bind_text(s, 5, ts, -1, Self.transient)
            guard sqlite3_step(s) == SQLITE_DONE else { throw Failure.unavailable }
            return true
        }
    }

    func counts() throws -> ClipCounts {
        try withDB { db in
            func scalar(_ sql: String) -> Int {
                var stmt: OpaquePointer?
                guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return 0 }
                defer { sqlite3_finalize(stmt) }
                return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int64(stmt, 0)) : 0
            }
            return ClipCounts(
                history: scalar("SELECT COUNT(*) FROM clips"),
                favorites: scalar("SELECT COUNT(*) FROM clips WHERE is_favorite = 1"),
                snippets: scalar("SELECT COUNT(*) FROM snippets")
            )
        }
    }

    // Preserved signature for MenuPicker, QuickPanel, and SearchTest.
    func search(_ query: String, scope: Int, limit: Int = 1000) throws -> [ClipRow] {
        try queryRows(query: query, scope: scope, typeFilter: "all", limit: limit)
    }

    private func tableHasColumn(_ db: OpaquePointer, table: String, column: String) -> Bool {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(\(table))", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return false
        }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let ptr = sqlite3_column_text(stmt, 1), String(cString: ptr) == column {
                return true
            }
        }
        return false
    }

    func queryRows(query: String, scope: Int, typeFilter: String = "all", limit: Int = 1000) throws -> [ClipRow] {
        try withDB { db in
            let isSnippet = (scope == 2)
            let table = isSnippet ? "snippets" : "clips"
            let hasLang = tableHasColumn(db, table: table, column: "lang")
            let hasDesc = isSnippet && tableHasColumn(db, table: table, column: "description")
            let hasChar = !isSnippet && tableHasColumn(db, table: table, column: "char_count")
            let sql = isSnippet ? """
            SELECT id,title,content,\(hasLang ? "lang" : "'shell'"),'',0,tags,\(hasDesc ? "description" : "''"),0 FROM snippets
            WHERE instr(lower(title),lower(?1)) OR instr(lower(content),lower(?1))
            OR instr(lower(tags),lower(?1)) ORDER BY id DESC LIMIT ?2
            """ : """
            SELECT id,'',content,type,updated_at,is_favorite,\(hasLang ? "lang" : "'plaintext'"),'',\(hasChar ? "char_count" : "0") FROM clips
            WHERE (?3=0 OR is_favorite=1)
              AND (?4='all' OR type=?4)
              AND (instr(lower(content),lower(?1)) OR (type='image' AND (instr('图片',lower(?1)) OR instr(lower(\(hasLang ? "lang" : "''")),lower(?1)))))
            ORDER BY updated_at DESC,id DESC LIMIT ?2
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
                throw Failure.unavailable
            }
            defer { sqlite3_finalize(s) }
            sqlite3_bind_text(s, 1, query, -1, Self.transient)
            sqlite3_bind_int64(s, 2, Int64(limit))
            if !isSnippet {
                sqlite3_bind_int(s, 3, scope == 1 ? 1 : 0)
                sqlite3_bind_text(s, 4, typeFilter, -1, Self.transient)
            }
            func text(_ i: Int32) -> String {
                sqlite3_column_text(s, i).map { String(cString: $0) } ?? ""
            }
            var rows = [ClipRow]()
            while true {
                switch sqlite3_step(s) {
                case SQLITE_DONE: return rows
                case SQLITE_ROW:
                    let content = text(2)
                    let kind = text(3)
                    let lang = isSnippet ? kind : text(6)
                    let preview: String
                    if kind == "image" {
                        preview = lang.isEmpty ? "图片" : "图片 \(lang)"
                    } else {
                        let rawTitle = isSnippet ? text(1) : content
                        preview = rawTitle.prefix(120).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                    }
                    rows.append(ClipRow(
                        id: Int(sqlite3_column_int64(s, 0)),
                        title: preview,
                        content: content,
                        kind: kind,
                        date: text(4),
                        favorite: sqlite3_column_int(s, 5) == 1,
                        lang: lang,
                        tags: isSnippet ? text(6) : "",
                        descriptionText: isSnippet ? text(7) : "",
                        byteSize: Int(sqlite3_column_int64(s, 8))
                    ))
                default: throw Failure.unavailable
                }
            }
        }
    }

    func setFavorite(_ id: Int, enabled: Bool) throws {
        try statement("UPDATE clips SET is_favorite=? WHERE id=?", write: true) { s in
            sqlite3_bind_int(s, 1, enabled ? 1 : 0)
            sqlite3_bind_int64(s, 2, Int64(id))
            guard sqlite3_step(s) == SQLITE_DONE, sqlite3_changes(sqlite3_db_handle(s)) == 1
            else { throw Failure.unavailable }
        }
    }

    func delete(_ id: Int, scope: Int) throws {
        if scope == 2 {
            try statement("DELETE FROM snippets WHERE id=?", write: true) { s in
                sqlite3_bind_int64(s, 1, Int64(id))
                guard sqlite3_step(s) == SQLITE_DONE, sqlite3_changes(sqlite3_db_handle(s)) == 1
                else { throw Failure.unavailable }
            }
            return
        }
        try removeClips(id: id)
    }

    func clearUnfavoritedHistory() throws {
        try removeClips(id: nil)
    }

    private func removeClips(id: Int?) throws {
        Self.imageLock.lock()
        defer { Self.imageLock.unlock() }
        let predicate = id == nil ? "is_favorite = 0" : "id = ?"
        let sql = "DELETE FROM clips WHERE " + predicate + " RETURNING CASE WHEN type='image' THEN content END"
        let paths = try statement(sql, write: true) { stmt -> [String] in
            if let id { sqlite3_bind_int64(stmt, 1, Int64(id)) }
            var images = [String]()
            var result = sqlite3_step(stmt)
            while result == SQLITE_ROW {
                if let ptr = sqlite3_column_text(stmt, 0) { images.append(String(cString: ptr)) }
                result = sqlite3_step(stmt)
            }
            guard result == SQLITE_DONE, id == nil || sqlite3_changes(sqlite3_db_handle(stmt)) == 1
            else { throw Failure.unavailable }
            return images
        }
        for path in paths {
            guard let url = managedImage(path) else { continue }
            do { try FileManager.default.removeItem(at: url) }
            catch { NSLog("ClipBox: image cleanup failed (%ld)", (error as NSError).code) }
        }
    }

    func createSnippet(title: String, content: String, lang: String, tags: String, description: String = "") throws {
        let sql = "INSERT INTO snippets (title, content, lang, tags, description) VALUES (?1, ?2, ?3, ?4, ?5)"
        try statement(sql, write: true) { s in
            sqlite3_bind_text(s, 1, title, -1, Self.transient)
            sqlite3_bind_text(s, 2, content, -1, Self.transient)
            sqlite3_bind_text(s, 3, lang, -1, Self.transient)
            sqlite3_bind_text(s, 4, tags, -1, Self.transient)
            sqlite3_bind_text(s, 5, description, -1, Self.transient)
            guard sqlite3_step(s) == SQLITE_DONE else { throw Failure.unavailable }
        }
    }
}
