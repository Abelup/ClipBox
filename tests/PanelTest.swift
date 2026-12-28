import SwiftUI
import SQLite3

@main struct PanelTest {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        if #available(macOS 27.3, *) {
            let key = kAXTrustedCheckOptionTargetBundleIdentifier as String
            let opts = InputTarget.options("com.example.chat", prompt: true)
            precondition(opts[key] as? String == "com.example.chat")
            precondition(opts[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String] as? Bool == true)
            precondition(InputTarget.options("com.example.other", prompt: false)[key] as? String == "com.example.other")
        }
        precondition(InputTarget.isPaste("粘贴"))
        precondition(InputTarget.isPaste("Paste"))
        precondition(!InputTarget.isPaste("粘贴并发送"))
        let wechat = "com.tencent.xinWeChat"
        precondition(InputTarget.pasteKeys(for: wechat, image: true, permitted: false, targetTrusted: true).count == 4)
        precondition(InputTarget.pasteKeys(for: wechat, image: false, permitted: false, targetTrusted: true).isEmpty)
        precondition(InputTarget.pasteKeys(for: "com.apple.Terminal", image: true, permitted: false, targetTrusted: true).isEmpty)
        let keys = InputTarget.pasteKeys(for: wechat, image: true, permitted: true)
        precondition(keys.map(\.type) == [.flagsChanged, .keyDown, .keyUp, .flagsChanged])
        precondition(keys.map { $0.getIntegerValueField(.keyboardEventKeycode) } == [55, 9, 9, 55])
        precondition(keys.map(\.flags) == [.maskCommand, .maskCommand, .maskCommand, []])
        precondition(InputTarget.pasteKeys(for: wechat, image: false, permitted: true).isEmpty)
        precondition(InputTarget.pasteKeys(for: wechat, image: true, permitted: false).isEmpty)
        precondition(InputTarget.pasteKeys(for: "com.openai.codex", image: true, permitted: true).isEmpty)
        precondition(InputTarget.useWindowPaste(wechat, active: true, sameWindow: true, error: .noValue))
        precondition(!InputTarget.useWindowPaste("com.apple.Terminal", active: true, sameWindow: true, error: .noValue))
        precondition(!InputTarget.useWindowPaste(wechat, active: false, sameWindow: true, error: .noValue))
        precondition(!InputTarget.useWindowPaste(wechat, active: true, sameWindow: false, error: .noValue))
        precondition(!InputTarget.useWindowPaste(wechat, active: true, sameWindow: true, error: .apiDisabled))
        precondition(InputTarget.focusFailure(.apiDisabled).contains("许可"))
        precondition(InputTarget.focusFailure(.noValue).contains("输入框"))
        precondition(InputTarget.focusFailure(.cannotComplete).contains("响应"))
        var attempts = 0
        let selected = InputTarget.resolve(nil as Int?) { attempts += 1; return 3 }
        precondition(selected == 3 && attempts == 1)
        precondition(InputTarget.resolve(2) { attempts += 1; return 3 } == 2 && attempts == 1)
        precondition(InputTarget.canInsert(active: true, sameField: true, secure: false))
        precondition(!InputTarget.canInsert(active: false, sameField: true, secure: false))
        precondition(!InputTarget.canInsert(active: true, sameField: false, secure: false))
        precondition(!InputTarget.canInsert(active: true, sameField: true, secure: true))
        var copies = 0
        let noTarget = InputTarget(nil)
        let codex = "com.openai.codex"
        precondition(InputTarget.useWindowPaste(codex, active: true, sameWindow: true, error: .noValue))
        precondition(InputTarget.useWindowPaste(codex, active: true, sameWindow: true, error: .success))
        precondition(!InputTarget.useWindowPaste(codex, active: true, sameWindow: false, error: .success))
        precondition(!InputTarget.useWindowPaste(codex, active: false, sameWindow: true, error: .success))
        precondition(!InputTarget.useWindowPaste(codex, active: true, sameWindow: true, error: .apiDisabled))
        let imageRow = ClipRow(id: 7, title: "image", content: "sample.png", kind: "image", date: "", favorite: false)
        var imageCopies = 0
        precondition(noTarget.insertRow(imageRow) { imageCopies += 1; return true })
        precondition(imageCopies == 1)
        precondition(!noTarget.insertRow(imageRow) { false })
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let png = bitmap.representation(using: .png, properties: [:])!
        precondition(InputTarget.writeImage(png, to: board))
        precondition(board.data(forType: .png) == png && board.data(forType: .tiff) != nil)
        precondition(board.string(forType: .string) == nil)
        precondition(!InputTarget.writeImage(Data(), to: board))
        precondition(noTarget.insert("test") { copies += 1; return true })
        precondition(copies == 1)
        precondition(!noTarget.insert("test") { false })
        precondition(PickerPanel.shouldCopy(36, modifiers: [], composing: false))
        precondition(PickerPanel.shouldCopy(76, modifiers: [.numericPad], composing: false))
        precondition(!PickerPanel.shouldCopy(36, modifiers: [], composing: true))
        precondition(!PickerPanel.shouldCopy(36, modifiers: [.command], composing: false))
        precondition(!PickerPanel.shouldCopy(48, modifiers: [], composing: false))
        for area in [NSRect(x:0,y:65,width:1512,height:884),
                     NSRect(x:1512,y:-98,width:1920,height:1080),
                     NSRect(x:-1280,y:250,width:1280,height:410)] {
            for x in [area.minX, area.midX, area.maxX - 22] {
                let anchor = NSRect(x:x,y:area.maxY - 24,width:22,height:24)
                let frame = PickerPanel.placement(anchor: anchor, visible: area)
                precondition(area.contains(frame) && frame.maxY <= anchor.minY - 5)
                precondition(frame.height == min(474, area.height - 36))
            }
        }
        let path = NSTemporaryDirectory() + UUID().uuidString
        defer { try? FileManager.default.removeItem(atPath: path) }
        var db: OpaquePointer?
        precondition(sqlite3_open(path, &db) == SQLITE_OK)
        let sql = """
        CREATE TABLE clips(id INTEGER PRIMARY KEY, content, type, updated_at, is_favorite);
        INSERT INTO clips VALUES
        (1,'https://example.com/docs','url','2026-01-20 09:10:00',0),
        (2,'SELECT amount FROM sales','code','2026-01-20 10:10:00',1),
        (3,'示例报表','text','2026-01-20 10:20:00',0);
        """
        precondition(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)
        let model = SearchModel(store: ClipStore(path: path))
        let window = NSWindow(contentRect: NSRect(x:0,y:0,width:440,height:474),
                              styleMask: .borderless, backing: .buffered, defer: false)
        let picker = MenuPicker(model: model, preview: {}, dashboard: {}, copy: { _ in false })
        for screen in NSScreen.screens {
            let area = screen.visibleFrame
            let anchor = NSRect(x:area.maxX - 30,y:area.maxY,width:28,height:24)
            let rect = PickerPanel.placement(anchor: anchor, visible: area)
            let invalid = PickerPanel.placement(anchor: NSRect(x:0,y:-33,width:27,height:33), visible: area)
            precondition(invalid.height == 474 && area.contains(invalid))
            window.contentView = NSHostingView(rootView: picker.frame(width: rect.width, height: rect.height))
            window.setFrame(rect, display: true)
            precondition(area.contains(window.frame) && window.contentView?.bounds.size == rect.size)
            print("Panel layout verified")
        }
        let host = window.contentView!
        func waitForRows() {
            let end = Date().addingTimeInterval(2)
            repeat { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
            while model.busy && Date() < end
            precondition(!model.busy)
        }
        model.reload()
        waitForRows()
        precondition(model.selected?.id == 3)
        precondition(model.quickItem(1)?.id == 3 && model.quickItem(3)?.id == 1)
        precondition(model.quickItem(0) == nil && model.quickItem(4) == nil)
        for (i, appearance) in [NSAppearance.Name.aqua, .darkAqua].enumerated() {
            window.appearance = NSAppearance(named: appearance)
            host.layoutSubtreeIfNeeded()
            window.display()
            waitForRows()
            let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!.write(to:
                URL(fileURLWithPath: CommandLine.arguments[1]+"/panel-\(i).png"))
        }
        var chosen: [Int] = []
        model.pick(model.rows[1], clicks: 1) { chosen.append($0.id) }
        precondition(model.selected?.id == 2 && chosen.isEmpty)
        model.pick(model.rows[1], clicks: 2) { chosen.append($0.id) }
        precondition(chosen == [2])
        model.busy = true
        model.pick(model.rows[0], clicks: 2) { chosen.append($0.id) }
        model.busy = false
        precondition(chosen == [2] && model.selected?.id == 2)
        let preview = model.previewSnapshot()
        model.move(-1)
        precondition(preview.selected?.id == 2 && model.selected?.id == 3)
        preview.updateQuery(preview.query)
        precondition(!preview.busy && preview.selected?.id == 2)
        model.move(1)
        model.toggle()
        waitForRows()
        precondition(model.selected?.favorite == false)
        model.query = "SELECT"
        model.reload()
        precondition(model.quickItem(1) == nil)
        model.query = "报表"
        model.reload()
        waitForRows()
        precondition(model.rows.count == 1 && model.selected?.id == 3)
        model.query = "nothing"
        model.reload()
        waitForRows()
        precondition(model.rows.isEmpty && model.selection == nil)
        print("Panel checks passed")
    }
}
