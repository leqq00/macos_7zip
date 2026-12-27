import AppKit

// MARK: - 压缩对话框

struct CompressDialogResult {
    var archiveURL: URL
    var options: CompressionOptions
    var deleteOriginals: Bool
    var openFolder: Bool
}

@MainActor
final class CompressSheetController: NSObject {
    let window: NSWindow
    let sources: [URL]
    var result: CompressDialogResult?

    private let formatPopup = FocusablePopUpButton()
    private let nameField = NSTextField()
    private let dirLabel = NSTextField(labelWithString: "")
    private let levelPopup = FocusablePopUpButton()
    private let levelSlider = FocusableSlider()
    private let levelValueLabel = NSTextField(labelWithString: "")
    private let threadsField = NSTextField()
    private let threadsStepper = FocusableStepper()
    private let volumePopup = FocusablePopUpButton()
    private let volumeCustomField = NSTextField()
    private let passwordField = NSSecureTextField()
    private let confirmField = NSSecureTextField()
    private let encryptNamesCheckbox = FocusableButton(checkboxWithTitle: L("加密文件名（仅适用于 7z）"), target: nil, action: nil)
    private let encryptHint = NSTextField(labelWithString: "")
    private let solidCheckbox = FocusableButton(checkboxWithTitle: L("固实压缩（仅适用于 7z）"), target: nil, action: nil)
    private let excludeCheckbox = FocusableButton(checkboxWithTitle: L("压缩时排除忽略文件"), target: nil, action: nil)
    private let excludeEditButton = FocusableButton(title: L("自定义…"), target: nil, action: nil)
    private let excludeRulesLabel = NSTextField(labelWithString: "")
    private let deleteCheckbox = FocusableButton(checkboxWithTitle: L("压缩完成后删除原文件"), target: nil, action: nil)
    private let openCheckbox = FocusableButton(checkboxWithTitle: L("压缩完成后打开文件夹"), target: nil, action: nil)
    private var saveDir: URL
    private var settings: AppSettings

    private let volumeTitles = [L("不分卷"), "1 MB", "10 MB", "100 MB", "650 MB", "700 MB", L("自定义…")]
    private let volumeValues = ["", "1m", "10m", "100m", "650m", "700m", ""]
    private let presetLevels = [0, 1, 3, 5, 7, 9]

