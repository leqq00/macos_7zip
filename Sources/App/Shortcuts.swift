import AppKit

/// 一条快捷键定义。主菜单、按钮提示与「快捷键速查」共用同一份常量，避免各处文案不一致。
struct KeyCombo: Equatable {
    let key: String
    let modifiers: NSEvent.ModifierFlags

    init(_ key: String, _ modifiers: NSEvent.ModifierFlags = [.command]) {
        self.key = key
        self.modifiers = modifiers.intersection([.command, .option, .control, .shift])
    }

    /// 面向用户的符号表示（⌃⌥⇧⌘ 顺序 + 键名）。
    var display: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        switch key {
        case "\u{8}": text += "⌫"
        case "\r": text += "↩"
        case "\u{1b}": text += "⎋"
        case "\t": text += "⇥"
        case " ": text += "␣"
        default:
            text += key.count == 1 ? key.uppercased() : key
        }
        return text
    }

    /// 用于冲突检测的规范化标识。
    var identity: String {
        "\(modifiers.rawValue):\(key.lowercased())"
    }
}

/// 全应用快捷键表。
enum Shortcuts {
    // 文件 / 通用
    static let openArchive = KeyCombo("o")
    static let newArchive = KeyCombo("n")
    static let closeWindow = KeyCombo("w")
    static let settings = KeyCombo(",")
    static let hideApp = KeyCombo("h")
    static let hideOthers = KeyCombo("h", [.command, .option])
    static let quit = KeyCombo("q")
    static let shortcutHelp = KeyCombo("/")

    // 编辑
    static let undo = KeyCombo("z")
    static let redo = KeyCombo("z", [.command, .shift])
    static let cut = KeyCombo("x")
    static let copy = KeyCombo("c")
    static let paste = KeyCombo("v")
    static let selectAll = KeyCombo("a")

    // 显示
    static let togglePreview = KeyCombo("p", [.command, .option])
    static let listView = KeyCombo("1")
    static let gridView = KeyCombo("2")
    static let refresh = KeyCombo("r")
    static let toggleSortDirection = KeyCombo("d", [.command, .option])

    // 排序
    static let sortByName = KeyCombo("n", [.control, .command])
    static let sortBySize = KeyCombo("s", [.control, .command])
    static let sortByDate = KeyCombo("d", [.control, .command])
    static let sortByKind = KeyCombo("k", [.control, .command])

    // 操作
    static let preview = KeyCombo("y")
    static let extract = KeyCombo("e")
    static let extractAll = KeyCombo("e", [.command, .shift])
    static let addFiles = KeyCombo("a", [.command, .shift])
    static let delete = KeyCombo("\u{8}")
    static let clean = KeyCombo("k", [.command, .shift])
    static let rename = KeyCombo("r", [.command, .option])
    static let reveal = KeyCombo("r", [.command, .shift])
    static let cancelOperation = KeyCombo(".")

    // 窗口
    static let minimize = KeyCombo("m")

    /// 「文件 → 打开最近 → 清除菜单」
    static let clearRecent = KeyCombo("\u{8}", [.command, .option])

    // 窗口内按钮快捷键（不属于主菜单，仅在对应窗口内生效）
    static let settingsSetDefault = KeyCombo("d")
    static let settingsFileTypes = KeyCombo("f", [.command, .shift])
    static let fileTypesSelectAll = KeyCombo("a", [.command, .option])
    static let fileTypesSelectNone = KeyCombo("n", [.command, .option])
    static let fileTypesSelectBuiltin = KeyCombo("b", [.command, .option])
    static let fileTypesDeleteCustom = KeyCombo("\u{8}")
    static let fileTypesApply = KeyCombo("\r")

    /// 过滤器快捷键：⌃⌘1 … ⌃⌘7，顺序与 ArchiveFilter.allCases 一致。
    static func filter(_ index: Int) -> KeyCombo {
        KeyCombo("\(index + 1)", [.control, .command])
    }

    /// 打开最近：⌥⌘1 … ⌥⌘9。
    static func recent(_ number: Int) -> KeyCombo {
        KeyCombo("\(number)", [.command, .option])
    }

