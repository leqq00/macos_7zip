import AppKit

// Menu
extension ArchiveWindowController {
    // MARK: - 右键菜单

    func contextItem(_ title: String, _ action: Selector, _ shortcut: KeyCombo? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: shortcut?.key ?? "")
        if let shortcut { item.keyEquivalentModifierMask = shortcut.modifiers }
        item.target = self
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let nodes = selectedNodes()
        if !nodes.isEmpty {
            menu.addItem(contextItem(L("解压所选…"), #selector(extractSelectedAction), Shortcuts.extract))
            if nodes.count == 1, let n = nodes.first, !n.isDirectory {
                menu.addItem(contextItem(L("预览"), #selector(previewSelectedAction), Shortcuts.preview))
            }
            menu.addItem(.separator())
            menu.addItem(contextItem(L("删除"), #selector(deleteSelectedAction), Shortcuts.delete))
            if nodes.count == 1 {
                menu.addItem(contextItem(L("重命名…"), #selector(renameSelectedAction), Shortcuts.rename))
            }
            menu.addItem(.separator())
        }
        menu.addItem(contextItem(L("全部解压…"), #selector(extractAllAction), Shortcuts.extractAll))
        menu.addItem(contextItem(L("在访达中显示压缩包"), #selector(revealArchiveAction), Shortcuts.reveal))
    }
}