    init(sources: [URL], settings: AppSettings, suggestedName: String? = nil, suggestedDir: URL? = nil) {
        self.sources = sources
        self.settings = settings
        let firstDir = sources.first?.deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser
        saveDir = suggestedDir ?? firstDir

        let width: CGFloat = 620
        let height: CGFloat = 600
        let built = SheetBuilder.makeWindow(title: L("压缩"), width: width, height: height)
        window = built.window
        super.init()
        let content = built.content

        let header = NSTextField(labelWithString: L("压缩"))
        header.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        let summary = NSTextField(labelWithString: L("将 %@ 个项目压缩为压缩包", String(describing: sources.count)))
        summary.font = NSFont.systemFont(ofSize: 12)
        summary.textColor = .secondaryLabelColor
        let titleStack = NSStackView(views: [header, summary])
        titleStack.orientation = .vertical
        titleStack.alignment = .leading
        titleStack.spacing = 4

        func formLabel(_ text: String) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.font = NSFont.systemFont(ofSize: 13)
            label.alignment = .right
            return label
        }
        func hStack(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
            let stack = NSStackView(views: views)
            stack.orientation = .horizontal
            stack.alignment = .centerY
            stack.spacing = spacing
            return stack
        }
        func hintLabel(_ text: String) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.font = NSFont.systemFont(ofSize: 11)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            return label
        }

        // 压缩格式
        formatPopup.addItems(withTitles: ArchiveFormat.allCases.map(\.title))
        formatPopup.font = NSFont.systemFont(ofSize: 13)
        formatPopup.target = self
        formatPopup.action = #selector(formatChanged)
        formatPopup.widthAnchor.constraint(equalToConstant: 160).isActive = true

        // 压缩包名称
        nameField.font = NSFont.systemFont(ofSize: 13)
        nameField.bezelStyle = .roundedBezel
        nameField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        nameField.widthAnchor.constraint(greaterThanOrEqualToConstant: 320).isActive = true

        // 保存位置
        dirLabel.font = NSFont.systemFont(ofSize: 12)
        dirLabel.textColor = .secondaryLabelColor
        dirLabel.lineBreakMode = .byTruncatingMiddle
        dirLabel.stringValue = saveDir.path
        dirLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let browse = FocusableButton(title: L("选择…"), target: self, action: #selector(browseClicked))
        browse.bezelStyle = .rounded
        browse.controlSize = .small
        browse.font = NSFont.systemFont(ofSize: 12)
        browse.toolTip = L("选择压缩包保存位置")
        browse.setContentHuggingPriority(.required, for: .horizontal)

        // 压缩等级
        levelPopup.addItems(withTitles: CompressionOptions.levelTitles.map { $0.1 } + [L("自定义")])
        levelPopup.font = NSFont.systemFont(ofSize: 12)
        levelPopup.target = self
        levelPopup.action = #selector(levelPopupChanged)
        levelPopup.widthAnchor.constraint(equalToConstant: 120).isActive = true
        levelSlider.minValue = 0
        levelSlider.maxValue = 9
        levelSlider.numberOfTickMarks = 10
        levelSlider.allowsTickMarkValuesOnly = true
        levelSlider.isContinuous = true
        levelSlider.controlSize = .small
        levelSlider.target = self
        levelSlider.action = #selector(levelSliderChanged)
        levelSlider.widthAnchor.constraint(equalToConstant: 190).isActive = true
        levelValueLabel.font = NSFont.systemFont(ofSize: 12)
        levelValueLabel.textColor = .secondaryLabelColor

        // 线程数
        threadsField.font = NSFont.systemFont(ofSize: 13)
        threadsField.bezelStyle = .roundedBezel
        threadsField.alignment = .right
        threadsField.widthAnchor.constraint(equalToConstant: 50).isActive = true
        threadsStepper.minValue = 0
        threadsStepper.maxValue = 64
        threadsStepper.increment = 1
        threadsStepper.valueWraps = false
        threadsStepper.target = self
        threadsStepper.action = #selector(threadsStepperChanged)

        // 分卷大小
        volumePopup.addItems(withTitles: volumeTitles)
        volumePopup.font = NSFont.systemFont(ofSize: 12)
        volumePopup.target = self
        volumePopup.action = #selector(volumeChanged)
        volumePopup.widthAnchor.constraint(equalToConstant: 130).isActive = true
        volumeCustomField.font = NSFont.systemFont(ofSize: 13)
        volumeCustomField.bezelStyle = .roundedBezel
        volumeCustomField.placeholderString = L("如 100m、1g（b/k/m/g）")
        volumeCustomField.isHidden = true
        volumeCustomField.widthAnchor.constraint(equalToConstant: 180).isActive = true

        // 加密
        passwordField.font = NSFont.systemFont(ofSize: 13)
        passwordField.bezelStyle = .roundedBezel
        passwordField.placeholderString = L("留空表示不加密")
        passwordField.widthAnchor.constraint(equalToConstant: 170).isActive = true
        confirmField.font = NSFont.systemFont(ofSize: 13)
        confirmField.bezelStyle = .roundedBezel
        confirmField.widthAnchor.constraint(equalToConstant: 170).isActive = true
        let confirmLabel = NSTextField(labelWithString: L("确认密码："))
        confirmLabel.font = NSFont.systemFont(ofSize: 12)
        encryptNamesCheckbox.font = NSFont.systemFont(ofSize: 12)
        encryptHint.font = NSFont.systemFont(ofSize: 11)
        encryptHint.textColor = .secondaryLabelColor

        solidCheckbox.font = NSFont.systemFont(ofSize: 13)
        excludeCheckbox.font = NSFont.systemFont(ofSize: 13)
        excludeEditButton.bezelStyle = .rounded
        excludeEditButton.controlSize = .small
        excludeEditButton.font = NSFont.systemFont(ofSize: 12)
        excludeEditButton.target = self
        excludeEditButton.action = #selector(editExcludeRules)
        excludeEditButton.toolTip = L("编辑自定义排除规则（每行一个模式，递归生效）")
        excludeRulesLabel.font = NSFont.systemFont(ofSize: 11)
        excludeRulesLabel.textColor = .secondaryLabelColor
        deleteCheckbox.font = NSFont.systemFont(ofSize: 13)
        openCheckbox.font = NSFont.systemFont(ofSize: 13)

        let grid = NSGridView(views: [
            [formLabel(L("压缩格式：")), formatPopup],
            [formLabel(L("压缩包名称：")), nameField],
            [formLabel(L("保存位置：")), hStack([dirLabel, browse])],
            [formLabel(L("压缩等级：")), hStack([levelPopup, levelSlider, levelValueLabel])],
            [formLabel(L("CPU 线程数：")), hStack([threadsField, threadsStepper, hintLabel(L("0 = 自动（使用全部核心）"))])],
            [formLabel(L("分卷大小：")), hStack([volumePopup, volumeCustomField])],
            [formLabel(L("加密密码：")), hStack([passwordField, confirmLabel, confirmField])],
            [formLabel(""), hStack([encryptNamesCheckbox, encryptHint])],
            [formLabel(""), solidCheckbox],
            [formLabel(""), hStack([excludeCheckbox, excludeEditButton, excludeRulesLabel])],
            [formLabel(""), deleteCheckbox],
            [formLabel(""), openCheckbox],
        ])
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.rowSpacing = 9
        grid.columnSpacing = 10
        grid.rowAlignment = .firstBaseline
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 0).width = 100
        grid.rowAlignment = .firstBaseline

        let main = NSStackView(views: [titleStack, grid])
        main.orientation = .vertical
        main.alignment = .leading
        main.spacing = 14
        main.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(main)

        let buttons = SheetBuilder.addAutoLayoutActionButtons(to: content, okTitle: L("压缩"),
                                                              target: self, cancelAction: #selector(cancelClicked),
                                                              okAction: #selector(okClicked))
        NSLayoutConstraint.activate([
            main.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            main.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            main.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            main.bottomAnchor.constraint(lessThanOrEqualTo: buttons.ok.topAnchor, constant: -14),
            grid.widthAnchor.constraint(equalTo: main.widthAnchor),
        ])

        // 初始化默认值
        var options = settings.defaultCompressionOptions()
        options.format = settings.defaultCompressionFormat
        // 不预填上次的密码：避免用户未察觉就沿用旧密码加密新归档；密码框始终从空开始
        formatPopup.selectItem(at: ArchiveFormat.allCases.firstIndex(of: options.format) ?? 0)
        threadsField.integerValue = max(0, options.threads)
        threadsStepper.integerValue = max(0, options.threads)
        passwordField.stringValue = ""
        confirmField.stringValue = ""
        encryptNamesCheckbox.state = options.encryptNames ? .on : .off
        solidCheckbox.state = options.solid ? .on : .off
        excludeCheckbox.state = options.excludeJunk ? .on : .off
        syncExcludeRulesUI()
        deleteCheckbox.state = .off
        openCheckbox.state = settings.openFolderAfterCompress ? .on : .off
        levelSlider.integerValue = options.level
        syncLevelUI(level: options.level)

        // 分卷默认值
        if let idx = volumeValues.firstIndex(of: options.volumeSize) {
            volumePopup.selectItem(at: idx)
        } else if !options.volumeSize.isEmpty {
            volumePopup.selectItem(at: volumeTitles.count - 1)
            volumeCustomField.stringValue = options.volumeSize
        }
        volumeChanged()

        // 默认文件名
        if let suggestedName {
            nameField.stringValue = suggestedName
        } else {
            let ext = options.format.fileExtension
            var base: String
            if sources.count == 1 {
                // 与 Finder 快速压缩保持一致：a.txt → a.7z（去掉原扩展名）
                base = ArchiveNaming.baseName(for: sources[0])
                if base.isEmpty { base = sources[0].lastPathComponent }
            } else {
                base = L("归档")
            }
            if settings.addDateToArchiveName {
                let df = DateFormatter()
                df.locale = Locale(identifier: "en_US_POSIX")
                df.dateFormat = "yyyyMMdd"
                base += "_" + df.string(from: Date())
            }
            nameField.stringValue = "\(base).\(ext)"
        }
        applyFormatUI()

        // 全部控件可 Tab 聚焦，顺序与界面从上到下一致；空格 / 方向键操作，回车压缩，Esc 取消
        KeyLoop.connect([formatPopup, nameField, browse, levelPopup, levelSlider, threadsField, threadsStepper,
                         volumePopup, volumeCustomField, passwordField, confirmField, encryptNamesCheckbox,
                         solidCheckbox, excludeCheckbox, excludeEditButton, deleteCheckbox, openCheckbox,
                         buttons.cancel, buttons.ok],
                        in: window, initial: nameField)
    }

    private func syncLevelUI(level: Int) {
        let clamped = max(0, min(9, level))
        levelSlider.integerValue = clamped
        if let idx = presetLevels.firstIndex(of: clamped) {
            levelPopup.selectItem(at: idx)
        } else {
            levelPopup.selectItem(at: presetLevels.count)
        }
        levelValueLabel.stringValue = L("等级 %@", String(describing: clamped))
    }

    private func applyFormatUI() {
        let format = ArchiveFormat.allCases[max(0, formatPopup.indexOfSelectedItem)]
        let enc = format.supportsEncryption
        passwordField.isEnabled = enc
        confirmField.isEnabled = enc
        encryptNamesCheckbox.isEnabled = format == .sevenZip
        if format == .sevenZip {
            encryptHint.stringValue = L("加密文件名可隐藏包内文件列表")
        } else if format == .zip {
            encryptHint.stringValue = L("ZIP 使用 AES-256 加密")
        } else {
            encryptHint.stringValue = L("该格式不支持加密")
        }
        solidCheckbox.isEnabled = format.supportsSolid
        let volumesAllowed = format == .sevenZip || format == .zip || format == .tar
        volumePopup.isEnabled = volumesAllowed
        volumeCustomField.isEnabled = volumesAllowed
        volumeCustomField.isHidden = !(volumesAllowed && volumePopup.indexOfSelectedItem == volumeTitles.count - 1)
    }

    @objc private func formatChanged() {
        let format = ArchiveFormat.allCases[max(0, formatPopup.indexOfSelectedItem)]
        var name = nameField.stringValue
        let base = ArchiveNaming.replacingArchiveExtension(in: name, with: format.fileExtension)
        // 若用户清空了扩展名，补上
        if (base as NSString).pathExtension.isEmpty { name = base + "." + format.fileExtension } else { name = base }
        nameField.stringValue = name
        applyFormatUI()
    }

    @objc private func levelPopupChanged() {
        let idx = levelPopup.indexOfSelectedItem
        if idx < presetLevels.count {
            let level = presetLevels[idx]
            levelSlider.integerValue = level
            levelValueLabel.stringValue = L("等级 %@", String(describing: level))
        } else {
            levelSlider.integerValue = levelSlider.integerValue
            levelValueLabel.stringValue = L("等级 %@", String(describing: levelSlider.integerValue))
        }
    }

    @objc private func levelSliderChanged() {
        let level = levelSlider.integerValue
        if let idx = presetLevels.firstIndex(of: level) {
            levelPopup.selectItem(at: idx)
        } else {
            levelPopup.selectItem(at: presetLevels.count)
        }
        levelValueLabel.stringValue = L("等级 %@", String(describing: level))
    }

    @objc private func threadsStepperChanged() {
        threadsField.integerValue = threadsStepper.integerValue
    }

    @objc private func editExcludeRules() {
        guard let patterns = Dialogs.promptExcludePatterns(initial: settings.compressExcludePatterns) else { return }
        SettingsStore.shared.update { $0.compressExcludePatterns = patterns }
        settings.compressExcludePatterns = patterns
        syncExcludeRulesUI()
    }

    private func syncExcludeRulesUI() {
        let count = settings.compressExcludePatterns.count
        excludeRulesLabel.stringValue = count == 0 ? L("未设置规则") : L("当前 %@ 条规则", String(describing: count))
    }

    @objc private func volumeChanged() {
        let isCustom = volumePopup.indexOfSelectedItem == volumeTitles.count - 1
        let format = ArchiveFormat.allCases[max(0, formatPopup.indexOfSelectedItem)]
        let allowed = format == .sevenZip || format == .zip || format == .tar
        volumeCustomField.isHidden = !(isCustom && allowed)
    }

    @objc private func browseClicked() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = L("选择")
        panel.message = L("请选择压缩包保存位置")
        panel.directoryURL = saveDir
        if panel.runModal() == .OK, let url = panel.url {
            saveDir = url
            dirLabel.stringValue = url.path
        }
    }

    @objc private func cancelClicked() {
        window.sheetParent?.endSheet(window, returnCode: .cancel)
    }

    @objc private func okClicked() {
        let format = ArchiveFormat.allCases[max(0, formatPopup.indexOfSelectedItem)]
        var name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            Dialogs.alert(L("请输入压缩包名称"), message: L("压缩包名称不能为空。"), window: window)
            return
        }
        if name == "." || name == ".." || name.contains("/") || name.contains(":") {
            Dialogs.alert(L("压缩包名称无效"), message: L("名称不能是 . 或 ..，也不能包含 / 或 :，请修改。"), window: window)
            return
        }
        if !name.lowercased().hasSuffix("." + format.fileExtension) {
            name = name + "." + format.fileExtension
        }
        let target = saveDir.appendingPathComponent(name)
        let deleteOriginals = deleteCheckbox.state == .on
        // 防止把压缩包保存成源文件本身，或保存进源文件夹后又删除原文件，把刚生成的压缩包一起删掉
        if let conflict = CompressionTargetCheck.validate(archive: target, sources: sources, deleteOriginals: deleteOriginals) {
            Dialogs.alert(L("无法开始压缩"), message: conflict, window: window)
            return
        }

        let level = levelSlider.integerValue
        let threads = max(0, threadsField.integerValue)

        var volume = ""
        let vIdx = volumePopup.indexOfSelectedItem
        if format == .sevenZip || format == .zip || format == .tar {
            if vIdx == volumeTitles.count - 1 {
                volume = volumeCustomField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if volume.isEmpty {
                    Dialogs.alert(L("请输入分卷大小"), message: L("例如 100m、650m 或 1g。"), window: window)
                    return
                }
            } else if vIdx > 0 {
                volume = volumeValues[vIdx]
            }
        }

        var password = ""
        if format.supportsEncryption {
            password = passwordField.stringValue
            if password != confirmField.stringValue {
                Dialogs.alert(L("两次输入的密码不一致"), message: L("请重新确认加密密码。"), window: window)
                return
            }
        }

        if FileManager.default.fileExists(atPath: target.path) {
            if !Dialogs.confirm(L("目标文件已存在"), message: L("「%@」已存在，是否覆盖？", String(describing: name)), okTitle: L("覆盖"), destructive: true) {
                return
            }
        }

        var options = settings.lastCompressionOptions ?? CompressionOptions()
        options.format = format
        options.level = level
        options.threads = threads
        options.password = password
        options.encryptNames = format == .sevenZip && encryptNamesCheckbox.state == .on
        options.volumeSize = volume
        options.solid = solidCheckbox.state == .on
        options.excludeJunk = excludeCheckbox.state == .on
        options.excludePatterns = SettingsStore.shared.settings.compressExcludePatterns

        // 记住压缩选项，但密码不随 lastCompressionOptions 落盘；「加密压缩」菜单使用的密码单独保存在 encryptPassword
        var savedOptions = options
        savedOptions.password = ""
        SettingsStore.shared.update { s in
            s.lastCompressionOptions = savedOptions
            s.compressionThreads = threads
            s.excludeJunkWhenCompressing = options.excludeJunk
            if !password.isEmpty { s.encryptPassword = password }
        }

        result = CompressDialogResult(archiveURL: target, options: options,
                                      deleteOriginals: deleteOriginals,
                                      openFolder: openCheckbox.state == .on)
        window.sheetParent?.endSheet(window, returnCode: .OK)
    }
}
