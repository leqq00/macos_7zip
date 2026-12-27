import AppKit

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// 两个 sheet（解压 / 压缩对话框）共用的窗口与按钮搭建辅助。
enum SheetBuilder {
    /// 创建带 FlippedView 内容视图的标题栏 sheet 窗口。
    static func makeWindow(title: String, width: CGFloat, height: CGFloat) -> (window: NSWindow, content: FlippedView) {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                           styleMask: [.titled], backing: .buffered, defer: false)
        win.title = title
        let content = FlippedView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        win.contentView = content
        return (win, content)
    }

    /// 在右下角添加「取消」「确定」按钮（Esc / 回车快捷键），返回按钮以便加入 Tab 焦点循环。
    @discardableResult
    static func addActionButtons(to content: NSView, width: CGFloat, y: CGFloat, okTitle: String,
                                 target: AnyObject, cancelAction: Selector, okAction: Selector) -> (cancel: NSButton, ok: NSButton) {
        let cancel = FocusableButton(title: "取消", target: target, action: cancelAction)
        cancel.bezelStyle = .rounded
        cancel.keyEquivalent = "\u{1b}"
        cancel.toolTip = "取消（Esc）"
        cancel.frame = NSRect(x: width - 196, y: y, width: 80, height: 28)
        content.addSubview(cancel)
        let ok = FocusableButton(title: okTitle, target: target, action: okAction)
        ok.bezelStyle = .rounded
        ok.keyEquivalent = "\r"
        ok.toolTip = "\(okTitle)（↩）"
        ok.frame = NSRect(x: width - 106, y: y, width: 86, height: 28)
        content.addSubview(ok)
        return (cancel, ok)
    }
}
