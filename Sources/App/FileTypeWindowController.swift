import AppKit
import CoreServices
import UniformTypeIdentifiers

/// 「文件类型关联」窗口：勾选/添加后缀并应用到系统默认打开方式。
@MainActor
final class FileTypeWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private struct Row {
        var ext: String
        var enabled: Bool
        var custom: Bool
        var uti: String?
        /// 预计算「当前默认打开方式」显示名，避免表格滚动重绘时每行重复查询 LaunchServices。
        var handlerName: String
    }

    private let tableView = KeyTableView()
    private let addField = NSTextField()
    private let statusLabel = NSTextField(labelWithString: "")
    private let applyButton = FocusableButton(title: L("应用关联"), target: nil, action: nil)
    private let deleteButton = FocusableButton(title: "删除自定义", target: nil, action: nil)
    private var actionButtons: [NSButton] = []
    private var rows: [Row] = []
    private var isApplying = false
    private var hasLoaded = false
    /// 有尚未点击「应用关联」的修改
    private var dirty = false

    init() {
        let width: CGFloat = 640
        let height: CGFloat = 560
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                           styleMask: [.titled, .closable], backing: .buffered, defer: false)
        win.title = L("文件类型关联")
        win.center()
        win.isReleasedWhenClosed = false
        super.init(window: win)
        buildUI(width: width, height: height)
        reloadRows()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func showWindow(_ sender: Any?) {
        // 只在首次显示时从系统读取现状；窗口已可见/再次打开时保留用户尚未应用的修改
        if !hasLoaded {
            hasLoaded = true
            reloadRows()
        }
        super.showWindow(sender)
        // 焦点落在类型表格：↑↓ 选择行，空格切换勾选
        window?.makeFirstResponder(tableView)
    }

    // MARK: - 数据

    private func reloadRows() {
        let settings = SettingsStore.shared.settings
        var customOrder: [String] = []
        for item in settings.fileTypeAssociations {
            guard let ext = FileTypeCatalog.normalizeExtension(item.ext) else { continue }
            if !FileTypeCatalog.isBuiltin(ext) && !customOrder.contains(ext) { customOrder.append(ext) }
        }
        // 勾选状态以系统当前默认打开方式为准（外部修改过默认应用时也能显示真实状态）；自定义后缀列表来自设置
        var list: [Row] = []
        func makeRow(ext: String, custom: Bool) -> Row {
            let uti = FileTypeCatalog.contentType(for: ext)?.identifier
            let enabled = uti.flatMap { FileTypeAssociationManager.defaultHandler(forUTI: $0) } == FileTypeAssociationManager.bundleID
            let name = uti.map { FileTypeAssociationManager.handlerName(forUTI: $0) } ?? "未知"
            return Row(ext: ext, enabled: enabled, custom: custom, uti: uti, handlerName: name)
        }
        for (ext, _) in FileTypeCatalog.builtin { list.append(makeRow(ext: ext, custom: false)) }
        for ext in customOrder { list.append(makeRow(ext: ext, custom: true)) }
        syncSharedUTIStates(&list)
        rows = list
        dirty = false
        tableView.reloadData()
        updateDeleteButton()
        if !isApplying {
            statusLabel.stringValue = "勾选要关联的类型后点击「应用关联」生效"
        }
    }

    /// 共享同一 UTI 的后缀（如 zst/tzst、tbz/tbz2）在系统里是同一个关联，勾选状态保持一致。
    private func syncSharedUTIStates(_ list: inout [Row]) {
        var stateByUTI: [String: Bool] = [:]
        for i in list.indices {
            guard let uti = list[i].uti else { continue }
            if let state = stateByUTI[uti] {
                list[i].enabled = state
            } else {
                stateByUTI[uti] = list[i].enabled
            }
        }
    }

    // MARK: - UI

    private func buildUI(width: CGFloat, height: CGFloat) {
        let content = FlippedView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        window?.contentView = content

        let title = NSTextField(labelWithString: L("文件类型关联"))
        title.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        title.frame = NSRect(x: 20, y: 16, width: 300, height: 20)
        content.addSubview(title)

        let hint = NSTextField(labelWithString: "勾选希望由 7-Zip GUI 默认打开的类型（后缀），点击「应用关联」生效；取消勾选会尝试恢复为原来的默认应用。")
        hint.font = NSFont.systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor
        hint.lineBreakMode = .byTruncatingTail
        hint.frame = NSRect(x: 20, y: 40, width: width - 40, height: 16)
        content.addSubview(hint)

        var keyLoop: [NSView] = []
        let tableWidth = width - 40
        let scroll = NSScrollView(frame: NSRect(x: 20, y: 68, width: tableWidth, height: 310))
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        tableView.frame = NSRect(x: 0, y: 0, width: tableWidth, height: 310)
        let columns: [(id: String, title: String, width: CGFloat)] = [
            ("check", L("关联"), 44), ("ext", L("后缀"), 76), ("title", L("类型"), 216), ("current", L("当前默认打开方式"), 220),
        ]
        for c in columns {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(c.id))
            col.title = c.title
            col.width = c.width
            col.minWidth = 40
            tableView.addTableColumn(col)
        }
        tableView.rowHeight = 24
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = false
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableView.dataSource = self
        tableView.delegate = self
        // 表格键盘操作：空格 / 回车切换当前行勾选，Delete / ⌘⌫ 删除自定义，⌘A 全选勾选
        tableView.onSpaceKey = { [weak self] in self?.toggleSelectedRow() }
        tableView.onReturnKey = { [weak self] in self?.toggleSelectedRow() }
        tableView.onDeleteKey = { [weak self] in self?.deleteCustomClicked() }
        tableView.onSelectAllKey = { [weak self] in self?.selectAllClicked() }
        scroll.documentView = tableView
        content.addSubview(scroll)
        keyLoop.append(tableView)

        func smallButton(_ title: String, x: CGFloat, width: CGFloat, y: CGFloat, action: Selector) -> NSButton {
            let b = FocusableButton(title: title, target: self, action: action)
            b.bezelStyle = .rounded
            b.controlSize = .small
            b.font = NSFont.systemFont(ofSize: 12)
            b.frame = NSRect(x: x, y: y, width: width, height: 24)
            content.addSubview(b)
            keyLoop.append(b)
            return b
        }

        let selectAll = smallButton(L("全选"), x: 20, width: 64, y: 388, action: #selector(selectAllClicked))
        selectAll.keyEquivalent = Shortcuts.fileTypesSelectAll.key
        selectAll.keyEquivalentModifierMask = Shortcuts.fileTypesSelectAll.modifiers
        selectAll.toolTip = "全选（\(Shortcuts.fileTypesSelectAll.display)）"
        actionButtons.append(selectAll)

        let selectNone = smallButton("全不选", x: 90, width: 64, y: 388, action: #selector(selectNoneClicked))
        selectNone.keyEquivalent = Shortcuts.fileTypesSelectNone.key
        selectNone.keyEquivalentModifierMask = Shortcuts.fileTypesSelectNone.modifiers
        selectNone.toolTip = "全不选（\(Shortcuts.fileTypesSelectNone.display)）"
        actionButtons.append(selectNone)

        let selectBuiltin = smallButton("全选内置", x: 160, width: 80, y: 388, action: #selector(resetDefaultClicked))
        selectBuiltin.keyEquivalent = Shortcuts.fileTypesSelectBuiltin.key
        selectBuiltin.keyEquivalentModifierMask = Shortcuts.fileTypesSelectBuiltin.modifiers
        selectBuiltin.toolTip = "全选内置类型（\(Shortcuts.fileTypesSelectBuiltin.display)）"
        actionButtons.append(selectBuiltin)

        deleteButton.bezelStyle = .rounded
        deleteButton.controlSize = .small
        deleteButton.font = NSFont.systemFont(ofSize: 12)
        deleteButton.keyEquivalent = Shortcuts.fileTypesDeleteCustom.key
        deleteButton.keyEquivalentModifierMask = Shortcuts.fileTypesDeleteCustom.modifiers
        deleteButton.toolTip = "删除选中自定义后缀（\(Shortcuts.fileTypesDeleteCustom.display)）"
        deleteButton.frame = NSRect(x: width - 20 - 96, y: 388, width: 96, height: 24)
        deleteButton.target = self
        deleteButton.action = #selector(deleteCustomClicked)
        deleteButton.isEnabled = false
        content.addSubview(deleteButton)
        keyLoop.append(deleteButton)

        let addLabel = NSTextField(labelWithString: "添加自定义后缀：")
        addLabel.font = NSFont.systemFont(ofSize: 12)
        addLabel.frame = NSRect(x: 20, y: 428, width: 118, height: 18)
        content.addSubview(addLabel)
        addField.font = NSFont.systemFont(ofSize: 12)
        addField.bezelStyle = .roundedBezel
        addField.placeholderString = "如 cbz、001"
        addField.frame = NSRect(x: 140, y: 424, width: 150, height: 24)
        addField.target = self
        addField.action = #selector(addCustomClicked)
        addField.toolTip = "输入单一后缀后按回车添加（↩）"
        content.addSubview(addField)
        keyLoop.append(addField)
        let addButton = smallButton(L("添加"), x: 296, width: 56, y: 424, action: #selector(addCustomClicked))
        addButton.toolTip = "添加自定义后缀（↩）"
        actionButtons.append(addButton)
        let addHint = NSTextField(labelWithString: "单一后缀，无需点号（不支持 tar.gz）")
        addHint.font = NSFont.systemFont(ofSize: 11)
        addHint.textColor = .secondaryLabelColor
        addHint.lineBreakMode = .byTruncatingTail
        addHint.frame = NSRect(x: 362, y: 429, width: width - 382, height: 16)
        content.addSubview(addHint)

        let sep = NSBox(frame: NSRect(x: 20, y: 460, width: width - 40, height: 1))
        sep.boxType = .separator
        content.addSubview(sep)

        statusLabel.font = NSFont.systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 2
        statusLabel.frame = NSRect(x: 20, y: 472, width: width - 40, height: 32)
        content.addSubview(statusLabel)

        applyButton.bezelStyle = .rounded
        applyButton.font = NSFont.systemFont(ofSize: 13)
        applyButton.keyEquivalent = Shortcuts.fileTypesApply.key
        applyButton.keyEquivalentModifierMask = Shortcuts.fileTypesApply.modifiers
        applyButton.toolTip = "应用关联（\(Shortcuts.fileTypesApply.display)）"
        applyButton.frame = NSRect(x: width - 20 - 86 - 10 - 100, y: 514, width: 100, height: 28)
        applyButton.target = self
        applyButton.action = #selector(applyClicked)
        content.addSubview(applyButton)
        keyLoop.append(applyButton)

        let done = FocusableButton(title: L("完成"), target: self, action: #selector(doneClicked))
        done.bezelStyle = .rounded
        done.keyEquivalent = "\u{1b}"
        done.toolTip = "完成并关闭（Esc）"
        done.font = NSFont.systemFont(ofSize: 13)
        done.frame = NSRect(x: width - 20 - 86, y: 514, width: 86, height: 28)
        content.addSubview(done)
        keyLoop.append(done)

        if let window {
            KeyLoop.connect(keyLoop, in: window, initial: tableView)
        }
    }

    // MARK: - 操作

    @objc private func selectAllClicked() {
        guard !isApplying else { return }
        for i in rows.indices { rows[i].enabled = true }
        dirty = true
        tableView.reloadData()
        statusLabel.stringValue = "已全部勾选，点击「应用关联」生效"
    }

    @objc private func selectNoneClicked() {
        guard !isApplying else { return }
        for i in rows.indices { rows[i].enabled = false }
        dirty = true
        tableView.reloadData()
        statusLabel.stringValue = "已全部取消勾选，点击「应用关联」生效"
    }

    @objc private func resetDefaultClicked() {
        guard !isApplying else { return }
        for i in rows.indices where !rows[i].custom { rows[i].enabled = true }
        dirty = true
        tableView.reloadData()
        statusLabel.stringValue = "已勾选全部内置类型（自定义后缀保持不变），点击「应用关联」生效"
    }

    @objc private func addCustomClicked() {
        guard !isApplying else { return }
        guard let ext = FileTypeCatalog.normalizeExtension(addField.stringValue) else {
            Dialogs.alert("后缀无效", message: "请输入单一后缀（如 cbz、001），不能包含空格、点号或路径分隔符；不支持 tar.gz 这类复合后缀。", style: .warning, window: window)
            return
        }
        if let idx = rows.firstIndex(where: { $0.ext == ext }) {
            addField.stringValue = ""
            rows[idx].enabled = true
            dirty = true
            syncSharedUTIStates(&rows)
            tableView.reloadData()
            tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
            tableView.scrollRowToVisible(idx)
            statusLabel.stringValue = "后缀 .\(ext) 已在列表中并已勾选，点击「应用关联」生效"
            return
        }
        if FileTypeCatalog.isKnownNonArchiveType(ext) {
            let proceed = Dialogs.confirm("后缀「.\(ext)」不是压缩包类型",
                                          message: "「.\(ext)」是系统已注册的普通文件/应用类型，把它作为压缩包关联可能改变这类文件的双击打开方式。仍要添加吗？",
                                          okTitle: "仍要添加", destructive: true)
            guard proceed else { return }
        }
        addField.stringValue = ""
        let uti = FileTypeCatalog.contentType(for: ext)?.identifier
        let name = uti.map { FileTypeAssociationManager.handlerName(forUTI: $0) } ?? "未知"
        rows.append(Row(ext: ext, enabled: true, custom: true, uti: uti, handlerName: name))
        dirty = true
        syncSharedUTIStates(&rows)
        tableView.reloadData()
        let idx = rows.count - 1
        tableView.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
        tableView.scrollRowToVisible(idx)
        statusLabel.stringValue = "已添加自定义后缀 .\(ext)，点击「应用关联」生效"
    }

    @objc private func deleteCustomClicked() {
        guard !isApplying else { return }
        let row = tableView.selectedRow
        guard row >= 0, row < rows.count, rows[row].custom else { return }
        let ext = rows[row].ext
        let isCurrentDefault = FileTypeAssociationManager.currentHandler(for: ext) == FileTypeAssociationManager.bundleID
        let message: String
        if isCurrentDefault {
            message = "「.\(ext)」当前仍由 7-Zip GUI 作为系统默认打开方式。删除后它会从本应用的压缩包类型列表和识别范围中移除，但系统默认打开方式不会自动改变；如需更改，请在访达「显示简介 → 打开方式」中手动选择其他应用。"
        } else {
            message = "将从本应用的压缩包类型列表和识别范围中移除「.\(ext)」，是否继续？"
        }
        guard Dialogs.confirm("删除自定义后缀？", message: message, okTitle: L("删除"), destructive: true) else { return }
        rows.remove(at: row)
        dirty = true
        tableView.reloadData()
        updateDeleteButton()
        statusLabel.stringValue = "已移除自定义后缀 .\(ext)，点击「应用关联」保存"
    }

    @objc private func doneClicked() {
        if dirty {
            guard Dialogs.confirm("有未应用的修改", message: "修改需要点击「应用关联」才会生效。是否放弃这些修改并关闭窗口？", okTitle: "放弃并关闭", destructive: true) else { return }
            reloadRows()
        }
        window?.close()
    }

    /// 应用关联期间禁用全部可交互控件（包括表格复选框），避免出现可点击但无反应的控件。
    private func setApplying(_ applying: Bool) {
        isApplying = applying
        for button in actionButtons { button.isEnabled = !applying }
        addField.isEnabled = !applying
        applyButton.isEnabled = !applying
        tableView.reloadData()
        updateDeleteButton()
    }

    @objc private func applyClicked() {
        guard !isApplying else { return }
        setApplying(true)
        statusLabel.stringValue = "正在应用关联…"
        let snapshot = rows
        Task { @MainActor in
            let settings = SettingsStore.shared.settings
            var prev = settings.previousFileTypeHandlers
            var associated = 0, disassociated = 0, unchanged = 0
            var failedAssociate: [String] = []
            var failedDisassociate: [String] = []
            var processed = Set<String>()
            var finalRows = snapshot
            for (index, row) in snapshot.enumerated() {
                statusLabel.stringValue = "正在应用关联（\(index + 1)/\(snapshot.count)）…"
                guard let uti = row.uti else { continue }
                if processed.contains(uti) { continue }
                processed.insert(uti)
                let current = FileTypeAssociationManager.currentHandler(for: row.ext)
                let isSelf = current == FileTypeAssociationManager.bundleID
                if row.enabled {
                    if isSelf { unchanged += 1; continue }
                    if await FileTypeAssociationManager.associate(ext: row.ext) {
                        // 关联成功后才记录旧 handler，失败时不留下无效记录
                        if let current, !current.isEmpty, current != FileTypeAssociationManager.bundleID {
                            prev[uti] = current
                        }
                        associated += 1
                    } else {
                        failedAssociate.append(row.ext)
                        for j in finalRows.indices where finalRows[j].uti == uti {
                            finalRows[j].enabled = isSelf
                        }
                    }
                } else {
                    if !isSelf { unchanged += 1; continue }
                    if await FileTypeAssociationManager.disassociate(ext: row.ext, previousHandler: prev[uti]) {
                        disassociated += 1
                        prev.removeValue(forKey: uti)
                    } else {
                        failedDisassociate.append(row.ext)
                        for j in finalRows.indices where finalRows[j].uti == uti {
                            finalRows[j].enabled = true
                        }
                    }
                }
            }
            // 应用完成后一次性刷新「当前默认打开方式」列（而不是每次重绘都查询系统）
            for i in finalRows.indices {
                if let uti = finalRows[i].uti {
                    finalRows[i].handlerName = FileTypeAssociationManager.handlerName(forUTI: uti)
                    let nowEnabled = FileTypeAssociationManager.defaultHandler(forUTI: uti) == FileTypeAssociationManager.bundleID
                    finalRows[i].enabled = nowEnabled
                }
            }
            rows = finalRows
            let associations = finalRows.map { FileTypeAssociation(ext: $0.ext, enabled: $0.enabled) }
            SettingsStore.shared.update { s in
                s.fileTypeAssociations = associations
                s.previousFileTypeHandlers = prev
            }
            FileTypeAssociationManager.syncArchiveExtensions()
            dirty = false
            setApplying(false)
            var parts: [String] = []
            if associated > 0 { parts.append("已关联 \(associated) 种") }
            if disassociated > 0 { parts.append("已取消关联 \(disassociated) 种") }
            if unchanged > 0 { parts.append("无需变更 \(unchanged) 种") }
            if !failedAssociate.isEmpty { parts.append("关联失败：\(failedAssociate.map { "." + $0 }.joined(separator: "、"))") }
            if !failedDisassociate.isEmpty { parts.append("无法取消（系统不允许清除默认关联或没有其他可用应用，可在访达「显示简介 → 打开方式」中手动更改；自定义后缀也可直接删除）：\(failedDisassociate.map { "." + $0 }.joined(separator: "、"))") }
            statusLabel.stringValue = parts.isEmpty ? "没有可应用的类型" : parts.joined(separator: "；")
        }
    }

    private func updateDeleteButton() {
        let row = tableView.selectedRow
        deleteButton.isEnabled = !isApplying && row >= 0 && row < rows.count && rows[row].custom
    }

    // MARK: - NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < rows.count, let col = tableColumn else { return nil }
        switch col.identifier.rawValue {
        case "check":
            let id = NSUserInterfaceItemIdentifier("FTCheckCell")
            let cell: NSTableCellView
            let button: NSButton
            if let reused = tableView.makeView(withIdentifier: id, owner: nil) as? NSTableCellView,
               let b = reused.subviews.compactMap({ $0 as? NSButton }).first {
                cell = reused
                button = b
            } else {
                cell = NSTableCellView(frame: .zero)
                cell.identifier = id
                button = NSButton(checkboxWithTitle: "", target: self, action: #selector(checkboxClicked(_:)))
                button.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(button)
                NSLayoutConstraint.activate([
                    button.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
                    button.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                ])
            }
            button.tag = row
            button.state = rows[row].enabled ? .on : .off
            button.isEnabled = !isApplying
            button.setAccessibilityLabel("关联 .\(rows[row].ext)")
            return cell
        case "ext":
            let cell = labelCell(tableView, id: "FTExtCell")
            cell.textField?.stringValue = "." + rows[row].ext
            cell.textField?.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
            return cell
        case "title":
            let cell = labelCell(tableView, id: "FTTitleCell")
            let title = FileTypeCatalog.title(for: rows[row].ext)
            cell.textField?.stringValue = rows[row].custom ? "\(title)（自定义）" : title
            cell.textField?.font = NSFont.systemFont(ofSize: 12)
            return cell
        case "current":
            let cell = labelCell(tableView, id: "FTCurrentCell")
            cell.textField?.stringValue = rows[row].handlerName
            cell.textField?.font = NSFont.systemFont(ofSize: 12)
            cell.textField?.textColor = .secondaryLabelColor
            return cell
        default:
            return nil
        }
    }

    private func labelCell(_ tableView: NSTableView, id: String) -> NSTableCellView {
        let cell = LabelCellFactory.makeCell(in: tableView, identifier: id, lineBreakMode: .byTruncatingTail)
        cell.textField?.textColor = .labelColor
        return cell
    }

    @objc private func checkboxClicked(_ sender: NSButton) {
        guard !isApplying else { return }
        setRowEnabled(row: sender.tag, on: sender.state == .on)
    }

    /// 表格聚焦时空格 / 回车切换当前行的勾选状态。
    private func toggleSelectedRow() {
        guard !isApplying else { return }
        let row = tableView.selectedRow
        guard row >= 0, row < rows.count else { return }
        setRowEnabled(row: row, on: !rows[row].enabled)
    }

    private func setRowEnabled(row: Int, on: Bool) {
        guard !isApplying, row >= 0, row < rows.count else { return }
        rows[row].enabled = on
        dirty = true
        if let uti = rows[row].uti {
            for i in rows.indices where i != row && rows[i].uti == uti {
                rows[i].enabled = on
            }
        }
        tableView.reloadData()
        if row < tableView.numberOfRows {
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        updateDeleteButton()
        statusLabel.stringValue = "有未应用的修改，点击「应用关联」生效"
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateDeleteButton()
    }
}
