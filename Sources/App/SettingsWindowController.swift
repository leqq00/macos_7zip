import AppKit
import CoreServices

/// 设置窗口里的一个布尔开关（表驱动：新增开关只需加一行）。
private struct ToggleSetting {
    let key: String
    let title: String
    let keyPath: WritableKeyPath<AppSettings, Bool>
}

/// 一个密码本（解压 / 压缩各一份）：统一表格展示、增删与持久化。
private final class PasswordBook {
    let title: String
    let tableTag: Int
    let table = KeyTableView()
    let field = NSSecureTextField()
    var passwords: [String] = []
    let read: () -> [String]
    let remember: (String) -> Void
    let remove: (String) -> Void

    init(title: String, tableTag: Int, read: @escaping () -> [String],
         remember: @escaping (String) -> Void, remove: @escaping (String) -> Void) {
        self.title = title
        self.tableTag = tableTag
        self.read = read
        self.remember = remember
        self.remove = remove
    }
}

/// 设置窗口：通用选项（含压缩排除规则） + 解压/压缩密码本 + 当前加密密码。
@MainActor
final class SettingsWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private let encryptPasswordField = NSSecureTextField()
    private let defaultStatusLabel = NSTextField(labelWithString: "")
    private let setDefaultButton = FocusableButton(title: L("设为默认解压工具"), target: nil, action: nil)
    private lazy var excludeEditor = ExcludeRulesEditorView(patterns: [], width: 592, height: 136)

    private let toggles: [ToggleSetting] = [
        ToggleSetting(key: "openFolderAfterExtract", title: L("解压完成后打开文件夹"), keyPath: \.openFolderAfterExtract),
        ToggleSetting(key: "deleteArchiveAfterExtract", title: L("解压完成后删除原压缩包"), keyPath: \.deleteArchiveAfterExtract),
        ToggleSetting(key: "openFolderAfterCompress", title: L("压缩完成后打开文件夹"), keyPath: \.openFolderAfterCompress),
        ToggleSetting(key: "addDateToArchiveName", title: "压缩时在包名后添加当前日期", keyPath: \.addDateToArchiveName),
        ToggleSetting(key: "autoTryPasswords", title: "打开加密压缩包时，自动尝试密码本里的密码", keyPath: \.autoTryPasswords),
        ToggleSetting(key: "autoSavePasswords", title: "自动保存输入正确的密码", keyPath: \.autoSavePasswords),
        ToggleSetting(key: "excludeJunkWhenCompressing", title: L("压缩时排除忽略文件"), keyPath: \.excludeJunkWhenCompressing),
    ]

    private let books: [PasswordBook] = [
        PasswordBook(title: L("解压密码本"), tableTag: 0,
                     read: { SettingsStore.shared.settings.decompressPasswords },
                     remember: { SettingsStore.shared.rememberDecompressPassword($0) },
                     remove: { pw in SettingsStore.shared.update { $0.decompressPasswords.removeAll { $0 == pw } } }),
        PasswordBook(title: L("压缩密码本"), tableTag: 1,
                     read: { SettingsStore.shared.settings.compressPasswords },
                     remember: { SettingsStore.shared.rememberCompressPassword($0) },
                     remove: { pw in SettingsStore.shared.update { $0.compressPasswords.removeAll { $0 == pw } } }),
    ]

    init() {
        let width: CGFloat = 660
        let height: CGFloat = 820
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                           styleMask: [.titled, .closable], backing: .buffered, defer: false)
        win.title = "设置"
        win.center()
        win.isReleasedWhenClosed = false
        super.init(window: win)
        buildUI(width: width, height: height)
        reloadFromSettings()
        // 外部（压缩对话框等）修改设置时同步界面，避免设置窗口显示陈旧状态
        settingsObserver = NotificationCenter.default.addObserver(forName: SettingsStore.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncExternalChanges() }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) }
    }

    /// 仅同步未在编辑中的控件：正在输入的文本框不被覆盖，避免打断光标与输入。
    private func syncExternalChanges() {
        guard window?.isVisible == true else { return }
        let s = settings
        for toggle in toggles {
            checkboxRefs[toggle.key]?.state = s[keyPath: toggle.keyPath] ? .on : .off
        }
        if window?.firstResponder !== threadsField, window?.firstResponder !== threadsStepper {
            threadsField.integerValue = s.compressionThreads
            threadsStepper.integerValue = s.compressionThreads
        }
        for book in books {
            let fresh = book.read()
            if fresh != book.passwords {
                book.passwords = fresh
                book.table.reloadData()
            }
        }
        if window?.firstResponder !== encryptPasswordField {
            encryptPasswordField.stringValue = s.encryptPassword
        }
        if window?.firstResponder !== excludeEditor.textView,
           CompressionExclusions.parse(excludeEditor.textView.string) != s.compressExcludePatterns {
            excludeEditor.setPatterns(s.compressExcludePatterns)
        }
    }

    private var settings: AppSettings { SettingsStore.shared.settings }

    private var checkboxRefs: [String: NSButton] = [:]
    private let threadsField = NSTextField()
    private let threadsStepper = FocusableStepper()
    private var settingsObserver: NSObjectProtocol?

    private func buildUI(width: CGFloat, height: CGFloat) {
        let content = FlippedView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        window?.contentView = content

        let generalTitle = NSTextField(labelWithString: L("通用"))
        generalTitle.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        generalTitle.frame = NSRect(x: 20, y: 16, width: 200, height: 18)
        content.addSubview(generalTitle)

        // 收集所有可交互控件，最后串成 Tab 焦点循环
        var keyLoop: [NSView] = []
        var y: CGFloat = 44
        for toggle in toggles {
            let cb = FocusableButton(checkboxWithTitle: toggle.title, target: self, action: #selector(checkboxChanged(_:)))
            cb.font = NSFont.systemFont(ofSize: 13)
            cb.sizeToFit()
            cb.frame.origin = NSPoint(x: 24, y: y)
            cb.identifier = NSUserInterfaceItemIdentifier(toggle.key)
            content.addSubview(cb)
            checkboxRefs[toggle.key] = cb
            keyLoop.append(cb)
            y += 26

            guard toggle.key == "excludeJunkWhenCompressing" else { continue }
            // 压缩排除规则紧跟在开关下方：可自定义模式，每行一条，7zz 以 -xr! 递归匹配任意层级
            let excludeHint = NSTextField(labelWithString: "排除模式（每行一个，支持 * ? 通配符，递归匹配任意层级，如 .DS_Store、node_modules、*.log）：")
            excludeHint.font = NSFont.systemFont(ofSize: 11)
            excludeHint.textColor = .secondaryLabelColor
            excludeHint.lineBreakMode = .byTruncatingTail
            excludeHint.frame = NSRect(x: 44, y: y, width: width - 68, height: 16)
            content.addSubview(excludeHint)
            y += 20

            excludeEditor.frame = NSRect(x: 44, y: y, width: width - 68, height: 136)
            excludeEditor.onTextChanged = { text in
                let patterns = CompressionExclusions.parse(text)
                if patterns != SettingsStore.shared.settings.compressExcludePatterns {
                    SettingsStore.shared.update { $0.compressExcludePatterns = patterns }
                }
            }
            content.addSubview(excludeEditor)
            keyLoop.append(excludeEditor.textView)
            y += 144

            let excludeReset = FocusableButton(title: L("恢复默认"), target: self, action: #selector(resetExcludePatterns))
            excludeReset.bezelStyle = .rounded
            excludeReset.controlSize = .small
            excludeReset.font = NSFont.systemFont(ofSize: 12)
            excludeReset.toolTip = "恢复默认排除规则"
            excludeReset.frame = NSRect(x: 44, y: y, width: 84, height: 24)
            content.addSubview(excludeReset)
            keyLoop.append(excludeReset)
            let excludeSaveHint = NSTextField(labelWithString: L("修改会自动保存"))
            excludeSaveHint.font = NSFont.systemFont(ofSize: 11)
            excludeSaveHint.textColor = .secondaryLabelColor
            excludeSaveHint.frame = NSRect(x: 138, y: y + 4, width: 200, height: 16)
            content.addSubview(excludeSaveHint)
            y += 36
        }

        let threadsLabel = NSTextField(labelWithString: "压缩时调用 CPU 线程数：")
        threadsLabel.font = NSFont.systemFont(ofSize: 13)
        threadsLabel.frame = NSRect(x: 24, y: y + 3, width: 190, height: 18)
        content.addSubview(threadsLabel)
        threadsField.font = NSFont.systemFont(ofSize: 13)
        threadsField.bezelStyle = .roundedBezel
        threadsField.alignment = .right
        threadsField.frame = NSRect(x: 218, y: y, width: 50, height: 24)
        threadsField.target = self
        threadsField.action = #selector(threadsChanged)
        content.addSubview(threadsField)
        threadsStepper.minValue = 0
        threadsStepper.maxValue = 64
        threadsStepper.increment = 1
        threadsStepper.frame = NSRect(x: 270, y: y - 1, width: 16, height: 26)
        threadsStepper.target = self
        threadsStepper.action = #selector(threadsStepperChanged)
        content.addSubview(threadsStepper)
        keyLoop.append(threadsField)
        keyLoop.append(threadsStepper)
        let threadsHint = NSTextField(labelWithString: L("0 = 自动（使用全部核心）"))
        threadsHint.font = NSFont.systemFont(ofSize: 11)
        threadsHint.textColor = .secondaryLabelColor
        threadsHint.frame = NSRect(x: 294, y: y + 4, width: 220, height: 16)
        content.addSubview(threadsHint)
        y += 34

        setDefaultButton.target = self
        setDefaultButton.action = #selector(setDefaultClicked)
        setDefaultButton.bezelStyle = .rounded
        setDefaultButton.font = NSFont.systemFont(ofSize: 12)
        setDefaultButton.keyEquivalent = Shortcuts.settingsSetDefault.key
        setDefaultButton.keyEquivalentModifierMask = Shortcuts.settingsSetDefault.modifiers
        setDefaultButton.toolTip = "将全部内置压缩格式设为默认打开方式（\(Shortcuts.settingsSetDefault.display)）"
        setDefaultButton.frame = NSRect(x: 24, y: y, width: 150, height: 26)
        content.addSubview(setDefaultButton)
        let fileTypesButton = FocusableButton(title: L("文件类型关联…"), target: self, action: #selector(showFileTypesClicked))
        fileTypesButton.bezelStyle = .rounded
        fileTypesButton.font = NSFont.systemFont(ofSize: 12)
        fileTypesButton.keyEquivalent = Shortcuts.settingsFileTypes.key
        fileTypesButton.keyEquivalentModifierMask = Shortcuts.settingsFileTypes.modifiers
        fileTypesButton.toolTip = "管理压缩包后缀与默认打开方式（\(Shortcuts.settingsFileTypes.display)）"
        fileTypesButton.frame = NSRect(x: 182, y: y, width: 132, height: 26)
        content.addSubview(fileTypesButton)
        keyLoop.append(setDefaultButton)
        keyLoop.append(fileTypesButton)
        defaultStatusLabel.font = NSFont.systemFont(ofSize: 11)
        defaultStatusLabel.textColor = .secondaryLabelColor
        defaultStatusLabel.lineBreakMode = .byTruncatingTail
        defaultStatusLabel.frame = NSRect(x: 324, y: y + 5, width: width - 344, height: 16)
        content.addSubview(defaultStatusLabel)
        y += 38

        let sep1 = NSBox(frame: NSRect(x: 20, y: y, width: width - 40, height: 1))
        sep1.boxType = .separator
        content.addSubview(sep1)
        y += 12

        let bookTitle = NSTextField(labelWithString: L("密码本"))
        bookTitle.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        bookTitle.frame = NSRect(x: 20, y: y, width: 200, height: 18)
        content.addSubview(bookTitle)
        y += 26

        func buildBook(_ book: PasswordBook, x: CGFloat) {
            let label = NSTextField(labelWithString: book.title)
            label.font = NSFont.systemFont(ofSize: 12, weight: .medium)
            label.frame = NSRect(x: x, y: y, width: 200, height: 16)
            content.addSubview(label)

            let table = book.table
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("password"))
            col.width = 280
            table.addTableColumn(col)
            table.headerView = nil
            table.rowHeight = 22
            table.usesAlternatingRowBackgroundColors = true
            table.dataSource = self
            table.delegate = self
            table.tag = book.tableTag
            table.allowsMultipleSelection = false
            table.onDeleteKey = { [weak self] in self?.deleteSelectedPassword(in: book) }
            let scroll = NSScrollView(frame: NSRect(x: x, y: y + 22, width: 292, height: 130))
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            scroll.borderType = .bezelBorder
            scroll.documentView = table
            content.addSubview(scroll)
            keyLoop.append(table)

            let field = book.field
            field.font = NSFont.systemFont(ofSize: 13)
            field.bezelStyle = .roundedBezel
            field.placeholderString = L("输入新密码")
            field.frame = NSRect(x: x, y: y + 160, width: 180, height: 24)
            field.tag = book.tableTag
            field.target = self
            field.action = #selector(addPasswordFromField(_:))
            field.toolTip = "输入密码后按回车添加（↩）"
            content.addSubview(field)
            keyLoop.append(field)

            let add = FocusableButton(title: L("添加"), target: self, action: #selector(addPassword(_:)))
            add.bezelStyle = .rounded
            add.controlSize = .small
            add.font = NSFont.systemFont(ofSize: 12)
            add.toolTip = "添加密码（↩）"
            add.frame = NSRect(x: x + 186, y: y + 157, width: 50, height: 26)
            add.tag = book.tableTag
            content.addSubview(add)
            keyLoop.append(add)

            let del = FocusableButton(title: L("删除"), target: self, action: #selector(deletePassword(_:)))
            del.bezelStyle = .rounded
            del.controlSize = .small
            del.font = NSFont.systemFont(ofSize: 12)
            del.toolTip = "删除选中密码（表格聚焦时按 ⌫ 或 ⌘⌫）"
            del.frame = NSRect(x: x + 240, y: y + 157, width: 52, height: 26)
            del.tag = book.tableTag
            content.addSubview(del)
            keyLoop.append(del)
        }

        for (index, book) in books.enumerated() {
            buildBook(book, x: index == 0 ? 20 : 340)
        }
        y += 196

        let sep2 = NSBox(frame: NSRect(x: 20, y: y, width: width - 40, height: 1))
        sep2.boxType = .separator
        content.addSubview(sep2)
        y += 14

        let encTitle = NSTextField(labelWithString: L("当前加密密码"))
        encTitle.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        encTitle.frame = NSRect(x: 20, y: y, width: 200, height: 18)
        content.addSubview(encTitle)
        y += 28

        let encLabel = NSTextField(labelWithString: L("密码："))
        encLabel.font = NSFont.systemFont(ofSize: 13)
        encLabel.frame = NSRect(x: 24, y: y + 3, width: 50, height: 18)
        content.addSubview(encLabel)
        encryptPasswordField.font = NSFont.systemFont(ofSize: 13)
        encryptPasswordField.bezelStyle = .roundedBezel
        encryptPasswordField.placeholderString = "「加密压缩」右键菜单使用的密码"
        encryptPasswordField.frame = NSRect(x: 76, y: y, width: 240, height: 24)
        encryptPasswordField.target = self
        encryptPasswordField.action = #selector(encryptPasswordChanged)
        content.addSubview(encryptPasswordField)
        keyLoop.append(encryptPasswordField)
        let encHint = NSTextField(labelWithString: "修改后按回车或失去焦点即保存")
        encHint.font = NSFont.systemFont(ofSize: 11)
        encHint.textColor = .secondaryLabelColor
        encHint.frame = NSRect(x: 326, y: y + 4, width: 240, height: 16)
        content.addSubview(encHint)

        let done = FocusableButton(title: L("完成"), target: self, action: #selector(doneClicked))
        done.bezelStyle = .rounded
        // 设置窗口里回车用于提交输入框（密码本添加 / 线程数 / 当前密码），完成改为 Esc 或 ⌘W
        done.keyEquivalent = "\u{1b}"
        done.toolTip = "完成并关闭（Esc 或 ⌘W）"
        done.frame = NSRect(x: width - 106, y: height - 44, width: 86, height: 28)
        content.addSubview(done)
        keyLoop.append(done)

        if let window {
            KeyLoop.connect(keyLoop, in: window, initial: checkboxRefs["openFolderAfterExtract"])
        }
    }

    private func reloadFromSettings() {
        let s = settings
        for toggle in toggles {
            checkboxRefs[toggle.key]?.state = s[keyPath: toggle.keyPath] ? .on : .off
        }
        excludeEditor.textView.string = s.compressExcludePatterns.joined(separator: "\n")
        threadsField.integerValue = s.compressionThreads
        threadsStepper.integerValue = s.compressionThreads
        for book in books {
            book.passwords = book.read()
            book.table.reloadData()
        }
        encryptPasswordField.stringValue = s.encryptPassword
    }

    @objc private func checkboxChanged(_ sender: NSButton) {
        guard let key = sender.identifier?.rawValue,
              let toggle = toggles.first(where: { $0.key == key }) else { return }
        let on = sender.state == .on
        SettingsStore.shared.update { $0[keyPath: toggle.keyPath] = on }
    }

    @objc private func resetExcludePatterns() {
        // setPatterns 会触发 onTextChanged，由它规范化并保存
        excludeEditor.setPatterns(CompressionExclusions.defaults)
    }

    override func showWindow(_ sender: Any?) {
        reloadFromSettings()
        super.showWindow(sender)
        // 打开设置窗口时焦点落在第一个开关，Tab 可遍历全部控件
        if let first = checkboxRefs["openFolderAfterExtract"] {
            window?.makeFirstResponder(first)
        }
    }

    @objc private func threadsStepperChanged() {
        threadsField.integerValue = threadsStepper.integerValue
        saveThreads()
    }

    @objc private func threadsChanged() {
        threadsStepper.integerValue = max(0, min(64, threadsField.integerValue))
        saveThreads()
    }

    private func saveThreads() {
        let n = max(0, min(64, threadsField.integerValue))
        threadsField.integerValue = n
        SettingsStore.shared.update { $0.compressionThreads = n }
    }

    @objc private func encryptPasswordChanged() {
        let pw = encryptPasswordField.stringValue
        SettingsStore.shared.update { $0.encryptPassword = pw }
        if !pw.isEmpty { SettingsStore.shared.rememberCompressPassword(pw) }
    }

    private func book(for sender: NSButton) -> PasswordBook? {
        books.first { $0.tableTag == sender.tag }
    }

    @objc private func addPassword(_ sender: NSButton) {
        guard let book = book(for: sender) else { return }
        addPassword(to: book)
    }

    /// 密码本输入框按回车直接添加。
    @objc private func addPasswordFromField(_ sender: NSTextField) {
        guard let book = books.first(where: { $0.tableTag == sender.tag }) else { return }
        addPassword(to: book)
    }

    private func addPassword(to book: PasswordBook) {
        guard !book.field.stringValue.isEmpty else { return }
        book.remember(book.field.stringValue)
        book.passwords = book.read()
        book.table.reloadData()
        book.field.stringValue = ""
    }

    @objc private func deletePassword(_ sender: NSButton) {
        guard let book = book(for: sender) else { return }
        deleteSelectedPassword(in: book)
    }

    /// 删除密码本表格当前选中的密码（删除按钮或表格聚焦时按 Delete / ⌘⌫）。
    private func deleteSelectedPassword(in book: PasswordBook) {
        let row = book.table.selectedRow
        guard row >= 0, row < book.passwords.count else { return }
        book.remove(book.passwords[row])
        book.passwords = book.read()
        book.table.reloadData()
    }

    @objc private func showFileTypesClicked() {
        WindowManager.shared.showFileTypes()
    }

    /// 一键把全部内置压缩包类型设为默认打开方式；与「文件类型关联…」共用同一套关联逻辑与配置。
    @objc private func setDefaultClicked() {
        guard setDefaultButton.isEnabled else { return }
        setDefaultButton.isEnabled = false
        defaultStatusLabel.stringValue = "正在设置默认打开方式…"
        Task { @MainActor in
            let settings = SettingsStore.shared.settings
            var prev = settings.previousFileTypeHandlers
            var succeeded = 0
            var failed: [String] = []
            var processed = Set<String>()
            var newAssociations: [FileTypeAssociation] = []
            for (index, (ext, _)) in FileTypeCatalog.builtin.enumerated() {
                defaultStatusLabel.stringValue = "正在设置默认打开方式（\(index + 1)/\(FileTypeCatalog.builtin.count)）…"
                guard let uti = FileTypeCatalog.contentType(for: ext)?.identifier else { continue }
                if processed.contains(uti) {
                    // 共享同一 UTI 的后缀（如 zst/tzst、xz/txz）沿用同一关联结果
                    let enabled = FileTypeAssociationManager.currentHandler(for: ext) == FileTypeAssociationManager.bundleID
                    newAssociations.append(FileTypeAssociation(ext: ext, enabled: enabled))
                    continue
                }
                processed.insert(uti)
                let current = FileTypeAssociationManager.currentHandler(for: ext)
                if current == FileTypeAssociationManager.bundleID {
                    succeeded += 1
                    newAssociations.append(FileTypeAssociation(ext: ext, enabled: true))
                    continue
                }
                if await FileTypeAssociationManager.associate(ext: ext) {
                    if let current, !current.isEmpty { prev[uti] = current }
                    succeeded += 1
                    newAssociations.append(FileTypeAssociation(ext: ext, enabled: true))
                } else {
                    failed.append(ext)
                    newAssociations.append(FileTypeAssociation(ext: ext, enabled: false))
                }
            }
            // 保留用户已添加的自定义后缀配置
            for item in settings.fileTypeAssociations where !FileTypeCatalog.isBuiltin(item.ext) {
                if !newAssociations.contains(where: { $0.ext == item.ext }) { newAssociations.append(item) }
            }
            SettingsStore.shared.update { s in
                s.fileTypeAssociations = newAssociations
                s.previousFileTypeHandlers = prev
            }
            FileTypeAssociationManager.syncArchiveExtensions()
            setDefaultButton.isEnabled = true
            if failed.isEmpty {
                defaultStatusLabel.stringValue = "已设为 \(succeeded) 种压缩格式的默认打开方式"
            } else {
                defaultStatusLabel.stringValue = "已设置 \(succeeded) 种，\(failed.count) 种失败（可在「文件类型关联…」中查看）"
            }
        }
    }

    @objc private func doneClicked() {
        threadsChanged()
        encryptPasswordChanged()
        window?.close()
    }

    // MARK: - NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        books.first(where: { $0.table === tableView })?.passwords.count ?? 0
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let list = books.first(where: { $0.table === tableView })?.passwords, row < list.count else { return nil }
        let cell = LabelCellFactory.makeCell(in: tableView, identifier: "PasswordCell")
        // 密码本只显示掩码，避免旁人从屏幕上直接看到明文密码
        cell.textField?.stringValue = "••••••••"
        return cell
    }
}
