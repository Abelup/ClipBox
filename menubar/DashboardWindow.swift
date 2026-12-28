import AppKit
import SwiftUI

final class DashboardModel: ObservableObject {
    @Published var scope: Int = 0 // 0 history, 1 favorites, 2 snippets
    @Published var typeFilter: String = "all"
    @Published var query: String = ""
    @Published var rows: [ClipRow] = []
    @Published var counts = ClipCounts(history: 0, favorites: 0, snippets: 0)
    @Published var busy = false
    @Published var readFailed = false
    @Published var toast = ""
    @Published var showNewSnippet = false
    @Published var draftTitle = ""
    @Published var draftLang = "shell"
    @Published var draftTags = ""
    @Published var draftContent = ""
    @Published var hotKeyLabel = HotKeyCombo.load().displayString
    @Published var isRecordingHotKey = false

    let store: ClipStore
    var onUpdateHotKey: ((HotKeyCombo) -> Bool)?
    private var hotKeyMonitor: Any?
    private var observer: NSObjectProtocol?
    private var requestID = UUID()
    private let queue = DispatchQueue(label: "ClipBox.dashboard", qos: .userInitiated)
    private var toastWork: DispatchWorkItem?

    init(store: ClipStore) {
        self.store = store
        observer = NotificationCenter.default.addObserver(
            forName: .clipBoxDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            self?.reload()
        }
        reload()
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        stopRecordingHotKey()
    }

    func beginRecordingHotKey() {
        stopRecordingHotKey()
        isRecordingHotKey = true
        hotKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { // Escape cancels recording
                self.stopRecordingHotKey()
                return nil
            }
            let mods = HotKeyCombo.carbonModifiers(from: event.modifierFlags)
            guard HotKeyCombo.validModifiers(mods) else {
                self.showToast("请至少按住 ⌥ / ⌃ / ⌘ 之一")
                return nil
            }
            let combo = HotKeyCombo(keyCode: UInt32(event.keyCode), carbonModifiers: mods)
            if self.onUpdateHotKey?(combo) == true {
                self.hotKeyLabel = combo.displayString
                self.showToast("全局快捷键已更新为 \(combo.displayString)")
            } else {
                self.showToast("该快捷键可能已被系统占用，请换一个")
            }
            self.stopRecordingHotKey()
            return nil
        }
    }

    func stopRecordingHotKey() {
        if let hotKeyMonitor {
            NSEvent.removeMonitor(hotKeyMonitor)
            self.hotKeyMonitor = nil
        }
        isRecordingHotKey = false
    }

    func reload() {
        busy = true
        readFailed = false
        let token = UUID()
        requestID = token
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let s = scope
        let t = typeFilter
        let st = store

        queue.async { [weak self] in
            let result = Result {
                (try st.queryRows(query: q, scope: s, typeFilter: t, limit: 300), try st.counts())
            }
            DispatchQueue.main.async {
                guard let self, self.requestID == token else { return }
                switch result {
                case .success(let (items, totals)):
                    self.rows = items
                    self.counts = totals
                case .failure:
                    self.rows = []
                    self.readFailed = true
                }
                self.busy = false
            }
        }
    }

    func selectScope(_ newScope: Int) {
        if scope != newScope { rows = [] }
        scope = newScope
        reload()
    }

    func selectType(_ newType: String) {
        typeFilter = newType
        reload()
    }

    func toggleFavorite(_ row: ClipRow) {
        guard !busy, scope != 2, rows.contains(row) else { return }
        do {
            try store.setFavorite(row.id, enabled: !row.favorite)
            showToast(row.favorite ? "已取消收藏" : "已加入星标收藏")
            NotificationCenter.default.post(name: .clipBoxDidChange, object: nil)
        } catch {
            showToast("操作失败，请重试")
        }
    }

    func deleteRow(_ row: ClipRow) {
        guard !busy, rows.contains(row) else { return }
        do {
            try store.delete(row.id, scope: scope)
            showToast("已删除")
            NotificationCenter.default.post(name: .clipBoxDidChange, object: nil)
        } catch {
            showToast("删除失败，请重试")
        }
    }

    func clearHistory() {
        let alert = NSAlert()
        alert.messageText = "清理所有未收藏的历史记录？"
        alert.informativeText = "星标收藏和常用代码片段会保留。清理后无法撤销。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "清理").hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        do {
            try store.clearUnfavoritedHistory()
            showToast("已清空未收藏历史")
            NotificationCenter.default.post(name: .clipBoxDidChange, object: nil)
        } catch {
            showToast("清理失败，请重试")
        }
    }

    func openNewSnippet(prefill: ClipRow? = nil) {
        if let prefill {
            draftTitle = String(prefill.content.prefix(32)).trimmingCharacters(in: .whitespacesAndNewlines)
            draftLang = prefill.lang.isEmpty || prefill.lang == "plaintext" ? "shell" : prefill.lang
            draftTags = "常用"
            draftContent = prefill.content
        } else {
            draftTitle = ""
            draftLang = "shell"
            draftTags = ""
            draftContent = ""
        }
        showNewSnippet = true
    }

    func saveSnippet() {
        let title = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !draftContent.isEmpty else {
            showToast("请填写标题和内容")
            return
        }
        do {
            try store.createSnippet(title: title, content: draftContent, lang: draftLang, tags: draftTags)
            showNewSnippet = false
            showToast("片段已保存")
            NotificationCenter.default.post(name: .clipBoxDidChange, object: nil)
        } catch {
            showToast("保存失败，请重试")
        }
    }

    func showToast(_ message: String) {
        toastWork?.cancel()
        toast = message
        let work = DispatchWorkItem { [weak self] in
            self?.toast = ""
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }
}

