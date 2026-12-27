import AppKit

@MainActor
final class WindowManager {
    static let shared = WindowManager()
    private(set) var controllers: [ArchiveWindowController] = []
    var settingsController: SettingsWindowController?
    var fileTypesController: FileTypeWindowController?

    func openArchive(at url: URL) {
        let url = url.standardizedFileURL
        if let existing = controllers.first(where: { $0.archiveURL == url && $0.window?.isVisible == true }) {
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        if let empty = controllers.first(where: { $0.archiveURL == nil && !$0.loadingArchive && $0.window?.isVisible == true }) {
            empty.window?.makeKeyAndOrderFront(nil)
            empty.loadArchive(url)
            return
        }
        let c = ArchiveWindowController()
        controllers.append(c)
        c.showWindow(nil)
        c.window?.makeKeyAndOrderFront(nil)
        c.loadArchive(url)
    }

    func showWelcome() {
        if let visible = controllers.first(where: { $0.window?.isVisible == true }) {
            visible.window?.makeKeyAndOrderFront(nil)
            return
        }
        if let existing = controllers.first {
            existing.showWindow(nil)
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        let c = ArchiveWindowController()
        controllers.append(c)
        c.showWindow(nil)
        c.window?.makeKeyAndOrderFront(nil)
    }

    /// 确保有一个可用于挂载对话框/提示的窗口。
    func ensureWindow() -> NSWindow {
        if let key = NSApp.keyWindow, controllers.contains(where: { $0.window === key }) {
            return key
        }
        if let visible = controllers.first(where: { $0.window?.isVisible == true }), let w = visible.window {
            w.makeKeyAndOrderFront(nil)
            return w
        }
        let c = ArchiveWindowController()
        controllers.append(c)
        c.showWindow(nil)
        c.window?.makeKeyAndOrderFront(nil)
        return c.window!
    }

    func controllerClosed(_ controller: ArchiveWindowController) {
        controllers.removeAll { $0 === controller }
    }

    var activeController: ArchiveWindowController? {
        if let key = NSApp.keyWindow, let c = controllers.first(where: { $0.window === key }) { return c }
        if let main = NSApp.mainWindow, let c = controllers.first(where: { $0.window === main }) { return c }
        return controllers.first(where: { $0.window?.isVisible == true })
    }

    /// 仅当键盘焦点窗口是主窗口本身（不是设置/文件类型窗口，也不是主窗口弹出的 sheet）时返回该控制器。
    /// 主窗口专属菜单快捷键据此决定是否生效，避免在其他窗口的文本框里误触主窗口操作。
    var keyArchiveController: ArchiveWindowController? {
        guard let key = NSApp.keyWindow, key.sheetParent == nil, key.attachedSheet == nil else { return nil }
        return controllers.first(where: { $0.window === key })
    }

    /// 「打开最近 → 清除菜单」后刷新各欢迎页的最近列表。
    func refreshWelcomeRecent() {
        for c in controllers { c.refreshWelcomeRecent() }
    }

    func showSettings() {
        if settingsController == nil { settingsController = SettingsWindowController() }
        settingsController?.showWindow(nil)
        settingsController?.window?.makeKeyAndOrderFront(nil)
    }

    /// 文件类型关联管理窗口。
    func showFileTypes() {
        if fileTypesController == nil { fileTypesController = FileTypeWindowController() }
        fileTypesController?.showWindow(nil)
        fileTypesController?.window?.makeKeyAndOrderFront(nil)
    }

    /// Finder 扩展触发的「自定义压缩」。
    func showCompressDialog(sources: [URL]) {
        guard !sources.isEmpty else { return }
        let window = ensureWindow()
        NSApp.activate(ignoringOtherApps: true)
        Workflow.showCompressDialog(sources: sources, window: window)
    }
}
