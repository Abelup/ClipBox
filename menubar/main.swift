import Cocoa
import SwiftUI
import SQLite3

// Portable DB Path: ~/Library/Application Support/ClipBox/clipbox.db
func getAppSupportDir() -> URL {
    let fileManager = FileManager.default
    let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
    let clipBoxDir = appSupport.appendingPathComponent("ClipBox")
    try? fileManager.createDirectory(at: clipBoxDir, withIntermediateDirectories: true)
    return clipBoxDir
}

let appSupportDir = getAppSupportDir()
let dbPath = appSupportDir.appendingPathComponent("clipbox.db").path

class MenuBarAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem!
    let menu = NSMenu()
    private var panel: QuickPanel?
    private var dashboardController: DashboardWindowController?
    private lazy var picker = PickerPanel()
#if PICKER_TEST
    private let store = ClipStore(path: ":memory:")
#else
    private let store = ClipStore(path: dbPath)
#endif
    private lazy var monitor = ClipboardMonitor(store: store)
    private let hotKeyManager = HotKeyManager()

    func applicationDidFinishLaunching(_ notification: Notification) {
#if !PICKER_TEST
        ensureSingleInstance()
        try? store.initSchemaIfNeeded()
        monitor.start()
        hotKeyManager.onTrigger = { [weak self] in
            self?.toggleQuickPanel()
        }
        if !hotKeyManager.register() {
            // The previous instance may still be releasing the same shortcut.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                guard let self, !self.hotKeyManager.register() else { return }
                self.statusItem.button?.toolTip = "快捷键注册失败，请在管理看板重新设置"
            }
        }
#endif

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.isVisible = true
        statusItem.behavior = .terminationOnRemoval

        if let button = statusItem.button {
            button.image = Self.makeMenuBarIcon()
            button.toolTip = "ClipBox · 点击搜索，全局快捷键 \(hotKeyManager.currentCombo.displayString)"
            button.target = self
            button.action = #selector(togglePicker)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        menu.delegate = self
#if PICKER_TEST
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { self.checkClicks() }
#endif
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager.unregister()
        monitor.stop()
    }

    private func toggleQuickPanel() {
        if let panel, panel.isVisible {
            panel.cancelOperation(nil)
            return
        }
        let original = InputTarget()
        picker.close()
        panel = QuickPanel(store: store, scope: 0, write: writeClipboard, writeRow: writeClipRow)
        panel?.present(target: original)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openDashboard()
        }
        return true
    }

#if PICKER_TEST
    private func checkClicks(_ n: Int = 0) {
        guard let button = statusItem.button else { exit(2) }
        print("anchor", button.window?.frame as Any, button.window?.screen?.visibleFrame as Any)
        button.performClick(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            let opened = self.picker.isVisible
            print("click", n + 1, "visible", opened, "frame", self.picker.frame)
            guard opened == n.isMultiple(of: 2) else { exit(3) }
            if opened {
                guard self.picker.frame.height >= 474,
                      NSScreen.screens.contains(where: { $0.visibleFrame.contains(self.picker.frame) })
                else { exit(4) }
            }
            if n == 3 { print("PASS"); exit(0) }
            self.checkClicks(n + 1)
        }
    }