struct DashboardView: View {
    @ObservedObject var model: DashboardModel
    let copyRow: (ClipRow) -> Bool

    private let filters: [(String, String)] = [
        ("all", "全部"),
        ("image", "图片"),
        ("code", "代码"),
        ("json", "JSON"),
        ("url", "链接"),
        ("color", "颜色"),
        ("text", "文本")
    ]

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            HStack(spacing: 0) {
                sidebar
                Divider()
                mainArea
            }
            if !model.toast.isEmpty {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.green)
                    Text(model.toast)
                        .font(.system(size: 12.5, weight: .medium))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.primary.opacity(0.1), lineWidth: 0.8))
                .shadow(color: .black.opacity(0.1), radius: 10, y: 4)
                .padding(20)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(minWidth: 820, minHeight: 540)
        .sheet(isPresented: $model.showNewSnippet) {
            newSnippetSheet
        }
        .animation(.easeOut(duration: 0.16), value: model.toast)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Brand header with app icon
            HStack(spacing: 11) {
                if let icon = NSApp.applicationIconImage {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 36, height: 36)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("ClipBox")
                        .font(.system(size: 15.5, weight: .bold))
                    Text("本地剪贴板与片段库")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 4)

            // Navigation
            VStack(alignment: .leading, spacing: 3) {
                Text("视图")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 3)

                navItem(0, "历史记录", "clock", model.counts.history)
                navItem(1, "星标收藏", "star", model.counts.favorites)
                navItem(2, "代码片段", "bookmark", model.counts.snippets)
            }

            if model.scope != 2 {
                VStack(alignment: .leading, spacing: 8) {
                    Text("类型筛选")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 10)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(filters, id: \.0) { key, label in
                            let active = model.typeFilter == key
                            Button {
                                model.selectType(key)
                            } label: {
                                Text(label)
                                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                                    .foregroundStyle(active ? .white : .secondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                    .background(
                                        active ? Color.accentColor : Color.primary.opacity(0.05),
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 6)
                }
            }

            Spacer()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("全局呼出")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        if model.isRecordingHotKey {
                            model.stopRecordingHotKey()
                        } else {
                            model.beginRecordingHotKey()
                        }
                    } label: {
                        Text(model.isRecordingHotKey ? "请按键…" : model.hotKeyLabel)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(model.isRecordingHotKey ? Color.white : Color.accentColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                model.isRecordingHotKey ? Color.accentColor : Color.accentColor.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("点击录制全局快捷键（Esc 取消）")
                }

                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 7, height: 7)
                    Text("本地实时监听中")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 12)
        .frame(width: 224)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
    }

    private func navItem(_ scope: Int, _ title: String, _ icon: String, _ count: Int) -> some View {
        let active = model.scope == scope
        return Button {
            model.selectScope(scope)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: active ? .semibold : .regular))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: active ? .semibold : .medium))
                Spacer()
                Text("\(count)")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 1.5)
                    .background(
                        active ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06),
                        in: Capsule()
                    )
            }
            .foregroundStyle(active ? Color.accentColor : .primary.opacity(0.8))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                active ? Color.accentColor.opacity(0.12) : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var mainArea: some View {
        VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.tertiary)
                    TextField("搜索内容、命令、标签…", text: Binding(
                        get: { model.query },
                        set: { model.query = $0; model.reload() }
                    ))
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    if !model.query.isEmpty {
                        Button {
                            model.query = ""
                            model.reload()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 11)
                .frame(height: 34)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.primary.opacity(0.1), lineWidth: 0.8))

                Button {
                    model.openNewSnippet()
                } label: {
                    Label("新建片段", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)

                Button(role: .destructive) {
                    model.clearHistory()
                } label: {
                    Label("清理", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            // Feed
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(["历史记录", "星标收藏", "代码片段"][model.scope])
                            .font(.system(size: 19, weight: .bold))
                        Spacer()
                        Text("\(model.rows.count) 条")
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.bottom, 2)

                    if model.readFailed {
                        Text("记录读取失败，请重试")
                        Button("重新加载") { model.reload() }
                    } else if model.busy && model.rows.isEmpty {
                        ProgressView("正在读取记录")
                    } else if model.rows.isEmpty {
                        emptyView
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(model.rows) { row in
                                card(row)
                                    .disabled(model.busy)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(Color(nsColor: .underPageBackgroundColor).opacity(0.35))
        }
    }

    private func card(_ row: ClipRow) -> some View {
        let tint: Color = model.scope == 2 ? .orange :
            ["code": Color.teal, "url": .blue, "json": .indigo, "color": .pink, "image": .purple][row.kind] ?? .secondary

        return VStack(alignment: .leading, spacing: 10) {
            // Card header
            HStack(spacing: 8) {
                if model.scope == 2 {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: row.title)
                            .font(.system(size: 14, weight: .semibold))
                        if !row.descriptionText.isEmpty {
                            Text(verbatim: row.descriptionText)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: row.symbol)
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(row.lang.isEmpty || row.lang == "plaintext" || row.lang == "url" || row.lang == "css"
                             ? row.kindLabel
                             : "\(row.kindLabel) · \(row.lang)")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(tint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }

                Spacer()

                HStack(spacing: 6) {
                    if row.isImage {
                        Text(row.formattedByteSize)
                    } else {
                        Text("\(row.content.count) 字符")
                        Text("·").foregroundStyle(.tertiary)
                        Text("\(row.lineCount) 行")
                    }
                    if !row.displayMetaDate.isEmpty {
                        Text("·").foregroundStyle(.tertiary)
                        Text(row.displayMetaDate)
                    }
                }
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
            }

            // Card content
            if row.isImage {
                if let img = model.store.loadImage(for: row) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 220, alignment: .leading)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.08)))
                        .padding(8)
                        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                } else {
                    Text("图片文件已不存在")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            } else if let swatch = row.swatchColor {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(swatch)
                        .frame(width: 34, height: 34)
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.primary.opacity(0.15)))
                    Text(verbatim: row.content)
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .textSelection(.enabled)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else if row.kind == "code" || row.kind == "json" || model.scope == 2 {
                Text(verbatim: row.content)
                    .font(.system(size: 12.5, design: .monospaced))
                    .lineSpacing(3.5)
                    .lineLimit(10)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(11)
                    .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Text(verbatim: row.content)
                    .font(.system(size: 13.5))
                    .lineSpacing(3.5)
                    .lineLimit(6)
                    .foregroundStyle(row.kind == "url" ? Color.accentColor : .primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider().opacity(0.5)

            // Card footer
            HStack(spacing: 8) {
                Button {
                    if copyRow(row) {
                        model.showToast(row.isImage ? "已复制图片到剪贴板" : "已复制到剪贴板")
                    } else {
                        model.showToast("复制失败，请重试")
                    }
                } label: {
                    Label("复制", systemImage: "doc.on.doc")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if row.isImage, model.store.resolveImageURL(for: row) != nil {
                    Button {
                        let panel = NSSavePanel()
                        panel.nameFieldStringValue = "ClipBox-\(row.id).png"
                        if panel.runModal() == .OK, let dst = panel.url {
                            do {
                                try model.store.exportImage(row, to: dst)
                                model.showToast("已保存图片")
                            } catch {
                                model.showToast("保存失败：\(error.localizedDescription)")
                            }
                        }
                    } label: {
                        Label("保存", systemImage: "square.and.arrow.down")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if model.scope == 2 && !row.tags.isEmpty {
                    ForEach(row.tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }, id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
                    }
                }

                Spacer()

                if model.scope != 2 {
                    Button {
                        model.toggleFavorite(row)
                    } label: {
                        Image(systemName: row.favorite ? "star.fill" : "star")
                            .foregroundStyle(row.favorite ? Color.orange : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .help(row.favorite ? "取消收藏" : "星标收藏")

                    if !row.isImage {
                        Button {
                            model.openNewSnippet(prefill: row)
                        } label: {
                            Image(systemName: "bookmark")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .help("转存为代码片段")
                    }
                }

                Button {
                    model.deleteRow(row)
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("删除")
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.primary.opacity(0.08), lineWidth: 0.8))
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Image(systemName: model.query.isEmpty ? "tray" : "magnifyingglass")
                .font(.system(size: 28))
                .foregroundStyle(.tertiary)
            Text(model.query.isEmpty ? "暂无内容" : "没有匹配的记录")
                .font(.system(size: 14, weight: .semibold))
            Text(model.query.isEmpty
                 ? (model.scope == 2 ? "点击右上角「新建片段」保存常用命令" : "在任意应用中按 ⌘C 复制内容即可自动记录")
                 : "换个关键词试试")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 64)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.primary.opacity(0.07), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
    }

    private var newSnippetSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("新建代码片段")
                .font(.system(size: 16, weight: .bold))

            VStack(alignment: .leading, spacing: 5) {
                Text("标题 *").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                TextField("例如：Git 撤销最近一次提交", text: $model.draftTitle)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("语言").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Picker("", selection: $model.draftLang) {
                        Text("Shell").tag("shell")
                        Text("Python").tag("python")
                        Text("JavaScript").tag("javascript")
                        Text("SQL").tag("sql")
                        Text("JSON").tag("json")
                        Text("HTML").tag("html")
                        Text("纯文本").tag("plaintext")
                    }
                    .labelsHidden()
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("标签（逗号分隔）").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    TextField("git, 常用", text: $model.draftTags)
                        .textFieldStyle(.roundedBorder)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("内容 *").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                TextEditor(text: $model.draftContent)
                    .font(.system(size: 12.5, design: .monospaced))
                    .frame(height: 150)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.15)))
            }

            HStack {
                Spacer()
                Button("取消") { model.showNewSnippet = false }
                    .keyboardShortcut(.cancelAction)
                Button("保存片段") { model.saveSnippet() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}

final class DashboardWindowController: NSWindowController, NSWindowDelegate {
    private let model: DashboardModel
    func windowDidResignKey(_ notification: Notification) { model.stopRecordingHotKey() }
    func windowWillClose(_ notification: Notification) { model.stopRecordingHotKey() }
    init(store: ClipStore, copyRow: @escaping (ClipRow) -> Bool, onUpdateHotKey: @escaping (HotKeyCombo) -> Bool) {
        let model = DashboardModel(store: store)
        self.model = model
        model.onUpdateHotKey = onUpdateHotKey
        let view = DashboardView(model: model, copyRow: copyRow)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "ClipBox"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showAndFocus() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
