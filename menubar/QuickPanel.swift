import SwiftUI

final class SearchModel: ObservableObject {
    @Published var query = ""
    @Published var scope = 0
    @Published var rows: [ClipRow] = []
    @Published var hasMore = false
    @Published var selection: Int?
    @Published var notice = ""
    @Published var busy = false
    @Published var hovered: Int?
    let store: ClipStore
    private var request = UUID()
    private let queue = DispatchQueue(label: "ClipBox.search", qos: .userInitiated)
    private var pending: DispatchWorkItem?

    init(store: ClipStore) { self.store = store }
    var selected: ClipRow? { rows.first { $0.id == selection } }

    func pick(_ row: ClipRow, clicks: Int, confirm: (ClipRow) -> Void) {
        guard !busy, let current = rows.first(where: { $0.id == row.id && $0.content == row.content }) else { return }
        selection = current.id
        if clicks == 2 { confirm(current) }
    }

    func previewSnapshot() -> SearchModel {
        let preview = SearchModel(store: store)
        preview.scope = scope
        preview.query = query
        preview.rows = rows
        preview.hasMore = hasMore
        preview.selection = selection
        return preview
    }

    func updateQuery(_ value: String) {
        guard value != query else { return }
        query = value
        reload()
    }

    func reload(keep: Bool = false) {
        pending?.cancel()
        let token = UUID()
        request = token
        busy = true
        notice = ""
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let tab = scope
        let old = keep ? selection : nil
        let job = DispatchWorkItem { [weak self, store] in
            let result = Result { try store.search(term, scope: tab, limit: 1001) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.request == token else { return }
                self.busy = false
                switch result {
                case .success(let items):
                    self.hasMore = items.count > 1000
                    self.rows = Array(items.prefix(1000))
                    self.selection = self.rows.first { $0.id == old }?.id ?? self.rows.first?.id
                case .failure:
                    self.rows = []
                    self.hasMore = false
                    self.selection = nil
                    self.notice = "记录读取失败，请重试"
                }
            }
        }
        pending = job
        queue.asyncAfter(deadline: .now() + (term.isEmpty ? 0 : 0.1), execute: job)
    }

    func move(_ step: Int) {
        guard !busy, !rows.isEmpty else { return }
        let idx = rows.firstIndex { $0.id == selection } ?? 0
        selection = rows[min(rows.count - 1, max(0, idx + step))].id
    }

    func toggle() {
        guard !busy, scope != 2, let row = selected else { return }
        do {
            try store.setFavorite(row.id, enabled: !row.favorite)
            NotificationCenter.default.post(name: .clipBoxDidChange, object: nil)
            reload(keep: true)
        } catch {
            notice = "收藏失败，请重试"
        }
    }

    func deleteSelected() {
        guard !busy, let row = selected else { return }
        deleteRow(row)
    }

    func deleteRow(_ row: ClipRow) {
        guard !busy, rows.contains(row) else { return }
        do {
            let currentIdx = rows.firstIndex { $0.id == row.id }
            try store.delete(row.id, scope: scope)
            NotificationCenter.default.post(name: .clipBoxDidChange, object: nil)
            let nextID: Int? = {
                guard let i = currentIdx else { return nil }
                if rows.indices.contains(i + 1) { return rows[i + 1].id }
                if i > 0 { return rows[i - 1].id }
                return nil
            }()
            selection = nextID
            rows.removeAll { $0.id == row.id }
            if hovered == row.id { hovered = nil }
            notice = "已删除"
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                if self?.notice == "已删除" { self?.notice = "" }
            }
        } catch {
            notice = "删除失败，请重试"
        }
    }
}

