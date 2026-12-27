import AppKit

// Outline
extension ArchiveWindowController {
    // MARK: - NSOutlineViewDataSource / Delegate

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if let d = item as? DisplayNode { return d.children.count }
        return displayRoots.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if let d = item as? DisplayNode { return d.children[index] }
        return displayRoots[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let d = item as? DisplayNode else { return false }
        return !d.children.isEmpty
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat { 26 }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let d = item as? DisplayNode, let colID = tableColumn?.identifier.rawValue else { return nil }
        let node = d.node
        if colID == "name" {
            let id = NSUserInterfaceItemIdentifier("NameCell")
            let cell: NameCellView
            if let reused = outlineView.makeView(withIdentifier: id, owner: nil) as? NameCellView {
                cell = reused
            } else {
                cell = NameCellView(frame: .zero)
                cell.identifier = id
            }
            cell.configure(node: node)
            return cell
        }
        let cell = LabelCellFactory.makeCell(in: outlineView, identifier: "TextCell")
        switch colID {
        case "size":
            cell.textField?.stringValue = node.isDirectory ? "--" : formatBytes(node.size)
            cell.textField?.alignment = .right
        case "date":
            cell.textField?.stringValue = formatDate(node.modified)
            cell.textField?.alignment = .left
        case "kind":
            cell.textField?.stringValue = node.kind
            cell.textField?.alignment = .left
        default:
            break
        }
        cell.textField?.textColor = node.isJunk ? .secondaryLabelColor : .labelColor
        return cell
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        // 网格视图下列表是隐藏的，其选择变化不应覆盖当前网格选择的状态栏与预览
        guard viewMode == .list else { return }
        updateStatus()
        let nodes = selectedNodes()
        updatePreview(for: nodes.first(where: { !$0.isDirectory }) ?? nodes.first)
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        if let d = notification.userInfo?["NSObject"] as? DisplayNode {
            expandedPaths.insert(d.node.path)
        }
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        if let d = notification.userInfo?["NSObject"] as? DisplayNode {
            expandedPaths.remove(d.node.path)
        }
    }

    func outlineView(_ outlineView: NSOutlineView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard let sd = outlineView.sortDescriptors.first, let key = sd.key else { return }
        applySort(column: key, ascending: sd.ascending)
    }

    @objc func outlineDoubleClicked() {
        let row = outlineView.clickedRow
        guard row >= 0, let d = outlineView.item(atRow: row) as? DisplayNode else { return }
        if d.node.isDirectory {
            if outlineView.isItemExpanded(d) { outlineView.collapseItem(d) } else { outlineView.expandItem(d) }
        }
    }
}