    /// 主菜单所有快捷键（含动态的过滤与最近打开），用于唯一性检查。
    static var menuCombos: [(title: String, combo: KeyCombo)] {
        var list: [(String, KeyCombo)] = [
            (L("打开压缩包…"), openArchive),
            (L("压缩文件或文件夹…"), newArchive),
            (L("关闭窗口"), closeWindow),
            (L("设置…"), settings),
            (L("隐藏 7-Zip GUI"), hideApp),
            (L("隐藏其他"), hideOthers),
            (L("退出 7-Zip GUI"), quit),
            (L("快捷键速查…"), shortcutHelp),
            (L("撤销"), undo),
            (L("重做"), redo),
            (L("剪切"), cut),
            (L("拷贝"), copy),
            (L("粘贴"), paste),
            (L("全选"), selectAll),
            (L("显示/隐藏预览"), togglePreview),
            (L("列表视图"), listView),
            (L("网格视图"), gridView),
            (L("刷新"), refresh),
            (L("按名称排序"), sortByName),
            (L("按大小排序"), sortBySize),
            (L("按修改日期排序"), sortByDate),
            (L("按种类排序"), sortByKind),
            (L("切换排序方向"), toggleSortDirection),
            (L("预览所选文件"), preview),
            (L("解压所选…"), extract),
            (L("全部解压…"), extractAll),
            (L("添加文件…"), addFiles),
            (L("删除"), delete),
            (L("清理"), clean),
            (L("重命名…"), rename),
            (L("在访达中显示压缩包"), reveal),
            (L("取消当前操作"), cancelOperation),
            (L("清除最近菜单"), clearRecent),
            (L("最小化"), minimize),
        ]
        for (i, f) in ArchiveFilter.allCases.enumerated() {
            list.append((L("过滤器：%@", String(describing: f.title)), filter(i)))
        }
        for n in 1...9 {
            list.append((L("打开最近 %@", String(describing: n)), recent(n)))
        }
        return list
    }

    /// 返回重复的快捷键描述；为空表示无冲突。
    static func duplicateCombos(in combos: [(title: String, combo: KeyCombo)]) -> [String] {
        var seen: [String: [String]] = [:]
        for entry in combos {
            seen[entry.combo.identity, default: []].append(entry.title)
        }
        return seen.filter { $0.value.count > 1 }
            .map { L("%@ = %@ 次", String(describing: $0.value.joined(separator: " / ")), String(describing: $0.value.count)) }
            .sorted()
    }

    /// 窗口内按钮快捷键的唯一性检查（设置窗口与文件类型窗口各自一组）。
    static var windowCombos: [(window: String, combo: KeyCombo)] {
        [
            (L("设置：设为默认解压工具"), settingsSetDefault),
            (L("设置：文件类型关联…"), settingsFileTypes),
            (L("文件类型：全选"), fileTypesSelectAll),
            (L("文件类型：全不选"), fileTypesSelectNone),
            (L("文件类型：全选内置"), fileTypesSelectBuiltin),
            (L("文件类型：删除自定义"), fileTypesDeleteCustom),
            (L("文件类型：应用关联"), fileTypesApply),
        ]
    }
}

/// 可被 Tab 聚焦并用方向键 / PageUp / PageDown / Home / End 滚动的滚动视图（快捷键速查面板用）。
@MainActor
final class HelpScrollView: NSScrollView {
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusRingType = .none
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        FocusRing.draw(in: self)
    }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if mods.isEmpty {
            switch event.keyCode {
            case 125: scrollBy(40); return
            case 126: scrollBy(-40); return
            case 121: scrollBy(bounds.height - 40); return
            case 116: scrollBy(-(bounds.height - 40)); return
            case 115: scrollTo(y: 0); return
            case 119: scrollToEnd(); return
            default: break
            }
        }
        super.keyDown(with: event)
    }

    private var maxScrollY: CGFloat {
        guard let doc = documentView else { return 0 }
        return max(0, doc.bounds.height - contentView.bounds.height)
    }

    private func scrollBy(_ dy: CGFloat) {
        scrollTo(y: contentView.bounds.origin.y + dy)
    }

    private func scrollTo(y: CGFloat) {
        let clamped = max(0, min(maxScrollY, y))
        contentView.scroll(to: NSPoint(x: contentView.bounds.origin.x, y: clamped))
        reflectScrolledClipView(contentView)
    }

    private func scrollToEnd() {
        scrollTo(y: maxScrollY)
    }
}

/// 「快捷键速查」面板的内容与视图（帮助菜单与 --snapshot 截图共用）。
struct ShortcutHelpSection {
    let title: String
    let rows: [(action: String, keys: String)]
}

