import AppKit
import CoreServices

/// 设置窗口里的一个布尔开关（表驱动：新增开关只需加一行）。
private struct ToggleSetting {
    let key: String
    let title: String
    let keyPath: WritableKeyPath<AppSettings, Bool>
}

/// 一个密码本（解压 / 压缩各一份）：统一表格展示、增删与持久化。
@MainActor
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
        ToggleSetting(key: "addDateToArchiveName", title: L("压缩时在包名后添加当前日期"), keyPath: \.addDateToArchiveName),
        ToggleSetting(key: "autoTryPasswords", title: L("打开加密压缩包时，自动尝试密码本里的密码"), keyPath: \.autoTryPasswords),
        ToggleSetting(key: "autoSavePasswords", title: L("自动保存输入正确的密码"), keyPath: \.autoSavePasswords),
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
        win.title = L("设置")
        win.center()
        win.isReleasedWhenClosed = false
        super.init(window: win)
        buildUI(width: width, height: height)
        reloadFromSettings()
        // 外部（压缩对话框等）修改设置时同步界面，避免设置窗口显示陈旧状态
        NotificationCenter.default.addObserver(self, selector: #selector(settingsDidChange(_:)),
                                               name: SettingsStore.didChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// selector 观察者由 NotificationCenter 在主线程投递，dealloc 时自动注销（无需在 nonisolated deinit 中访问）。
    @objc private func settingsDidChange(_ notification: Notification) {
        syncExternalChanges()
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

    private func buildUI(width: CGFloat, height: CGFloat) {
        let content = FlippedView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        window?.contentView = content

        let mainStack = NSStackView()
        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 10
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(mainStack)

        var keyLoop: [NSView] = []
        func sectionTitle(_ text: String) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
            return label
        }
        func hint(_ text: String, size: CGFloat = 11) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.font = NSFont.systemFont(ofSize: size)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            return label
        }
        func hStack(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
            let row = NSStackView(views: views)
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = spacing
            return row
        }
        func separator() -> NSBox {
            let box = NSBox()
            box.boxType = .separator
            box.translatesAutoresizingMaskIntoConstraints = false
            return box
        }

        mainStack.addArrangedSubview(sectionTitle(L("通用")))

        // 通用开关（表驱动：新增开关只需在 toggles 中加一行）；排除规则紧跟在排除开关下方
        for toggle in toggles {
            let cb = FocusableButton(checkboxWithTitle: toggle.title, target: self, action: #selector(checkboxChanged(_:)))
            cb.font = NSFont.systemFont(ofSize: 13)
            cb.identifier = NSUserInterfaceItemIdentifier(toggle.key)
            checkboxRefs[toggle.key] = cb
            keyLoop.append(cb)

            guard toggle.key == "excludeJunkWhenCompressing" else {
                mainStack.addArrangedSubview(cb)
                continue
            }
            let excludeHint = hint(L("排除模式（每行一个，支持 * ? 通配符，递归匹配任意层级，如 .DS_Store、node_modules、*.log）："))
            excludeEditor.frame = NSRect(x: 0, y: 0, width: 592, height: 136)
            excludeEditor.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                excludeEditor.widthAnchor.constraint(equalToConstant: 592),
                excludeEditor.heightAnchor.constraint(equalToConstant: 136),
                excludeHint.widthAnchor.constraint(equalToConstant: 592),
            ])
            excludeEditor.onTextChanged = { text in
                let patterns = CompressionExclusions.parse(text)
                if patterns != SettingsStore.shared.settings.compressExcludePatterns {
                    SettingsStore.shared.update { $0.compressExcludePatterns = patterns }
                }
            }
            keyLoop.append(excludeEditor.textView)

            let excludeReset = FocusableButton(title: L("恢复默认"), target: self, action: #selector(resetExcludePatterns))
            excludeReset.bezelStyle = .rounded
            excludeReset.controlSize = .small
            excludeReset.font = NSFont.systemFont(ofSize: 12)
            excludeReset.toolTip = L("恢复默认排除规则")
            keyLoop.append(excludeReset)
            let resetRow = hStack([excludeReset, hint(L("修改会自动保存"))], spacing: 10)

            let group = NSStackView(views: [cb, excludeHint, excludeEditor, resetRow])
            group.orientation = .vertical
            group.alignment = .leading
            group.spacing = 6
            mainStack.addArrangedSubview(group)
        }

        let threadsLabel = NSTextField(labelWithString: L("压缩时调用 CPU 线程数："))
        threadsLabel.font = NSFont.systemFont(ofSize: 13)
        threadsField.font = NSFont.systemFont(ofSize: 13)
        threadsField.bezelStyle = .roundedBezel
        threadsField.alignment = .right
        threadsField.target = self
        threadsField.action = #selector(threadsChanged)
        threadsField.widthAnchor.constraint(equalToConstant: 50).isActive = true
        threadsStepper.minValue = 0
        threadsStepper.maxValue = 64
        threadsStepper.increment = 1
        threadsStepper.target = self
        threadsStepper.action = #selector(threadsStepperChanged)
        keyLoop.append(threadsField)
        keyLoop.append(threadsStepper)
        let threadsRow = hStack([threadsLabel, threadsField, threadsStepper, hint(L("0 = 自动（使用全部核心）"))], spacing: 6)
        mainStack.addArrangedSubview(threadsRow)

        setDefaultButton.target = self
        setDefaultButton.action = #selector(setDefaultClicked)
        setDefaultButton.bezelStyle = .rounded
        setDefaultButton.font = NSFont.systemFont(ofSize: 12)
        setDefaultButton.keyEquivalent = Shortcuts.settingsSetDefault.key
        setDefaultButton.keyEquivalentModifierMask = Shortcuts.settingsSetDefault.modifiers
        setDefaultButton.toolTip = L("将全部内置压缩格式设为默认打开方式（%@）", String(describing: Shortcuts.settingsSetDefault.display))
        let fileTypesButton = FocusableButton(title: L("文件类型关联…"), target: self, action: #selector(showFileTypesClicked))
        fileTypesButton.bezelStyle = .rounded
        fileTypesButton.font = NSFont.systemFont(ofSize: 12)
        fileTypesButton.keyEquivalent = Shortcuts.settingsFileTypes.key
        fileTypesButton.keyEquivalentModifierMask = Shortcuts.settingsFileTypes.modifiers
        fileTypesButton.toolTip = L("管理压缩包后缀与默认打开方式（%@）", String(describing: Shortcuts.settingsFileTypes.display))
        keyLoop.append(setDefaultButton)
        keyLoop.append(fileTypesButton)
        defaultStatusLabel.font = NSFont.systemFont(ofSize: 11)
        defaultStatusLabel.textColor = .secondaryLabelColor
        defaultStatusLabel.lineBreakMode = .byTruncatingTail
        defaultStatusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        defaultStatusLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true
        let defaultsRow = hStack([setDefaultButton, fileTypesButton, defaultStatusLabel], spacing: 8)
        mainStack.addArrangedSubview(defaultsRow)

        let sep1 = separator()
        mainStack.addArrangedSubview(sep1)
        sep1.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true

        mainStack.addArrangedSubview(sectionTitle(L("密码本")))

        func buildBook(_ book: PasswordBook) -> NSStackView {
            let label = NSTextField(labelWithString: book.title)
            label.font = NSFont.systemFont(ofSize: 12, weight: .medium)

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
            table.frame = NSRect(x: 0, y: 0, width: 292, height: 130)
            let scroll = NSScrollView()
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            scroll.borderType = .bezelBorder
            scroll.documentView = table
            scroll.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                scroll.widthAnchor.constraint(equalToConstant: 292),
                scroll.heightAnchor.constraint(equalToConstant: 130),
            ])
            keyLoop.append(table)

            let field = book.field
            field.font = NSFont.systemFont(ofSize: 13)
            field.bezelStyle = .roundedBezel
            field.placeholderString = L("输入新密码")
            field.tag = book.tableTag
            field.target = self
            field.action = #selector(addPasswordFromField(_:))
            field.toolTip = L("输入密码后按回车添加（↩）")
            field.widthAnchor.constraint(equalToConstant: 180).isActive = true
            keyLoop.append(field)

            let add = FocusableButton(title: L("添加"), target: self, action: #selector(addPassword(_:)))
            add.bezelStyle = .rounded
            add.controlSize = .small
            add.font = NSFont.systemFont(ofSize: 12)
            add.toolTip = L("添加密码（↩）")
            add.tag = book.tableTag
            keyLoop.append(add)

            let del = FocusableButton(title: L("删除"), target: self, action: #selector(deletePassword(_:)))
            del.bezelStyle = .rounded
            del.controlSize = .small
            del.font = NSFont.systemFont(ofSize: 12)
            del.toolTip = L("删除选中密码（表格聚焦时按 ⌫ 或 ⌘⌫）")
            del.tag = book.tableTag
            keyLoop.append(del)

            let fieldRow = hStack([field, add, del], spacing: 6)
            let stack = NSStackView(views: [label, scroll, fieldRow])
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 6
            return stack
        }
        let booksRow = hStack(books.map { buildBook($0) }, spacing: 24)
        booksRow.alignment = .top
        mainStack.addArrangedSubview(booksRow)

        let sep2 = separator()
        mainStack.addArrangedSubview(sep2)
        sep2.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true

        mainStack.addArrangedSubview(sectionTitle(L("当前加密密码")))
        let encLabel = NSTextField(labelWithString: L("密码："))
        encLabel.font = NSFont.systemFont(ofSize: 13)
        encryptPasswordField.font = NSFont.systemFont(ofSize: 13)
        encryptPasswordField.bezelStyle = .roundedBezel
        encryptPasswordField.placeholderString = L("「加密压缩」右键菜单使用的密码")
        encryptPasswordField.target = self
        encryptPasswordField.action = #selector(encryptPasswordChanged)
        encryptPasswordField.widthAnchor.constraint(equalToConstant: 240).isActive = true
        keyLoop.append(encryptPasswordField)
        let encRow = hStack([encLabel, encryptPasswordField, hint(L("修改后按回车或失去焦点即保存"))], spacing: 8)
        mainStack.addArrangedSubview(encRow)

        let done = FocusableButton(title: L("完成"), target: self, action: #selector(doneClicked))
        done.bezelStyle = .rounded
        // 设置窗口里回车用于提交输入框（密码本添加 / 线程数 / 当前密码），完成改为 Esc 或 ⌘W
        done.keyEquivalent = "\u{1b}"
        done.toolTip = L("完成并关闭（Esc 或 ⌘W）")
        done.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(done)
        keyLoop.append(done)

        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            mainStack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            mainStack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            mainStack.bottomAnchor.constraint(lessThanOrEqualTo: done.topAnchor, constant: -12),
            done.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            done.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
        ])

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
        defaultStatusLabel.stringValue = L("正在设置默认打开方式…")
        Task { @MainActor in
            let settings = SettingsStore.shared.settings
            var prev = settings.previousFileTypeHandlers
            var succeeded = 0
            var failed: [String] = []
            var processed = Set<String>()
            var newAssociations: [FileTypeAssociation] = []
            for (index, (ext, _)) in FileTypeCatalog.builtin.enumerated() {
                defaultStatusLabel.stringValue = L("正在设置默认打开方式（%@/%@）…", String(describing: index + 1), String(describing: FileTypeCatalog.builtin.count))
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
                defaultStatusLabel.stringValue = L("已设为 %@ 种压缩格式的默认打开方式", String(describing: succeeded))
            } else {
                defaultStatusLabel.stringValue = L("已设置 %@ 种，%@ 种失败（可在「文件类型关联…」中查看）", String(describing: succeeded), String(describing: failed.count))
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
