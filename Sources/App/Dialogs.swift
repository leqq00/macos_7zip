import AppKit

/// 通用提示/输入对话框。
@MainActor
enum Dialogs {
    /// 通用提示。传入普通窗口时以窗口 sheet 呈现；未传窗口或目标本身是 sheet/已挂 sheet 时用应用模态，
    /// 避免在现有 sheet 上嵌套 sheet（macOS 对嵌套 sheet 支持有限，会排队或出现层级异常）。
    static func alert(_ title: String, message: String = "", style: NSAlert.Style = .warning, window: NSWindow? = nil) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = style
        alert.addButton(withTitle: L("好"))
        if let window, !window.isSheet, window.attachedSheet == nil {
            alert.beginSheetModal(for: window, completionHandler: nil)
        } else {
            alert.runModal()
        }
    }

    static func confirm(_ title: String, message: String = "", okTitle: String = L("确定"), cancelTitle: String = L("取消"), destructive: Bool = false) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = destructive ? .warning : .informational
        let ok = alert.addButton(withTitle: okTitle)
        ok.hasDestructiveAction = destructive
        alert.addButton(withTitle: cancelTitle)
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func promptText(title: String, message: String = "", initial: String = "", placeholder: String = "") -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L("确定"))
        alert.addButton(withTitle: L("取消"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = initial
        field.placeholderString = placeholder
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    static func promptPassword(title: String, message: String = "", initial: String = "",
                               showRemember: Bool = true, remember: Bool = true) -> (password: String, remember: Bool)? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L("确定"))
        alert.addButton(withTitle: L("取消"))
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: showRemember ? 66 : 28))
        let field = NSSecureTextField(frame: NSRect(x: 0, y: showRemember ? 40 : 2, width: 280, height: 24))
        field.stringValue = initial
        field.placeholderString = L("请输入密码")
        container.addSubview(field)
        var checkbox: NSButton?
        if showRemember {
            let cb = FocusableButton(checkboxWithTitle: L("记住密码"), target: nil, action: nil)
            cb.frame = NSRect(x: 0, y: 8, width: 200, height: 20)
            cb.state = remember ? .on : .off
            cb.toolTip = L("Tab 切换焦点，空格勾选 / 取消")
            container.addSubview(cb)
            checkbox = cb
        }
        alert.accessoryView = container
        alert.window.initialFirstResponder = field
        if let checkbox {
            // 密码框 ↔ 记住密码 复选框之间 Tab 切换；确定 / 取消仍由回车 / Esc 触发
            KeyLoop.connect([field, checkbox], in: alert.window, initial: field)
        }
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return (field.stringValue, checkbox?.state == .on)
    }

    /// 编辑压缩排除规则（每行一个模式）。返回规范化后的规则；取消返回 nil。
    static func promptExcludePatterns(initial: [String]) -> [String]? {
        let alert = NSAlert()
        alert.messageText = L("自定义排除规则")
        alert.informativeText = L("每行一个模式，支持 * 和 ? 通配符；对任意层级的文件和文件夹递归生效。例如：__MACOSX、.DS_Store、._*、node_modules、*.log")
        alert.addButton(withTitle: L("确定"))
        alert.addButton(withTitle: L("取消"))
        let helper = ExcludeRulesPromptHelper(patterns: initial)
        alert.accessoryView = helper.view
        alert.window.initialFirstResponder = helper.editor.textView
        helper.installKeyLoop(in: alert.window)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return CompressionExclusions.parse(helper.editor.textView.string)
    }

    /// 显示「键盘快捷键」面板：普通窗口以 sheet 呈现，sheet 内或模态状态下用应用模态面板。
    static func showShortcutHelp(hostWindow: NSWindow? = nil) {
        let alert = ShortcutHelp.makeAlert()
        if let host = hostWindow ?? NSApp.keyWindow, host.sheetParent == nil, host.attachedSheet == nil {
            alert.beginSheetModal(for: host, completionHandler: nil)
        } else {
            alert.runModal()
        }
    }
}