@MainActor
enum ShortcutHelp {
    static let sections: [ShortcutHelpSection] = [
        ShortcutHelpSection(title: L("文件与通用"), rows: [
            (L("打开压缩包…"), Shortcuts.openArchive.display),
            (L("压缩文件或文件夹…"), Shortcuts.newArchive.display),
            (L("设置…"), Shortcuts.settings.display),
            (L("关闭窗口"), Shortcuts.closeWindow.display),
            (L("快捷键速查…"), Shortcuts.shortcutHelp.display),
            (L("退出 7-Zip GUI"), Shortcuts.quit.display),
        ]),
        ShortcutHelpSection(title: L("浏览与显示"), rows: [
            (L("列表视图"), Shortcuts.listView.display),
            (L("网格视图"), Shortcuts.gridView.display),
            (L("显示 / 隐藏预览"), Shortcuts.togglePreview.display),
            (L("预览所选文件"), L("%@ 或 空格", String(describing: Shortcuts.preview.display))),
            (L("刷新"), Shortcuts.refresh.display),
            (L("按名称排序"), Shortcuts.sortByName.display),
            (L("按大小排序"), Shortcuts.sortBySize.display),
            (L("按修改日期排序"), Shortcuts.sortByDate.display),
            (L("按种类排序"), Shortcuts.sortByKind.display),
            (L("切换升序 / 降序"), Shortcuts.toggleSortDirection.display),
        ]),
        ShortcutHelpSection(title: L("过滤器"), rows: ArchiveFilter.allCases.enumerated().map {
            ($0.element.title, Shortcuts.filter($0.offset).display)
        }),
        ShortcutHelpSection(title: L("操作"), rows: [
            (L("解压所选文件…"), Shortcuts.extract.display),
            (L("全部解压…"), Shortcuts.extractAll.display),
            (L("添加文件…"), Shortcuts.addFiles.display),
            (L("删除所选条目"), L("%@ 或 Delete", String(describing: Shortcuts.delete.display))),
            (L("清理系统隐藏文件"), Shortcuts.clean.display),
            (L("重命名…"), Shortcuts.rename.display),
            (L("在访达中显示压缩包"), Shortcuts.reveal.display),
            (L("取消当前操作"), L("%@ 或 Esc", String(describing: Shortcuts.cancelOperation.display))),
        ]),
        ShortcutHelpSection(title: L("主窗口键盘操作"), rows: [
            (L("移动选择"), "↑ ↓ ← →"),
            (L("展开 / 折叠目录（列表）"), L("← → 或 ↩")),
            (L("预览选中文件"), L("空格 或 ↩")),
            (L("全选"), "⌘A"),
            (L("首项 / 末项"), "Home / End"),
            (L("翻页"), "Page Up / Page Down"),
            (L("打开最近第 1–9 项"), "⌥⌘1 … ⌥⌘9"),
            (L("清除最近打开菜单"), Shortcuts.clearRecent.display),
        ]),
        ShortcutHelpSection(title: L("对话框与表单"), rows: [
            (L("确认 / 执行主操作"), "↩"),
            (L("取消 / 关闭"), "Esc"),
            (L("在控件间切换"), "Tab / ⇧Tab"),
            (L("按下按钮 / 切换勾选"), L("空格")),
            (L("调整选项 / 弹出菜单"), L("方向键")),
        ]),
        ShortcutHelpSection(title: L("设置窗口"), rows: [
            (L("设为默认解压工具"), Shortcuts.settingsSetDefault.display),
            (L("文件类型关联…"), Shortcuts.settingsFileTypes.display),
            (L("完成并关闭"), L("Esc 或 ⌘W")),
            (L("密码本：添加输入框内容"), "↩"),
            (L("密码本：删除选中密码"), L("⌫ 或 ⌘⌫")),
            (L("排除规则编辑器：离开文本框"), "Tab / ⇧Tab"),
        ]),
        ShortcutHelpSection(title: L("文件类型关联窗口"), rows: [
            (L("切换当前行勾选"), L("空格 或 ↩")),
            (L("全选 / 全不选"), "\(Shortcuts.fileTypesSelectAll.display) / \(Shortcuts.fileTypesSelectNone.display)"),
            (L("全选内置"), Shortcuts.fileTypesSelectBuiltin.display),
            (L("删除自定义后缀"), Shortcuts.fileTypesDeleteCustom.display),
            (L("应用关联"), Shortcuts.fileTypesApply.display),
            (L("完成并关闭"), "Esc"),
        ]),
    ]

    static func attributedText() -> NSAttributedString {
        let result = NSMutableAttributedString()
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .left, location: 292)]
        paragraph.defaultTabInterval = 292
        paragraph.paragraphSpacing = 3
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ]
        let actionAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ]
        let keyAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.controlAccentColor,
            .paragraphStyle: paragraph,
        ]
        for (i, section) in sections.enumerated() {
            if i > 0 {
                result.append(NSAttributedString(string: "\n", attributes: actionAttrs))
            }
            result.append(NSAttributedString(string: section.title + "\n", attributes: titleAttrs))
            for row in section.rows {
                result.append(NSAttributedString(string: row.action + "\t", attributes: actionAttrs))
                result.append(NSAttributedString(string: row.keys + "\n", attributes: keyAttrs))
            }
        }
        return result
    }

    static func makeAccessoryView() -> HelpScrollView {
        let width: CGFloat = 500
        let height: CGFloat = 440
        let scroll = HelpScrollView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        textView.isEditable = false
        textView.isSelectable = false
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 10, height: 10)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textStorage?.setAttributedString(attributedText())
        scroll.documentView = textView
        return scroll
    }

    static func makeAlert() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = L("键盘快捷键")
        alert.informativeText = L("所有操作都可以通过键盘完成；以下为常用快捷键。")
        alert.addButton(withTitle: L("好"))
        let close = alert.addButton(withTitle: L("关闭"))
        close.keyEquivalent = "\u{1b}"
        let scroll = makeAccessoryView()
        alert.accessoryView = scroll
        // 焦点放在滚动区域：↑↓ / PageUp / PageDown 滚动速查表；回车点「好」，Esc 关闭
        alert.window.initialFirstResponder = scroll
        return alert
    }
}
