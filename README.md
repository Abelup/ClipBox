<p align="center">
  <img src="./ClipBox.png" width="112" alt="ClipBox 应用图标">
</p>

<h1 align="center">ClipBox</h1>

<p align="center">macOS 菜单栏剪贴板管理工具。找回之前复制的文字、截图和代码，不必切回原应用。</p>

<p align="center">
  <a href="https://github.com/Abelup/ClipBox/releases/download/v1.2.15/ClipBox-1.2.15-macOS-arm64.zip"><strong>下载 ClipBox 1.2.15 · Apple 芯片</strong></a>
  · <a href="https://github.com/Abelup/ClipBox/releases">全部版本</a>
  · <a href="https://github.com/Abelup/ClipBox/issues">反馈问题</a>
</p>

## 安装与第一次使用

**预编译包要求 Apple 芯片（arm64）和 macOS 27.3 或更新版本。** 当前版本不包含 Intel 可执行文件。可在苹果菜单的「关于本机」中查看芯片和系统版本。

1. 下载上方的 `ClipBox-1.2.15-macOS-arm64.zip`，不要选 GitHub 自动生成的 `Source code`。
2. 解压，将 `ClipBox.app` 拖入「应用程序」，双击启动。它常驻屏幕顶部菜单栏，不会一直显示在程序坞里。
3. 复制两段文字，例如「周一例会」和「周五复盘」。在备忘录里点一下输入位置，按 **⌥ ⇧ V**（Option + Shift + V），搜索「例会」。
4. 双击匹配项或按回车。若应用不能自动插入，回到输入框按 **⌘ V** 手动粘贴。

> 发行包使用本地临时签名，未经 Apple 公证。macOS 可能阻止首次打开。请核对来源和校验值；也可以选择从源码构建。无需关闭系统安全保护。

<details>
<summary>校验 1.2.15 安装包</summary>

在下载目录运行：

```sh
shasum -a 256 ClipBox-1.2.15-macOS-arm64.zip
```

预期 SHA-256：

```text
aeb72c08c4a388f5fcb92dd16db5e4471cc6e85498044473e26e3bbd09d85097
```

</details>

## 三个操作入口

| 入口 | 常用操作 |
| --- | --- |
| 左键点击菜单栏图标 | 搜索历史、切换星标与片段、预览内容、快速选择前九项 |
| 全局快捷键 ⌥ ⇧ V | 在当前应用上方打开面板，查看完整文本或图片，再选择要插入的内容 |
| 右键菜单栏图标 → 打开主窗口 | 按类型筛选、导出 PNG、新建常用片段、修改快捷键、清理未收藏历史 |

**重复使用同一段文字**：在管理看板里新建片段，填写标题、内容和标签。下次切到「常用片段」，搜标题、标签或正文即可。星标适合临时保留某条记录，片段适合长期维护的模板。

**粘贴图片**：先点微信或 Codex 的输入框，再打开 ClipBox 双击图片。自动插入依赖目标应用支持，不会主动按回车发送。在其他应用中，图片默认只复制，需手动粘贴。

## 快捷键

| 快捷键 | 作用范围 | 操作 |
| --- | --- | --- |
| ⌥ ⇧ V | 全局，默认值 | 打开或收起快捷面板 |
| ↑ / ↓ | 菜单栏搜索框 | 选择上一条或下一条 |
| Return | 菜单栏、快捷面板 | 使用所选记录；输入法组词时不触发 |
| ⌘ 1 到 ⌘ 9 | 菜单栏面板 | 使用当前结果中对应的记录 |
| ⌘ D | 历史、收藏列表 | 收藏或取消收藏 |
| ⌘ P | 菜单栏面板 | 预览当前选中项 |
| ⌘ O | 菜单栏面板 | 打开管理看板 |
| ⌘ Delete | 菜单栏、快捷面板 | 删除选中记录，不是取消收藏 |

在管理看板左侧点击「全局呼出」旁的快捷键即可重新录制。新组合至少需要 ⌘、⌥、⌃ 中的一个，按 Esc 取消。若组合被占用，换一个再试。

## 隐私与数据

ClipBox 原生版无需账号或网页服务。它会在运行期间监听系统剪贴板，将历史保存在本机。**数据未加密，也不会自动排除所有标记为私密或临时的条目**，密码、验证码、密钥和截图都有可能被记录。处理敏感信息前可从右键菜单退出 ClipBox。

| 本机路径 | 用途 |
| --- | --- |
| `~/Library/Application Support/ClipBox/clipbox.db` | 历史、星标、片段及图片索引 |
| `~/Library/Application Support/ClipBox/images/` | 图片原件，以 PNG 文件保存 |

- **权限**：自动插入可能需要「系统设置 → 隐私与安全性 → 辅助功能」授权。若系统支持按应用授权，只允许需要粘贴的目标应用即可。
- **清理**：「清理未收藏历史」会移除未收藏的记录和关联图片，保留星标和片段。单条删除与批量清理都没有撤销功能。
- **备份和卸载**：先退出应用，再备份整个数据目录。移除应用不会自动清除这些数据；确认不再需要后再单独移除目录。不要将备份上传到仓库或问题反馈中。

## 常见问题

| 现象 | 排查方法 |
| --- | --- |
| 双击后只复制，没有插入 | 先确认原输入框有光标，再检查辅助功能权限。切换窗口、焦点变化或安全输入框可能阻止插入。可按 ⌘ V 手动粘贴。 |
| 找不到刚复制的图片 | 当前识别 PNG、TIFF 等图像数据，若同时有非空纯文本，优先记录文本。复制文件路径不等同于复制图像。 |
| 连续复制时漏了一条 | 监听间隔约 0.5 秒，短时间内多次覆盖可能只留下最后一项。相同内容会去重更新。 |
| 看板数量和历史总数不同 | 看板单次最多返回 300 条，快捷搜索最多显示 1,000 条。用关键词或类型筛选缩小范围。 |
| 大段文字或大图片没保存 | 单条文本上限为 1,000,000 个 UTF-8 字节，图片转换为 PNG 后上限为 20 MiB。 |

## 从源码构建

需要 macOS 图形桌面、Git、Make 和带 macOS 27.3 或更新 SDK 的 Xcode 命令行工具。原生版使用 SwiftUI、AppKit、SQLite 和 CryptoKit，不依赖 Python 或 Node.js。

```sh
git clone https://github.com/Abelup/ClipBox.git
cd ClipBox
make
make test
open build/ClipBox.app
```

构建产物为 `build/ClipBox.app`。运行开发版会替换正在运行的 ClipBox 实例，并共用本机数据目录。测试使用临时数据库，面板和快捷键测试需要图形桌面。

| 源码 | 职责 |
| --- | --- |
| `menubar/ClipboardMonitor.swift`、`ClipStore.swift` | 监听变化、去重、图片存储和 SQLite 查询 |
| `menubar/MenuPicker.swift`、`PickerPanel.swift`、`QuickPanel.swift` | 搜索、选择、键盘操作和预览 |
| `menubar/InputTarget.swift`、`HotKeyManager.swift` | 原窗口识别、自动插入与全局快捷键 |
| `menubar/DashboardWindow.swift` | 管理看板、收藏、片段、图片导出 |
| `tests/` | 搜索、历史、面板和快捷键回归测试 |

## 反馈问题

请在 [Issues](https://github.com/Abelup/ClipBox/issues) 提供 ClipBox 版本、macOS 版本、目标应用、复现步骤和期望结果。粘贴问题请注明手动 ⌘ V 是否有效。请用示例文字或测试图片复现，并遮挡个人信息。
