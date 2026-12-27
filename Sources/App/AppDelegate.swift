import AppKit
import CoreServices

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSMenuDelegate {
    private let servicesMenu = NSMenu(title: L("服务"))
    private let recentMenu = NSMenu(title: L("打开最近"))

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 确保 sevenzip:// 始终由本应用处理（Finder 扩展通过该 scheme 回调）
        if let bundleID = Bundle.main.bundleIdentifier {
            LSSetDefaultHandlerForURLScheme("sevenzip" as CFString, bundleID as CFString)
        }
        // 让主应用识别用户配置的自定义压缩包后缀（拖放、最近打开等）
        FileTypeAssociationManager.syncArchiveExtensions()
        // 清理上次运行遗留的临时 tar 缓存，避免大包长期占用临时目录
        SevenZip.shared.purgeStaleCache()
        buildMenu()
        WindowManager.shared.showWelcome()
        NSApp.activate(ignoringOtherApps: true)
        NotificationCenter.default.addObserver(forName: SettingsStore.saveFailedNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let message = SettingsStore.shared.lastSaveError ?? L("未知错误")
                Dialogs.alert(L("无法保存设置"), message: L("设置无法写入磁盘（%@），当前修改可能不会被保存。", String(describing: message)), window: WindowManager.shared.controllers.first?.window)
            }
        }
        if let warning = SettingsStore.shared.consumeLoadWarning() {
            Task { @MainActor in
                Dialogs.alert(L("设置文件无法读取"), message: warning, window: WindowManager.shared.controllers.first?.window)
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.scheme?.lowercased() == "sevenzip" {
                ActionRouter.handle(url: url)
            } else if url.isFileURL {
                WindowManager.shared.openArchive(at: url)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // 设置写盘有防抖，退出前同步落盘；随后清理临时 tar 缓存。
        SettingsStore.shared.flush()
        SevenZip.shared.clearTemporaryCache()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { WindowManager.shared.showWelcome() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    // MARK: - 菜单

    private func item(_ title: String, _ action: Selector?, _ shortcut: KeyCombo? = nil, target: AnyObject? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: shortcut?.key ?? "")
        if let shortcut { i.keyEquivalentModifierMask = shortcut.modifiers }
        if let target { i.target = target }
        return i
    }

    private func sortColumn(for tag: Int) -> String {
        switch tag {
        case 1: return "size"
        case 2: return "date"
        case 3: return "kind"
        default: return "name"
        }
    }

    /// 构建主菜单（SelfTest 也会调用以检查快捷键完整性）。
    func buildMenu() {
        let mainMenu = NSMenu()

        // 应用菜单
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "7-Zip GUI")
        appMenu.addItem(item(L("关于 7-Zip GUI"), #selector(showAbout), target: self))
        appMenu.addItem(.separator())
        appMenu.addItem(item(L("设置…"), #selector(showSettings), Shortcuts.settings, target: self))
        appMenu.addItem(.separator())
        let servicesItem = NSMenuItem(title: L("服务"), action: nil, keyEquivalent: "")
        servicesItem.submenu = servicesMenu
        appMenu.addItem(servicesItem)
        NSApp.servicesMenu = servicesMenu
        appMenu.addItem(.separator())
        appMenu.addItem(item(L("隐藏 7-Zip GUI"), #selector(NSApplication.hide(_:)), Shortcuts.hideApp, target: NSApp))
        appMenu.addItem(item(L("隐藏其他"), #selector(NSApplication.hideOtherApplications(_:)), Shortcuts.hideOthers, target: NSApp))
        appMenu.addItem(item(L("显示全部"), #selector(NSApplication.unhideAllApplications(_:)), target: NSApp))
        appMenu.addItem(.separator())
        appMenu.addItem(item(L("退出 7-Zip GUI"), #selector(NSApplication.terminate(_:)), Shortcuts.quit, target: NSApp))
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // 文件
        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: L("文件"))
        fileMenu.addItem(item(L("打开压缩包…"), #selector(openArchiveMenu), Shortcuts.openArchive, target: self))
        fileMenu.addItem(item(L("压缩文件或文件夹…"), #selector(newArchiveMenu), Shortcuts.newArchive, target: self))
        recentMenu.delegate = self
        let recentItem = NSMenuItem(title: L("打开最近"), action: nil, keyEquivalent: "")
        recentItem.submenu = recentMenu
        fileMenu.addItem(recentItem)
        fileMenu.addItem(.separator())
        fileMenu.addItem(item(L("关闭窗口"), #selector(NSWindow.performClose(_:)), Shortcuts.closeWindow))
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        // 编辑
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: L("编辑"))
        editMenu.addItem(item(L("撤销"), Selector(("undo:")), Shortcuts.undo))
        editMenu.addItem(item(L("重做"), Selector(("redo:")), Shortcuts.redo))
        editMenu.addItem(.separator())
        editMenu.addItem(item(L("剪切"), #selector(NSText.cut(_:)), Shortcuts.cut))
        editMenu.addItem(item(L("拷贝"), #selector(NSText.copy(_:)), Shortcuts.copy))
        editMenu.addItem(item(L("粘贴"), #selector(NSText.paste(_:)), Shortcuts.paste))
        editMenu.addItem(item(L("全选"), #selector(NSText.selectAll(_:)), Shortcuts.selectAll))
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        // 显示
        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: L("显示"))
        viewMenu.addItem(item(L("显示/隐藏预览"), #selector(togglePreviewMenu), Shortcuts.togglePreview, target: self))
        viewMenu.addItem(item(L("列表视图"), #selector(listViewMenu), Shortcuts.listView, target: self))
        viewMenu.addItem(item(L("网格视图"), #selector(gridViewMenu), Shortcuts.gridView, target: self))
        viewMenu.addItem(.separator())
        viewMenu.addItem(item(L("刷新"), #selector(refreshMenu), Shortcuts.refresh, target: self))
        viewMenu.addItem(.separator())

        // 排序方式子菜单
        let sortMenu = NSMenu(title: L("排序方式"))
        let sortItems: [(String, KeyCombo, Int)] = [
            (L("按名称排序"), Shortcuts.sortByName, 0),
            (L("按大小排序"), Shortcuts.sortBySize, 1),
            (L("按修改日期排序"), Shortcuts.sortByDate, 2),
            (L("按种类排序"), Shortcuts.sortByKind, 3),
        ]
        for (title, combo, tag) in sortItems {
            let mi = item(title, #selector(sortMenuAction(_:)), combo, target: self)
            mi.tag = tag
            sortMenu.addItem(mi)
        }
        sortMenu.addItem(.separator())
        sortMenu.addItem(item(L("切换排序方向"), #selector(toggleSortDirectionMenu), Shortcuts.toggleSortDirection, target: self))
        let sortItem = NSMenuItem(title: L("排序方式"), action: nil, keyEquivalent: "")
        sortItem.submenu = sortMenu
        viewMenu.addItem(sortItem)

        // 过滤器子菜单
        let filterMenu = NSMenu(title: L("过滤器"))
        for (i, f) in ArchiveFilter.allCases.enumerated() {
            let mi = item(f.title, #selector(filterMenuAction(_:)), Shortcuts.filter(i), target: self)
            mi.tag = f.rawValue
            filterMenu.addItem(mi)
        }
        let filterItem = NSMenuItem(title: L("过滤器"), action: nil, keyEquivalent: "")
        filterItem.submenu = filterMenu
        viewMenu.addItem(filterItem)
        viewItem.submenu = viewMenu
        mainMenu.addItem(viewItem)

        // 操作
        let actionItem = NSMenuItem()
        let actionMenu = NSMenu(title: L("操作"))
        actionMenu.addItem(item(L("预览所选文件"), #selector(previewMenu), Shortcuts.preview, target: self))
        actionMenu.addItem(.separator())
        actionMenu.addItem(item(L("解压所选…"), #selector(extractMenu), Shortcuts.extract, target: self))
        actionMenu.addItem(item(L("全部解压…"), #selector(extractAllMenu), Shortcuts.extractAll, target: self))
        actionMenu.addItem(item(L("添加文件…"), #selector(addFilesMenu), Shortcuts.addFiles, target: self))
        actionMenu.addItem(.separator())
        actionMenu.addItem(item(L("删除"), #selector(deleteMenu), Shortcuts.delete, target: self))
        actionMenu.addItem(item(L("清理"), #selector(cleanMenu), Shortcuts.clean, target: self))
        actionMenu.addItem(item(L("重命名…"), #selector(renameMenu), Shortcuts.rename, target: self))
        actionMenu.addItem(.separator())
        actionMenu.addItem(item(L("在访达中显示压缩包"), #selector(revealMenu), Shortcuts.reveal, target: self))
        actionMenu.addItem(.separator())
        actionMenu.addItem(item(L("取消当前操作"), #selector(cancelOperationMenu), Shortcuts.cancelOperation, target: self))
        actionItem.submenu = actionMenu
        mainMenu.addItem(actionItem)

        // 窗口
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: L("窗口"))
        windowMenu.addItem(item(L("最小化"), #selector(NSWindow.performMiniaturize(_:)), Shortcuts.minimize))
        windowMenu.addItem(item(L("缩放"), #selector(NSWindow.performZoom(_:))))
        windowMenu.addItem(.separator())
        windowMenu.addItem(item(L("前置全部窗口"), #selector(NSApplication.arrangeInFront(_:)), target: NSApp))
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        // 帮助
        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: L("帮助"))
        helpMenu.addItem(item(L("快捷键速查…"), #selector(showShortcutHelp), Shortcuts.shortcutHelp, target: self))
        helpMenu.addItem(.separator())
        helpMenu.addItem(item(L("7-Zip 官网"), #selector(open7ZipWebsite), target: self))
        helpMenu.addItem(item(L("7-Zip 许可信息"), #selector(showLicense), target: self))
        helpItem.submenu = helpMenu
        mainMenu.addItem(helpItem)
        NSApp.helpMenu = helpMenu

        NSApp.mainMenu = mainMenu
        // 先填充一次「打开最近」，保证菜单结构完整（SelfTest 也据此检查）
        menuNeedsUpdate(recentMenu)
    }

    // MARK: - 菜单动作

    @objc private func showAbout() {
        let credits = NSAttributedString(
            string: L("基于官方 7-Zip %@ 命令行引擎（7zz）\n7-Zip Copyright (C) 1999-2026 Igor Pavlov\n界面交互参考 FastZip 设计", String(describing: BuildInfo.engineVersion)),
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]
        )
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "7-Zip GUI",
            .applicationVersion: BuildInfo.version,
            .credits: credits,
        ])
    }

    @objc private func showSettings() {
        NSApp.activate(ignoringOtherApps: true)
        WindowManager.shared.showSettings()
    }

    @objc private func openArchiveMenu() {
        if WindowManager.shared.activeController == nil { _ = WindowManager.shared.ensureWindow() }
        WindowManager.shared.activeController?.openPanel()
    }

    @objc private func newArchiveMenu() {
        if WindowManager.shared.activeController == nil { _ = WindowManager.shared.ensureWindow() }
        WindowManager.shared.activeController?.compressPanel()
    }

    // 主窗口专属动作只在主窗口是键盘焦点窗口（且未弹出 sheet）时执行，
    // 避免在设置 / 文件类型窗口或对话框的文本框中误触主窗口操作。
    @objc private func togglePreviewMenu() { WindowManager.shared.keyArchiveController?.togglePreviewAction() }
    @objc private func listViewMenu() { WindowManager.shared.keyArchiveController?.toggleListAction() }
    @objc private func gridViewMenu() { WindowManager.shared.keyArchiveController?.toggleGridAction() }
    @objc private func refreshMenu() { WindowManager.shared.keyArchiveController?.refreshAction() }
    @objc private func previewMenu() { WindowManager.shared.keyArchiveController?.previewSelected() }
    @objc private func extractMenu() { WindowManager.shared.keyArchiveController?.extractSelected() }
    @objc private func extractAllMenu() { WindowManager.shared.keyArchiveController?.extractAll() }
    @objc private func addFilesMenu() { WindowManager.shared.keyArchiveController?.addFilesAction() }
    @objc private func deleteMenu() { WindowManager.shared.keyArchiveController?.deleteSelectedAction() }
    @objc private func cleanMenu() { WindowManager.shared.keyArchiveController?.cleanJunkAction() }
    @objc private func renameMenu() { WindowManager.shared.keyArchiveController?.renameSelectedAction() }
    @objc private func revealMenu() { WindowManager.shared.keyArchiveController?.revealArchiveAction() }
    @objc private func sortMenuAction(_ sender: NSMenuItem) {
        WindowManager.shared.keyArchiveController?.setSort(column: sortColumn(for: sender.tag))
    }
    @objc private func toggleSortDirectionMenu() { WindowManager.shared.keyArchiveController?.toggleSortDirection() }
    @objc private func filterMenuAction(_ sender: NSMenuItem) {
        guard let filter = ArchiveFilter(rawValue: sender.tag) else { return }
        WindowManager.shared.keyArchiveController?.setFilter(filter)
    }
    @objc private func cancelOperationMenu() { OperationRunner.shared.cancelActive() }

    @objc private func openRecentMenu(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSApp.activate(ignoringOtherApps: true)
        WindowManager.shared.openArchive(at: url)
    }

    @objc private func clearRecentMenu() {
        NSDocumentController.shared.clearRecentDocuments(nil)
        WindowManager.shared.refreshWelcomeRecent()
    }

    @objc private func showShortcutHelp() {
        Dialogs.showShortcutHelp(hostWindow: NSApp.keyWindow)
    }

    // MARK: - NSMenuDelegate（打开最近动态菜单）

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === recentMenu else { return }
        menu.removeAllItems()
        let urls = NSDocumentController.shared.recentDocumentURLs.filter { ArchiveNaming.isArchiveFile($0) }
        guard !urls.isEmpty else {
            let empty = NSMenuItem(title: L("没有最近打开的压缩包"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
            return
        }
        for (i, url) in urls.prefix(9).enumerated() {
            let combo = Shortcuts.recent(i + 1)
            let mi = NSMenuItem(title: url.lastPathComponent, action: #selector(openRecentMenu(_:)), keyEquivalent: combo.key)
            mi.keyEquivalentModifierMask = combo.modifiers
            mi.target = self
            mi.representedObject = url
            mi.toolTip = url.path
            menu.addItem(mi)
        }
        menu.addItem(.separator())
        let clear = NSMenuItem(title: L("清除菜单"), action: #selector(clearRecentMenu), keyEquivalent: Shortcuts.clearRecent.key)
        clear.keyEquivalentModifierMask = Shortcuts.clearRecent.modifiers
        clear.target = self
        menu.addItem(clear)
    }

    @objc private func open7ZipWebsite() {
        if let url = URL(string: "https://www.7-zip.org/") { NSWorkspace.shared.open(url) }
    }

    @objc private func showLicense() {
        if let url = Bundle.main.resourceURL?.appendingPathComponent("License-7zip.txt"), FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.open(url)
        } else {
            Dialogs.alert(L("7-Zip 许可"), message: L("7-Zip 以 GNU LGPL 为主许可，部分代码使用 unRAR restriction 与 BSD 许可。"), style: .informational)
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let action = menuItem.action else { return true }
        let controller = WindowManager.shared.keyArchiveController
        let hasArchive = controller?.archiveURL != nil
        switch action {
        case #selector(togglePreviewMenu), #selector(listViewMenu), #selector(gridViewMenu), #selector(refreshMenu),
             #selector(previewMenu), #selector(extractMenu), #selector(extractAllMenu), #selector(addFilesMenu),
             #selector(deleteMenu), #selector(cleanMenu), #selector(renameMenu), #selector(revealMenu),
             #selector(sortMenuAction(_:)), #selector(toggleSortDirectionMenu), #selector(filterMenuAction(_:)):
            guard hasArchive, let controller else { return false }
            if action == #selector(filterMenuAction(_:)) {
                menuItem.state = controller.filter.rawValue == menuItem.tag ? .on : .off
            } else if action == #selector(sortMenuAction(_:)) {
                menuItem.state = controller.sortColumn == sortColumn(for: menuItem.tag) ? .on : .off
            }
            return true
        case #selector(openArchiveMenu), #selector(newArchiveMenu), #selector(openRecentMenu(_:)):
            // 已有 sheet / 模态面板时不再叠加打开面板或切换压缩包
            if let key = NSApp.keyWindow, key.sheetParent != nil || key.attachedSheet != nil { return false }
            return true
        case #selector(cancelOperationMenu):
            return OperationRunner.shared.isRunning
        default:
            return true
        }
    }
}