#endif

    @objc private func togglePicker(_ button: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            picker.close()
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY), in: button)
            return
        }
        if picker.isVisible { picker.close(); return }
        let previous = NSWorkspace.shared.frontmostApplication
        let target = InputTarget(previous)
        let model = SearchModel(store: store)
        let view = MenuPicker(model: model, preview: { [weak self] in
            guard let self else { return }
            let selection = model.previewSnapshot()
            self.picker.close()
            self.panel = QuickPanel(store: self.store, existing: selection, write: self.writeClipboard, writeRow: self.writeClipRow)
            self.panel?.present(target: target)
        }, dashboard: { [weak self] in
            self?.picker.close()
            self?.openDashboard()
        }, copy: { [weak self] text in
            guard let self, target.insert(text, fallback: { self.writeClipboard(text) }) else { return false }
            self.picker.close()
            previous?.activate()
            return true
        }, copyRow: { [weak self] row in
            guard let self else { return false }
            let copy = { self.writeClipRow(row) }
            guard target.insertRow(row, copy: copy) else { return false }
            self.picker.close()
            previous?.activate()
            return true
        })
        picker.present(view, from: button)
    }

    func ensureSingleInstance() {
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "com.antigravity.clipbox")
        for app in running where app.processIdentifier != currentPID {
            app.terminate()
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshMenu()
    }

    func refreshMenu() {
        menu.removeAllItems()
        let search = menu.addItem(withTitle: "搜索全部记录…", action: #selector(openSearch), keyEquivalent: "f")
        search.target = self
        search.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        menu.addItem(.separator())
        do {
            let recent = try store.search("", scope: 0, limit: 10)
            menu.addItem(NSMenuItem.sectionHeader(title: "最近复制"))
            addRows(recent, to: menu, numbered: true)
            menu.addItem(.separator())
            for (scope, label, icon) in [(1, "星标收藏", "star"), (2, "常用片段", "bookmark")] {
                let sub = NSMenu(title: label)
                let item = menu.addItem(withTitle: label, action: nil, keyEquivalent: "")
                item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
                item.submenu = sub
                addRows(try store.search("", scope: scope, limit: 10), to: sub, numbered: false)
                sub.addItem(.separator())
                let more = sub.addItem(withTitle: "查看全部…", action: #selector(openSearch), keyEquivalent: "")
                more.tag = scope
                more.target = self
            }
        } catch {
            menu.addItem(NSMenuItem.sectionHeader(title: "暂时无法读取，请重新打开菜单"))
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "打开主窗口…", action: #selector(openDashboard), keyEquivalent: "o").target = self
        menu.addItem(withTitle: "清理未收藏历史…", action: #selector(clearHistoryAction), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 ClipBox", action: #selector(quitAction), keyEquivalent: "q").target = self
    }

    private func addRows(_ rows: [ClipRow], to menu: NSMenu, numbered: Bool) {
        if rows.isEmpty { menu.addItem(NSMenuItem.sectionHeader(title: "暂无记录")) }
        for (i, row) in rows.enumerated() {
            let label = row.title.isEmpty ? "空白开头的文本" : String(row.title.prefix(36)) + (row.title.count > 36 ? "…" : "")
            let item = menu.addItem(withTitle: label, action: #selector(copyRow),
                                    keyEquivalent: numbered && i < 9 ? String(i + 1) : "")
            item.target = self
            item.representedObject = row
            item.image = NSImage(systemSymbolName: row.favorite ? "star.fill" : row.symbol, accessibilityDescription: nil)
        }
    }

    @objc func openSearch(_ sender: NSMenuItem) {
        panel = QuickPanel(store: store, scope: sender.tag, write: writeClipboard, writeRow: writeClipRow)
        panel?.present()
    }

    @objc func copyRow(_ sender: NSMenuItem) {
        if let row = sender.representedObject as? ClipRow {
            if !writeClipRow(row) { NSSound.beep() }
            return
        }
        guard let text = sender.representedObject as? String else { return }
        if !writeClipboard(text) { NSSound.beep() }
    }

    private func writeClipboard(_ text: String) -> Bool {
        let ok = Self.write(text)
        if ok { monitor.noteInternalWrite() }
        return ok
    }

    private func writeClipRow(_ row: ClipRow) -> Bool {
        guard row.isImage else {
            return writeClipboard(row.content)
        }
        guard let url = store.resolveImageURL(for: row),
              let pngData = try? Data(contentsOf: url),
              InputTarget.writeImage(pngData, to: .general) else {
            return false
        }
        monitor.noteInternalWrite()
        return true
    }

    static func makeMenuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            // Back stacked card peek
            let back = NSBezierPath()
            back.move(to: NSPoint(x: 3.8, y: 12.6))
            back.line(to: NSPoint(x: 3.0, y: 4.5))
            back.curve(to: NSPoint(x: 4.7, y: 2.6), controlPoint1: NSPoint(x: 2.9, y: 3.4), controlPoint2: NSPoint(x: 3.6, y: 2.6))
            back.line(to: NSPoint(x: 5.5, y: 2.6))
            back.lineWidth = 1.25
            back.lineCapStyle = .round
            NSColor.labelColor.withAlphaComponent(0.55).setStroke()
            back.stroke()

            // Main clipboard body
            NSColor.labelColor.setStroke()
            NSColor.labelColor.setFill()
            let card = NSBezierPath(roundedRect: NSRect(x: 5.0, y: 2.2, width: 10.2, height: 12.0), xRadius: 2.4, yRadius: 2.4)
            card.lineWidth = 1.4
            card.stroke()

            // Top clasp pill
            let clasp = NSBezierPath(roundedRect: NSRect(x: 7.4, y: 12.8, width: 5.4, height: 2.8), xRadius: 1.3, yRadius: 1.3)
            clasp.fill()

            // Two crisp content lines
            let l1 = NSBezierPath(roundedRect: NSRect(x: 7.4, y: 8.8, width: 5.4, height: 1.3), xRadius: 0.65, yRadius: 0.65)
            l1.fill()
            let l2 = NSBezierPath(roundedRect: NSRect(x: 7.4, y: 6.0, width: 3.8, height: 1.3), xRadius: 0.65, yRadius: 0.65)
            l2.fill()

            return true
        }
        img.isTemplate = true
        return img
    }

    static func write(_ text: String) -> Bool {
        let pb = NSPasteboard.general
        pb.clearContents()
        return pb.setString(text, forType: .string)
    }

    @objc func openDashboard() {
        if dashboardController == nil {
            dashboardController = DashboardWindowController(
                store: store,
                copyRow: writeClipRow,
                onUpdateHotKey: { [weak self] combo in
                    guard let self else { return false }
                    let ok = self.hotKeyManager.register(combo)
                    if ok {
                        self.statusItem.button?.toolTip = "ClipBox · 点击搜索，全局快捷键 \(combo.displayString)"
                    }
                    return ok
                }
            )
        }
        dashboardController?.showAndFocus()
    }

    @objc func clearHistoryAction() {
        let alert = NSAlert()
        alert.messageText = "清理所有未收藏的历史记录？"
        alert.informativeText = "星标收藏和常用片段会保留。清理后无法撤销。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "清理").hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        do {
            try store.clearUnfavoritedHistory()
            NotificationCenter.default.post(name: .clipBoxDidChange, object: nil)
            refreshMenu()
        } catch {
            let error = NSAlert()
            error.messageText = "清理失败，请稍后再试"
            error.runModal()
        }
    }

    @objc func quitAction() {
        NSApplication.shared.terminate(nil)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = MenuBarAppDelegate()
app.delegate = delegate
_ = NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv)
