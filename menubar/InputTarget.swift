import Cocoa

/// Keep the original control, not just its application, across search and preview.
final class InputTarget {
    let app: NSRunningApplication?
    private let field: AXUIElement?
    private let chatWindow: AXUIElement?
    private func status(_ step: String) {
        UserDefaults.standard.set(step, forKey: "LastImagePasteStep")
    }
    static func options(_ bundle: String, prompt: Bool) -> [String: Any] {
        var options: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt]
        if #available(macOS 27.3, *) {
            options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = bundle
        }
        return options
    }

    private static func permitted(_ app: NSRunningApplication, prompt: Bool) -> Bool {
        guard let bundle = app.bundleIdentifier, !bundle.isEmpty else { return false }
        return AXIsProcessTrustedWithOptions(options(bundle, prompt: prompt) as CFDictionary)
    }

    init(_ original: NSRunningApplication? = NSWorkspace.shared.frontmostApplication) {
        app = original == NSRunningApplication.current ? nil : original
        field = app.flatMap { Self.permitted($0, prompt: false) ? Self.focus($0) : nil }
        chatWindow = app.flatMap { Self.isChat($0.bundleIdentifier) ? Self.window($0) : nil }
    }

    private static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }

    static func resolve<T>(_ captured: T?, request: () -> T?) -> T? {
        captured ?? request()
    }

    static func focusFailure(_ error: AXError) -> String {
        switch error {
        case .apiDisabled: return "尚未获得许可，允许后请重试"
        case .cannotComplete: return "应用未响应，请重试"
        default: return "未找到输入框，请先点击输入位置"
        }
    }

    private static func feedback(_ message: String) {
        let label = NSTextField(labelWithString: message)
        label.sizeToFit()
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: label.frame.width + 36, height: 44),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        label.setFrameOrigin(NSPoint(x: 18, y: (44 - label.frame.height) / 2))
        panel.contentView?.addSubview(label)
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        if let area = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2, y: area.minY + 70))
        }
        panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { panel.close() }
    }

    private static func focus(_ app: NSRunningApplication, failure: (AXError) -> Void = { _ in }) -> AXUIElement? {
        let owner = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(owner, 0.2)
        var result: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(owner, kAXFocusedUIElementAttribute as CFString, &result)
        guard error == .success, let value = result,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { failure(error); return nil }
        return (value as! AXUIElement)
    }

    static func canInsert(active: Bool, sameField: Bool, secure: Bool) -> Bool {
        active && sameField && !secure
    }

    static func isPaste(_ title: String) -> Bool {
        ["粘贴", "粘貼", "貼上", "Paste"].contains(title)
    }

    private static func isChat(_ bundle: String?) -> Bool {
        bundle == "com.tencent.xinWeChat" || bundle == "com.openai.codex"
    }

    static func useWindowPaste(_ bundle: String?, active: Bool, sameWindow: Bool, error: AXError) -> Bool {
        isChat(bundle) && active && sameWindow &&
            (error == .noValue || error == .attributeUnsupported || error == .success)
    }

    private static func window(_ app: NSRunningApplication) -> AXUIElement? {
        let owner = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(owner, 0.2)
        if let value = attribute(owner, kAXFocusedWindowAttribute) ?? attribute(owner, kAXMainWindowAttribute),
           CFGetTypeID(value) == AXUIElementGetTypeID() { return (value as! AXUIElement) }
        guard app.bundleIdentifier == "com.tencent.xinWeChat" else { return nil }
        if let control = focus(app), let parent = attribute(control, kAXWindowAttribute),
           CFGetTypeID(parent) == AXUIElementGetTypeID() { return (parent as! AXUIElement) }
        guard let windows = attribute(owner, kAXWindowsAttribute) as? [AXUIElement],
              windows.count == 1, let only = windows.first,
              attribute(only, kAXMinimizedAttribute) as? Bool == false else { return nil }
        return only
    }

    static func pasteKeys(for bundle: String?, image: Bool, permitted: Bool,
                          targetTrusted: Bool = false) -> [CGEvent] {
        guard image, bundle == "com.tencent.xinWeChat", permitted || targetTrusted,
              let press = CGEvent(keyboardEventSource: nil, virtualKey: 55, keyDown: true),
              let release = CGEvent(keyboardEventSource: nil, virtualKey: 55, keyDown: false),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false)
        else { return [] }
        press.type = .flagsChanged
        release.type = .flagsChanged
        press.flags = .maskCommand
        release.flags = []
        down.flags = .maskCommand
        up.flags = .maskCommand
        return [press, down, up, release]
    }

    // Rich editors may support Edit > Paste without a writable AX selection.
    private func pasteInChat(_ app: NSRunningApplication, original: AXUIElement,
                             error: AXError, change: Int, image: Bool, retries: Int = 8) {
        guard NSPasteboard.general.changeCount == change else {
            if image { status("clipboard-changed") }
            return
        }
        let current = app.isActive ? Self.window(app) : nil
        let focused = current == nil ? nil : Self.focus(app)
        let changed = field.map { old in focused.map { !CFEqual(old, $0) } ?? true } ?? false
        if (current == nil || changed) && retries > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                self.pasteInChat(app, original: original, error: error, change: change, image: image, retries: retries - 1)
            }
            return
        }
        guard !changed, Self.useWindowPaste(app.bundleIdentifier, active: app.isActive,
                             sameWindow: current.map { CFEqual($0, original) } ?? false, error: error)
        else {
            if image { status(changed ? "focus-changed" : "window-changed") }
            Self.feedback("窗口或输入焦点已变化，仅复制")
            return
        }
        if let focused,
           Self.attribute(focused, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole {
            if image { status("secure") }
            Self.feedback("安全输入框，仅复制")
            return
        }
        if image && app.bundleIdentifier == "com.tencent.xinWeChat" {
            let global = CGPreflightPostEventAccess()
            let targetTrusted: Bool
            if #available(macOS 27.3, *) {
                targetTrusted = Self.permitted(app, prompt: false)
            } else {
                targetTrusted = false
            }
            let keys = Self.pasteKeys(for: app.bundleIdentifier, image: image,
                                      permitted: global, targetTrusted: targetTrusted)
            if !keys.isEmpty {
                guard let latest = Self.window(app), CFEqual(original, latest),
                      NSPasteboard.general.changeCount == change, app.isActive, !app.isTerminated
                else { Self.feedback("微信窗口或剪贴板已变化，已取消粘贴"); return }
                // A posted shortcut has no delivery receipt. Never also press the menu item.
                for key in keys { key.postToPid(app.processIdentifier) }
                status(global ? "wechat-shortcut-posted" : "wechat-target-shortcut-requested")
                return
            }
            refreshWeChatMenu(app, original: original, change: change)
            return
        }
        guard let item = Self.pasteItem(app) else {
            if image { status("paste-menu-unavailable") }
            Self.feedback("粘贴菜单不可用，已复制，可按 ⌘V")
            return
        }
        guard app.isActive, let latest = Self.window(app), CFEqual(original, latest),
              NSPasteboard.general.changeCount == change else {
            if image { status("target-changed") }
            Self.feedback("窗口或剪贴板已变化，已取消粘贴")
            return
        }
        let result = AXUIElementPerformAction(item, kAXPressAction as CFString)
        if image { status("menu-action-\(result.rawValue)") }
        if result != .success { Self.feedback("粘贴菜单执行失败，已复制，可按 ⌘V") }
    }

    // Qt can leave Paste disabled until the Edit menu is opened.
    private func refreshWeChatMenu(_ app: NSRunningApplication, original: AXUIElement, change: Int) {
        guard let edit = Self.editItem(app), app.isActive, let current = Self.window(app),
              CFEqual(current, original), NSPasteboard.general.changeCount == change else {
            status("edit-unavailable")
            Self.feedback("无法访问微信编辑菜单，图片已复制，可按 ⌘V")
            return
        }
        let open = AXUIElementPerformAction(edit, kAXPressAction as CFString)
        guard open == .success else {
            status("edit-open-\(open.rawValue)")
            Self.feedback("微信编辑菜单未打开，图片已复制，可按 ⌘V")
            return
        }
        func commit(_ remaining: Int) {
            let item = Self.pasteItem(app)
            guard app.isActive, NSPasteboard.general.changeCount == change,
                  let latest = Self.window(app), CFEqual(latest, original) else {
                self.status("menu-target-changed")
                _ = AXUIElementPerformAction(edit, kAXCancelAction as CFString)
                return
            }
            if item == nil && remaining > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { commit(remaining - 1) }
                return
            }
            let result = item.map { AXUIElementPerformAction($0, kAXPressAction as CFString) }
            self.status(result.map { "wechat-menu-\($0.rawValue)" } ?? "wechat-no-key-access-menu-unavailable")
            if result != .success {
                _ = AXUIElementPerformAction(edit, kAXCancelAction as CFString)
                Self.feedback("未能自动粘贴，图片已复制，请按 ⌘V")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { commit(5) }
    }

    private static func editItem(_ app: NSRunningApplication) -> AXUIElement? {
        let owner = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(owner, 0.2)
        guard let bar = attribute(owner, kAXMenuBarAttribute),
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        func children(_ element: AXUIElement) -> [AXUIElement] {
            attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        return children(bar as! AXUIElement).first(where: {
            ["编辑", "編輯", "Edit"].contains(attribute($0, kAXTitleAttribute) as? String ?? "")
        })
    }

    private static func pasteItem(_ app: NSRunningApplication) -> AXUIElement? {
        func children(_ element: AXUIElement) -> [AXUIElement] {
            attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        guard let edit = editItem(app), let menu = children(edit).first else { return nil }
        return children(menu).first {
            isPaste(attribute($0, kAXTitleAttribute) as? String ?? "") &&
                attribute($0, kAXEnabledAttribute) as? Bool == true
        }
    }

    static func writeImage(_ png: Data, to board: NSPasteboard) -> Bool {
        guard let image = NSImage(data: png) else { return false }
        let item = NSPasteboardItem()
        guard item.setData(png, forType: .png) else { return false }
        if let tiff = image.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        board.clearContents()
        return board.writeObjects([item])
    }

    func insertRow(_ row: ClipRow, copy: @escaping () -> Bool) -> Bool {
        guard row.isImage else { return insert(row.content, fallback: copy) }
        guard copy() else { status("copy-failed"); return false }
        status("copied")
        if let app, !app.isTerminated, Self.isChat(app.bundleIdentifier) {
            if let chatWindow {
                status("scheduled")
                schedulePaste(app, chatWindow, .success, image: true)
            } else {
                var failure = AXError.noValue
                _ = Self.focus(app) { failure = $0 }
                status("no-window-focus-\(failure.rawValue)")
                Self.feedback(failure == .apiDisabled ? "无法访问原应用，请检查 ClipBox 的辅助功能许可" : "未识别原窗口，图片已复制，可按 ⌘V")
            }
        }
        return true
    }

    private func schedulePaste(_ app: NSRunningApplication, _ window: AXUIElement, _ error: AXError, image: Bool = false) {
        let change = NSPasteboard.general.changeCount
        let delay = image && app.bundleIdentifier == "com.tencent.xinWeChat" ? 0.25 : 0.12
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            self.pasteInChat(app, original: window, error: error, change: change, image: image)
        }
    }

    func insert(_ text: String, fallback: @escaping () -> Bool) -> Bool {
        guard let app, !app.isTerminated else { return fallback() }
        if app.bundleIdentifier == "com.openai.codex", let chatWindow {
            guard fallback() else { return false }
            schedulePaste(app, chatWindow, .success)
            return true
        }
        // Per-app "Ask First" preflight is advisory. Request the actual focused
        // control only on commit when it wasn't available at panel opening.
        var error = AXError.noValue
        let original = Self.resolve(field) { Self.focus(app) { error = $0 } }
        guard let field = original else {
            let copied = fallback()
            if copied, let chatWindow,
               Self.useWindowPaste(app.bundleIdentifier, active: true, sameWindow: true, error: error) {
                schedulePaste(app, chatWindow, error)
                return true
            }
            if copied {
                Self.feedback((app.localizedName ?? "目标应用") + "：" + Self.focusFailure(error) + "（已复制）")
                if error == .apiDisabled {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        guard app.isActive else { return }
                        _ = Self.permitted(app, prompt: true)
                    }
                }
            }
            return copied
        }
        let change = NSPasteboard.general.changeCount
        func deliver(_ remaining: Int) {
            guard NSPasteboard.general.changeCount == change else { return }
            let current = Self.focus(app)
            if remaining > 0 && (!app.isActive || current.map({ CFEqual($0, field) }) != true) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { deliver(remaining - 1) }
                return
            }
            let secure = Self.attribute(field, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole
            let allowed = Self.canInsert(active: app.isActive,
                                         sameField: current.map { CFEqual($0, field) } ?? false,
                                         secure: secure)
            var writable = DarwinBoolean(false)
            let key = kAXSelectedTextAttribute as CFString
            if allowed, AXUIElementIsAttributeSettable(field, key, &writable) == .success,
               writable.boolValue, app.isActive,
               AXUIElementSetAttributeValue(field, key, text as CFString) == .success { return }
            guard NSPasteboard.general.changeCount == change else { return }
            guard fallback() else { NSSound.beep(); return }
            guard allowed else {
                Self.feedback(secure ? "安全输入框，仅复制" : "输入焦点已变化，仅复制")
                return
            }
            // Some chat editors expose a read-only selection but support Edit > Paste.
            let copied = NSPasteboard.general.changeCount
            guard app.isActive, let item = Self.pasteItem(app),
                  let focused = Self.focus(app), CFEqual(field, focused),
                  app.isActive, NSPasteboard.general.changeCount == copied,
                  AXUIElementPerformAction(item, kAXPressAction as CFString) == .success else {
                Self.feedback("未能自动粘贴，已复制，可按 ⌘V")
                return
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { deliver(8) }
        return true
    }
}
