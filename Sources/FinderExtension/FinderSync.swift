import Cocoa
import FinderSync

/// 访达右键菜单扩展：对应 FastZip 的「右键解压缩菜单」。
/// 菜单点击后通过 sevenzip:// URL scheme 把动作与选中路径交给主应用执行。
/// 动作名、回调 URL 与归档判定均复用 Shared 中的 FinderProtocol / ArchiveNaming，避免与主应用协议漂移。
final class FinderSync: FIFinderSync {
    private final class Payload: NSObject {
        let url: URL
        init(url: URL) {
            self.url = url
        }
    }

    override init() {
        super.init()
        // 监控整个磁盘，使右键菜单在所有访达目录中可用
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
    }

    private func addItem(_ menu: NSMenu, title: String, action: FinderProtocol.Action, paths: [String], symbol: String) {
        guard let url = FinderProtocol.url(for: action, paths: paths) else { return }
        let item = NSMenuItem(title: title, action: #selector(menuAction(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = Payload(url: url)
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            item.image = image
        }
        menu.addItem(item)
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let controller = FIFinderSyncController.default()
        let items: [URL]
        switch menuKind {
        case .contextualMenuForItems:
            items = controller.selectedItemURLs() ?? []
        case .contextualMenuForContainer:
            items = controller.targetedURL().map { [$0] } ?? []
        case .contextualMenuForSidebar:
            return nil
        case .toolbarItemMenu:
            items = controller.selectedItemURLs() ?? []
        @unknown default:
            return nil
        }
        guard !items.isEmpty else { return nil }
        let paths = items.map(\.path)
        let hasArchive = items.contains { ArchiveNaming.isArchiveFile($0) }
        let menu = NSMenu(title: "")

        if hasArchive {
            addItem(menu, title: L("解压到单独文件夹"), action: .extractSeparate, paths: paths, symbol: "folder")
            addItem(menu, title: L("解压到当前文件夹"), action: .extractHere, paths: paths, symbol: "folder.fill")
            addItem(menu, title: L("解压到当前文件夹并删除原压缩包"), action: .extractHereDelete, paths: paths, symbol: "trash")
            addItem(menu, title: L("解压到单独文件夹并删除原压缩包"), action: .extractSeparateDelete, paths: paths, symbol: "trash.fill")
            menu.addItem(.separator())
        }

        addItem(menu, title: L("秒速打包为“归档.7z”"), action: .quick7z, paths: paths, symbol: "bolt")
        addItem(menu, title: L("秒速打包为“归档.zip”"), action: .quickZip, paths: paths, symbol: "bolt")
        addItem(menu, title: L("秒速打包到单独的 7Z"), action: .quick7zSeparate, paths: paths, symbol: "bolt.fill")
        addItem(menu, title: L("秒速打包到单独的 zip"), action: .quickZipSeparate, paths: paths, symbol: "bolt.fill")
        menu.addItem(.separator())

        addItem(menu, title: L("压缩为“归档.7z”"), action: .compress7z, paths: paths, symbol: "archivebox")
        addItem(menu, title: L("压缩为“归档.zip”"), action: .compressZip, paths: paths, symbol: "archivebox")
        addItem(menu, title: L("压缩到单独的 7Z"), action: .compress7zSeparate, paths: paths, symbol: "archivebox.fill")
        addItem(menu, title: L("压缩到单独的 zip"), action: .compressZipSeparate, paths: paths, symbol: "archivebox.fill")
        menu.addItem(.separator())

        addItem(menu, title: L("加密压缩为“归档.7z”"), action: .encrypt7z, paths: paths, symbol: "lock")
        addItem(menu, title: L("加密压缩为“归档.zip”"), action: .encryptZip, paths: paths, symbol: "lock")
        addItem(menu, title: L("加密压缩到单独的 7Z"), action: .encrypt7zSeparate, paths: paths, symbol: "lock.fill")
        addItem(menu, title: L("加密压缩到单独的 zip"), action: .encryptZipSeparate, paths: paths, symbol: "lock.fill")
        menu.addItem(.separator())

        addItem(menu, title: L("自定义压缩…"), action: .customCompress, paths: paths, symbol: "slider.horizontal.3")
        addItem(menu, title: L("设置加密密码…"), action: .setPassword, paths: paths, symbol: "key")

        if hasArchive {
            menu.addItem(.separator())
            addItem(menu, title: L("用 7-Zip GUI 打开"), action: .open, paths: paths, symbol: "app")
        }
        return menu
    }

    @objc private func menuAction(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? Payload else { return }
        NSWorkspace.shared.open(payload.url)
    }
}
