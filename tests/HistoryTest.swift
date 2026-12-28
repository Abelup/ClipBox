import AppKit
import Carbon.HIToolbox

@main struct HistoryTest {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = ClipStore(path: root.appendingPathComponent("test.db").path)
        defer { try? FileManager.default.removeItem(at: root) }
        try store.initSchemaIfNeeded()
        try store.saveClip("sample")
        let rows = try store.search("", scope: 0)
        let dashboard = DashboardModel(store: store)
        dashboard.rows = rows
        let before = try store.counts()
        dashboard.selectScope(2)
        dashboard.deleteRow(rows[0])
        let after = try store.counts()
        var failures = [String]()
        precondition(!HotKeyCombo.validModifiers(UInt32(shiftKey)))
        precondition(HotKeyCombo.validModifiers(UInt32(cmdKey | shiftKey)))
        let mods = UInt32(cmdKey | controlKey | optionKey | shiftKey)
        let original = HotKeyCombo(keyCode: UInt32(kVK_F17), carbonModifiers: mods)
        let taken = HotKeyCombo(keyCode: UInt32(kVK_F18), carbonModifiers: mods)
        let manager = HotKeyManager()
        var competing: EventHotKeyRef?
        let competingID = EventHotKeyID(signature: 0x54455354, id: 2)
        precondition(manager.register(original))
        precondition(RegisterEventHotKey(taken.keyCode, mods, competingID, GetApplicationEventTarget(), 0, &competing) == noErr)
        precondition(!manager.register(taken) && manager.currentCombo == original)
        var probe: EventHotKeyRef?
        precondition(RegisterEventHotKey(original.keyCode, mods, EventHotKeyID(signature: 0x54455354, id: 3),
                                         GetApplicationEventTarget(), 0, &probe) != noErr)
        UnregisterEventHotKey(competing)
        precondition(manager.register(taken))
        manager.unregister()
        func check(_ ok: Bool, _ name: String) {
            if !ok { failures.append(name) }
        }
        check(before.snippets == after.snippets, "stale delete crossed tables")
        let outside = root.appendingPathComponent("keep.png")
        let data = Data([1, 2, 3])
        try data.write(to: outside)
        try FileManager.default.createSymbolicLink(at: store.imagesDirectory.appendingPathComponent("link.png"), withDestinationURL: outside)
        for path in [outside.path, "images/../keep.png", "images/link.png", "images"] {
            let row = ClipRow(id: 8, title: "", content: path, kind: "image", date: "", favorite: false)
            check(store.resolveImageURL(for: row) == nil, "unowned image path: " + path.components(separatedBy: "/").last!)
        }
        let model = SearchModel(store: store)
        model.rows = rows
        model.selection = rows[0].id
        model.toggle()
        func settle() {
            let end = Date().addingTimeInterval(2)
            repeat { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
            while (dashboard.busy || model.busy) && Date() < end
        }
        settle()
        check(dashboard.counts.favorites == 1, "favorite did not sync")
        dashboard.selectScope(0)
        settle()
        model.deleteSelected()
        settle()
        check(dashboard.counts.history == 0, "delete did not sync")
        try store.saveImage(pngData: data, width: 1, height: 1)
        let image = try store.search("", scope: 0)[0]
        let url = store.resolveImageURL(for: image)!
        try store.exportImage(image, to: outside)
        let oldBytes = try Data(contentsOf: outside)
        check(oldBytes == data, "image export failed")
        try store.setFavorite(image.id, enabled: true)
        try store.clearUnfavoritedHistory()
        check(FileManager.default.fileExists(atPath: url.path), "favorite image lost")
        try store.setFavorite(image.id, enabled: false)
        try store.clearUnfavoritedHistory()
        check(!FileManager.default.fileExists(atPath: url.path), "image not cleaned")
        do {
            try store.exportImage(image, to: outside)
            failures.append("missing image exported")
        } catch {
            check(try Data(contentsOf: outside) == oldBytes, "export erased destination")
        }
        let snippets = try store.search("", scope: 2)
        for row in snippets { try store.delete(row.id, scope: 2) }
        try store.initSchemaIfNeeded()
        check(try store.counts().snippets == 0, "deleted snippets returned after restart")
        print("History failures:", failures)
        if !failures.isEmpty { exit(1) }
    }
}