struct QuickView: View {
    @ObservedObject var model: SearchModel
    let copy: (String) -> Bool
    var copyRow: ((ClipRow) -> Bool)? = nil
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(model.scope == 2 ? "搜索片段标题、标签或内容" : "搜索剪贴板内容", text: Binding(
                    get: { model.query }, set: model.updateQuery
                ))
                .textFieldStyle(.plain).focused($focused)
                .onKeyPress(.upArrow) { model.move(-1); return .handled }
                .onKeyPress(.downArrow) { model.move(1); return .handled }
                if !model.query.isEmpty {
                    Button { model.query = ""; model.reload(); focused = true } label: {
                        Image(systemName: "xmark.circle.fill")
                    }.buttonStyle(.plain).help("清除搜索")
                }
                Picker("范围", selection: Binding(get: { model.scope }, set: {
                    model.scope = $0; model.reload(); focused = true
                })) {
                    Text("历史").tag(0)
                    Text("收藏").tag(1)
                    Text("片段").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 190)
            }.font(.system(size: 15)).padding(16)
            Divider()
            HStack(spacing: 0) {
                results.frame(width: 325)
                Divider()
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .textBackgroundColor))
            }
            Divider()
            HStack {
                if !model.notice.isEmpty {
                    Text(model.notice).foregroundStyle(.orange)
                    if model.notice.contains("读取失败") {
                        Button("重试") { model.reload(keep: true) }
                    }
                } else {
                    Text(model.busy ? "查找中…" : "\(model.rows.count)\(model.hasMore ? "+" : "") 条")
                    Text("↑ ↓ 选择    双击或回车确认    Esc 关闭").padding(.leading, 12)
                }
                Spacer()
                Button("删除") { model.deleteSelected() }
                    .keyboardShortcut(.delete, modifiers: .command)
                    .disabled(model.busy || model.selection == nil)
                if model.scope != 2 {
                    Button(model.selected?.favorite == true ? "取消收藏" : "收藏") { model.toggle() }
                        .keyboardShortcut("d").disabled(model.busy || model.selection == nil)
                }
                Button(model.selected?.isImage == true ? "使用图片" : "插入文本", action: commit).keyboardShortcut(.defaultAction)
                    .disabled(model.busy || model.selection == nil)
            }.foregroundStyle(.secondary).font(.callout).padding(13)
        }.frame(width: 760, height: 458)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { focused = true; if model.rows.isEmpty { model.reload() } }
    }

    func commit() {
        guard !model.busy, let item = model.selected else { return }
        let ok = copyRow?(item) ?? copy(item.content)
        if !ok { model.notice = "复制失败，请再次复制" }
    }

    private var results: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(model.rows, id: \.id) { row in
                        HStack(spacing: 10) {
                            if row.isImage, let img = model.store.loadImage(for: row) {
                                Image(nsImage: img)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 22, height: 22)
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(0.15)))
                            } else if let swatch = row.swatchColor {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(swatch)
                                    .frame(width: 20, height: 20)
                                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(0.15)))
                            } else {
                                Image(systemName: row.symbol).foregroundStyle(Color.accentColor).frame(width: 20)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: row.title.isEmpty ? "空白开头的文本" : row.title)
                                    .lineLimit(1)
                                    .truncationMode(row.isPath ? .middle : .tail)
                                Text("\(row.kindLabel) · \(row.displayMetaDate)")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            if row.favorite { Image(systemName: "star.fill").foregroundStyle(.orange) }
                        }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(row.id == model.selection ? Color.accentColor.opacity(0.16) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { model.pick(row, clicks: 2) { _ in commit() } }
                        .onTapGesture { model.pick(row, clicks: 1) { _ in }; focused = true }
                        .accessibilityAction { model.pick(row, clicks: 2) { _ in commit() } }
                        .accessibilityAddTraits(.isButton)
                    }
                }.padding(7)
            }.disabled(model.busy)
            .onChange(of: model.selection) { _, id in if let id { reader.scrollTo(id) } }
        }
    }

    @ViewBuilder private var detail: some View {
        if let row = model.selected {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text(row.isImage ? row.title : (model.scope == 2 ? row.title : "内容预览")).font(.headline).lineLimit(1)
                    Spacer()
                    Text(row.isImage ? row.formattedByteSize : "\(row.lineCount) 行 · \(row.content.count) 字符")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.05), in: Capsule())
                }
                if row.isImage {
                    if let img = model.store.loadImage(for: row) {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.1)))
                    } else {
                        Text("图片文件已不存在")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    ScrollView {
                        Text(verbatim: row.content)
                            .font(row.kind == "text" ? .body : .system(.body, design: .monospaced))
                            .lineSpacing(4).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.id("\(model.scope)-\(row.id)")
                }
            }.padding(18)
        } else if model.busy {
            ProgressView().controlSize(.small)
        } else if !model.notice.isEmpty {
            Text(model.notice)
        } else {
            Text(!model.query.isEmpty ? "没有匹配内容，试试更短的关键词" :
                 ["复制一段文字后，它会出现在这里", "在历史中按 ⌘D 收藏常用内容", "在管理看板中新建片段"][model.scope])
                .foregroundStyle(.secondary)
        }
    }
}

final class QuickPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    private var target = InputTarget(nil)
    private var submit: (() -> Void)?

    init(store: ClipStore, scope: Int = 0, existing: SearchModel? = nil,
         write: @escaping (String) -> Bool, writeRow: ((ClipRow) -> Bool)? = nil) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 760, height: 458),
                   styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = "ClipBox"
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let model = existing ?? SearchModel(store: store)
        if existing == nil { model.scope = (0...2).contains(scope) ? scope : 0 }
        let preview = QuickView(model: model, copy: { [weak self] text in
            guard let self, self.target.insert(text, fallback: { write(text) }) else { return false }
            self.cancelOperation(nil)
            return true
        }, copyRow: writeRow.map { handler in
            { [weak self] row in
                guard let self else { return false }
                let copy = { handler(row) }
                guard self.target.insertRow(row, copy: copy) else { return false }
                self.cancelOperation(nil)
                return true
            }
        })
        submit = preview.commit
        contentView = NSHostingView(rootView: preview)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           PickerPanel.shouldCopy(event.keyCode, modifiers: event.modifierFlags,
                                  composing: (firstResponder as? NSTextView)?.hasMarkedText() ?? false) {
            if !event.isARepeat { submit?() }
            return
        }
        super.sendEvent(event)
    }

    func present(target: InputTarget = InputTarget()) {
        self.target = target
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) {
            let area = screen.visibleFrame
            setFrameOrigin(NSPoint(x: area.midX - frame.width/2, y: area.midY - frame.height/2))
        }
        NSApp.activate()
        makeKeyAndOrderFront(nil)
    }

    override func cancelOperation(_ sender: Any?) {
        close()
        target.app?.activate()
    }

    override func resignKey() {
        super.resignKey()
        orderOut(nil)
    }
}
