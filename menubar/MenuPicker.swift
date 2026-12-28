import SwiftUI

extension SearchModel {
    func quickItem(_ number: Int) -> ClipRow? {
        guard !busy, (1...9).contains(number), rows.indices.contains(number - 1) else { return nil }
        return rows[number - 1]
    }
}

struct MenuPicker: View {
    @ObservedObject var model: SearchModel
    let preview: () -> Void
    let dashboard: () -> Void
    let copy: (String) -> Bool
    var copyRow: ((ClipRow) -> Bool)? = nil
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            // Search Header
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(model.scope == 2 ? "搜索片段标题、标签或内容" : "搜索剪贴板内容", text: Binding(
                    get: { model.query }, set: model.updateQuery
                ))
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($focused)
                .onKeyPress(.upArrow) { model.move(-1); return .handled }
                .onKeyPress(.downArrow) { model.move(1); return .handled }

                if !model.query.isEmpty {
                    Button {
                        model.query = ""
                        model.reload()
                        focused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .help("清空搜索")
                }

                Button(action: dashboard) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .keyboardShortcut("o")
                .help("打开管理看板  ⌘O")
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .frame(height: 50)

            // Scope Tabs + Accurate Count
            HStack(spacing: 6) {
                tab(0, "历史", "clock")
                tab(1, "收藏", "star")
                tab(2, "片段", "bookmark")
                Spacer()
                if model.busy {
                    ProgressView().controlSize(.small)
                } else {
                    Text(countText)
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.045), in: Capsule())
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .padding(.bottom, 10)

            Divider().opacity(0.6)

            // Scrollable Results with Soft Edge Spacing
            list

            Divider().opacity(0.6)

            // Footer Bar
            HStack(spacing: 10) {
                if !model.notice.isEmpty {
                    Text(model.notice)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                    if model.notice.contains("读取失败") {
                        Button("重试") { model.reload(keep: true) }
                            .foregroundStyle(Color.accentColor)
                    }
                } else {
                    keyHint("↑↓", "选择")
                    keyHint("↩", model.selected?.isImage == true ? "使用图片" : "插入")
                }

                Spacer()

                if model.scope != 2 {
                    footerButton(
                        title: model.selected?.favorite == true ? "取消收藏" : "收藏",
                        systemImage: model.selected?.favorite == true ? "star.fill" : "star",
                        tint: model.selected?.favorite == true ? .orange : .secondary,
                        helpText: "切换收藏  ⌘D",
                        action: { model.toggle() }
                    )
                    .keyboardShortcut("d")
                    .disabled(model.busy || model.selection == nil)
                }

                footerButton(
                    title: "预览",
                    systemImage: "sidebar.right",
                    tint: .secondary,
                    helpText: "预览选中内容  ⌘P",
                    action: preview
                )
                .keyboardShortcut("p")
                .disabled(model.busy || model.selection == nil)
            }
            .font(.system(size: 11.5))
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.95))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.primary.opacity(0.12)))
        .buttonStyle(.plain)
        .background {
            ForEach(1...9, id: \.self) { n in
                Button("") { commit(model.quickItem(n)) }
                    .keyboardShortcut(KeyEquivalent(Character(String(n))))
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
            }
            Button("") { model.deleteSelected() }
                .keyboardShortcut(.delete, modifiers: .command)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .onAppear { focused = true; model.reload() }
    }

    private var countText: String {
        let count = model.rows.count
        let suffix = model.hasMore ? "+" : ""
        let prefix = model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "匹配 "
        return "\(prefix)\(count)\(suffix) 条"
    }

    private func keyHint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            Text(label)
                .foregroundStyle(.secondary)
        }
    }

    private func footerButton(
        title: String,
        systemImage: String,
        tint: Color,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(tint)
                Text(title)
                    .foregroundStyle(.primary.opacity(0.85))
            }
            .padding(.horizontal, 8)
            .frame(height: 25)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .help(helpText)
    }

    private func tab(_ scope: Int, _ title: String, _ icon: String) -> some View {
        let active = scope == model.scope
        return Button {
            model.scope = scope
            model.reload()
            focused = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: active ? .semibold : .regular))
                Text(title)
            }
            .font(.system(size: 12, weight: active ? .semibold : .medium))
            .foregroundStyle(active ? Color.accentColor : .secondary)
            .padding(.horizontal, 11)
            .frame(height: 27)
            .background(active ? Color.accentColor.opacity(0.13) : Color.clear, in: Capsule())
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var list: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                        item(row, index).id(row.id)
                    }
                }
                .padding(.leading, 8)
                .padding(.trailing, 12)
                .padding(.vertical, 8)
            }
            .disabled(model.busy)
            .onChange(of: model.selection) { _, id in
                if let id { reader.scrollTo(id) }
            }
            .overlay {
                if model.rows.isEmpty && !model.busy && model.notice.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: model.query.isEmpty ? "tray" : "magnifyingglass")
                            .font(.system(size: 24))
                            .foregroundStyle(.tertiary)
                        Text(!model.query.isEmpty ? "没有匹配的内容，试试更短的关键词" :
                             ["复制文字后会出现在这里", "选中历史记录，按 ⌘D 收藏", "在管理看板中新建常用片段"][model.scope])
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func item(_ row: ClipRow, _ index: Int) -> some View {
        let selected = model.selection == row.id
        let hovered = model.hovered == row.id
        let color: Color = model.scope == 2 ? .orange :
            ["code": Color.teal, "url": .blue, "json": .indigo, "color": .pink][row.kind] ?? .secondary

        return HStack(spacing: 0) {
            Group {
                HStack(spacing: 10) {
                    if row.isImage, let img = model.store.loadImage(for: row) {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 28, height: 28)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(.primary.opacity(0.14), lineWidth: 0.8)
                            )
                    } else if let swatch = row.swatchColor {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(swatch)
                            .frame(width: 28, height: 28)
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(.primary.opacity(0.15), lineWidth: 1)
                            )
                    } else {
                        Image(systemName: row.symbol)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(color)
                            .frame(width: 28, height: 28)
                            .background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(verbatim: row.title.isEmpty ? "空白开头的文本" : row.title)
                            .font(.system(size: 13, weight: selected ? .medium : .regular))
                            .lineLimit(1)
                            .truncationMode(row.isPath ? .middle : .tail)
                        HStack(spacing: 6) {
                            Text(row.kindLabel)
                            if !row.displayMetaDate.isEmpty {
                                Text("·")
                                    .foregroundStyle(.tertiary)
                                Text(row.displayMetaDate)
                            }
                            if row.isImage {
                                Text("·")
                                    .foregroundStyle(.tertiary)
                                Text(row.formattedByteSize)
                            } else if row.lineCount > 1 {
                                Text("·")
                                    .foregroundStyle(.tertiary)
                                Text("\(row.lineCount) 行")
                            }
                            if row.favorite {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.orange)
                            }
                        }
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 6)

                    if !hovered && index < 9 {
                        Text("⌘\(index + 1)")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(selected ? Color.accentColor : .secondary)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 2)
                            .background(
                                (selected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.055)),
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                            )
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 46)
                .contentShape(Rectangle())
            }
            .onTapGesture(count: 2) { model.pick(row, clicks: 2) { commit($0) } }
            .onTapGesture { model.pick(row, clicks: 1) { _ in } }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.pick(row, clicks: 2) { commit($0) } }
            .help(row.isImage ? "双击尝试插入微信或 Codex，其他应用仅复制" : "单击选中，双击插入原输入框")

            if hovered {
                HStack(spacing: 2) {
                    if model.scope != 2 {
                        actionIcon(
                            symbol: row.favorite ? "star.fill" : "star",
                            tint: row.favorite ? .orange : .secondary,
                            helpText: row.favorite ? "取消收藏 (⌘D)" : "收藏 (⌘D)"
                        ) {
                            model.selection = row.id
                            model.toggle()
                        }
                    }
                    actionIcon(
                        symbol: "eye",
                        tint: .secondary,
                        helpText: "预览全文 (⌘P)"
                    ) {
                        model.selection = row.id
                        preview()
                    }
                    actionIcon(
                        symbol: "trash",
                        tint: .secondary,
                        helpText: "删除 (⌘⌫)"
                    ) {
                        model.deleteRow(row)
                    }
                }
                .padding(.trailing, 6)
            }
        }
        .background(
            Color.accentColor.opacity(hovered ? 0.15 : (selected ? 0.10 : 0)),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(selected && !hovered ? Color.accentColor.opacity(0.22) : Color.clear, lineWidth: 0.8)
        )
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { model.hovered = row.id }
            else if model.hovered == row.id { model.hovered = nil }
        }
    }

    private func actionIcon(symbol: String, tint: Color, helpText: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 26, height: 28)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
        }
        .help(helpText)
    }

    func commit(_ row: ClipRow?) {
        guard !model.busy, let row else { return }
        let ok = copyRow?(row) ?? copy(row.content)
        if !ok { model.notice = "复制失败，请重试" }
    }
}
