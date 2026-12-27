import Cocoa
import QuickLookUI
import UniformTypeIdentifiers

/// 快速查看（空格预览）扩展：展示压缩包内容列表。
final class PreviewViewController: NSViewController, QLPreviewingController, NSTableViewDataSource, NSTableViewDelegate {
    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let summaryLabel = NSTextField(labelWithString: "")
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private let messageLabel = NSTextField(wrappingLabelWithString: "")

    private var entries: [ArchiveNode] = []
    /// 预览请求序号：连续切换文件时丢弃过期的异步结果
    private var previewGeneration = 0

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 820, height: 600))
        root.wantsLayer = true
        view = root

        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(iconView)

        nameLabel.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(nameLabel)

        summaryLabel.font = NSFont.systemFont(ofSize: 12)
        summaryLabel.textColor = .secondaryLabelColor
        summaryLabel.lineBreakMode = .byTruncatingTail
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(summaryLabel)

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(separator)

        let nameCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameCol.title = "名称"
        nameCol.width = 360
        nameCol.minWidth = 160
        nameCol.resizingMask = [.autoresizingMask, .userResizingMask]
        let sizeCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("size"))
        sizeCol.title = "大小"
        sizeCol.width = 90
        sizeCol.minWidth = 60
        let dateCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("date"))
        dateCol.title = "修改日期"
        dateCol.width = 140
        dateCol.minWidth = 100
        let kindCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("kind"))
        kindCol.title = "种类"
        kindCol.width = 120
        kindCol.minWidth = 70
        tableView.addTableColumn(nameCol)
        tableView.addTableColumn(sizeCol)
        tableView.addTableColumn(dateCol)
        tableView.addTableColumn(kindCol)
        tableView.rowHeight = 22
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.gridStyleMask = []
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.headerView = NSTableHeaderView()
        tableView.dataSource = self
        tableView.delegate = self
        tableView.style = .plain

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(scrollView)

        messageLabel.font = NSFont.systemFont(ofSize: 13)
        messageLabel.textColor = .secondaryLabelColor
        messageLabel.alignment = .center
        messageLabel.isHidden = true
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(messageLabel)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            iconView.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            iconView.widthAnchor.constraint(equalToConstant: 40),
            iconView.heightAnchor.constraint(equalToConstant: 40),

            nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -16),
            nameLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),

            summaryLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            summaryLabel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -16),
            summaryLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 3),

            separator.topAnchor.constraint(equalTo: root.topAnchor, constant: 63),
            separator.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1),

            scrollView.topAnchor.constraint(equalTo: separator.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            messageLabel.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            messageLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 480),
        ])
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        let originalName = url.lastPathComponent
        previewGeneration &+= 1
        let generation = previewGeneration
        // 扩展沙盒禁止执行内嵌 7zz，改用系统 libarchive 在进程内直接解析原文件
        runInBackground({ try LibArchiveLister.list(archive: url) }) { [weak self] result in
            guard let self, self.previewGeneration == generation else {
                handler(nil)
                return
            }
            switch result {
            case .success(let info):
                self.show(info: info, displayName: originalName)
                handler(nil)
            case .failure(SevenZipError.passwordRequired):
                self.showMessage("此压缩包已加密，无法在快速查看中预览。\n请在 7-Zip GUI 中打开并输入密码。", name: originalName)
                handler(nil)
            case .failure(let error):
                self.showMessage("无法预览此压缩包：\(error.localizedDescription)", name: originalName)
                handler(nil)
            }
        }
    }

    private func show(info: ArchiveInfo, displayName: String) {
        let ext = (displayName as NSString).pathExtension.lowercased()
        iconView.image = fileIcon(forExtension: ext)
        nameLabel.stringValue = displayName
        var summary = "压缩包大小：\(formatBytes(info.physicalSize))，共 \(info.fileCount) 个文件，\(info.folderCount) 个文件夹"
        if info.junkCount > 0 { summary += "，包括 \(info.junkCount) 个系统隐藏文件" }
        summary += "（\(info.format)）"
        summaryLabel.stringValue = summary
        entries = info.allNodes.filter { !$0.isSynthetic }
        messageLabel.isHidden = true
        scrollView.isHidden = false
        tableView.reloadData()
    }

    private func showMessage(_ message: String, name: String) {
        let ext = (name as NSString).pathExtension.lowercased()
        iconView.image = fileIcon(forExtension: ext)
        nameLabel.stringValue = name
        summaryLabel.stringValue = ""
        messageLabel.stringValue = message
        messageLabel.isHidden = false
        scrollView.isHidden = true
    }

    // MARK: - NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < entries.count, let colID = tableColumn?.identifier.rawValue else { return nil }
        let node = entries[row]
        let id = NSUserInterfaceItemIdentifier("Cell-\(colID)")
        let cell: NSTableCellView
        if let reused = tableView.makeView(withIdentifier: id, owner: nil) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView(frame: .zero)
            cell.identifier = id
            let tf = NSTextField(labelWithString: "")
            tf.translatesAutoresizingMaskIntoConstraints = false
            tf.lineBreakMode = .byTruncatingMiddle
            tf.font = NSFont.systemFont(ofSize: 12)
            cell.addSubview(tf)
            cell.textField = tf
            NSLayoutConstraint.activate([
                tf.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
        }
        switch colID {
        case "name":
            let depth = max(0, node.path.split(separator: "/").count - 1)
            cell.textField?.stringValue = String(repeating: "    ", count: depth) + node.name
            cell.textField?.alignment = .left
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
}
