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

    private let volumeTitles = ["不分卷", "1 MB", "10 MB", "100 MB", "650 MB", "700 MB", L("自定义…")]
    private let volumeValues = ["", "1m", "10m", "100m", "650m", "700m", ""]
    private let presetLevels = [0, 1, 3, 5, 7, 9]

    init(sources: [URL], settings: AppSettings, suggestedName: String? = nil, suggestedDir: URL? = nil) {
        self.sources = sources
        self.settings = settings
        let firstDir = sources.first?.deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser
        saveDir = suggestedDir ?? firstDir

        let width: CGFloat = 580
        let height: CGFloat = 552
        let built = SheetBuilder.makeWindow(title: L("压缩"), width: width, height: height)
        window = built.window
        super.init()
        let content = built.content

        let header = NSTextField(labelWithString: L("压缩"))
        header.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        header.frame = NSRect(x: 20, y: 16, width: 200, height: 20)
        content.addSubview(header)
        let summary = NSTextField(labelWithString: "将 \(sources.count) 个项目压缩为压缩包")
        summary.font = NSFont.systemFont(ofSize: 12)
        summary.textColor = .secondaryLabelColor
        summary.frame = NSRect(x: 20, y: 40, width: width - 40, height: 16)
        content.addSubview(summary)

        func addLabel(_ text: String, y: CGFloat) {
            let l = NSTextField(labelWithString: text)
            l.font = NSFont.systemFont(ofSize: 13)
            l.alignment = .right
            l.frame = NSRect(x: 16, y: y + 3, width: 88, height: 18)
            content.addSubview(l)
        }

        // 压缩格式
        addLabel(L("压缩格式："), y: 70)
        formatPopup.addItems(withTitles: ArchiveFormat.allCases.map(\.title))
        formatPopup.font = NSFont.systemFont(ofSize: 13)
        formatPopup.frame = NSRect(x: 112, y: 64, width: 160, height: 26)
        formatPopup.target = self
        formatPopup.action = #selector(formatChanged)
        content.addSubview(formatPopup)

        // 压缩包名称
        addLabel(L("压缩包名称："), y: 104)
        nameField.font = NSFont.systemFont(ofSize: 13)
        nameField.bezelStyle = .roundedBezel
        nameField.frame = NSRect(x: 112, y: 100, width: width - 132, height: 24)
        content.addSubview(nameField)

        // 保存位置
        addLabel(L("保存位置："), y: 138)
        dirLabel.font = NSFont.systemFont(ofSize: 12)
        dirLabel.textColor = .secondaryLabelColor
        dirLabel.lineBreakMode = .byTruncatingMiddle
        dirLabel.frame = NSRect(x: 112, y: 142, width: width - 236, height: 16)
        dirLabel.stringValue = saveDir.path
        content.addSubview(dirLabel)
        let browse = FocusableButton(title: L("选择…"), target: self, action: #selector(browseClicked))
        browse.bezelStyle = .rounded
        browse.controlSize = .small
        browse.font = NSFont.systemFont(ofSize: 12)
        browse.toolTip = "选择压缩包保存位置"
        browse.frame = NSRect(x: width - 112, y: 135, width: 92, height: 24)
        content.addSubview(browse)

        // 压缩等级
        addLabel(L("压缩等级："), y: 174)
        levelPopup.addItems(withTitles: CompressionOptions.levelTitles.map { $0.1 } + ["自定义"])
        levelPopup.font = NSFont.systemFont(ofSize: 12)
        levelPopup.frame = NSRect(x: 112, y: 168, width: 120, height: 26)
        levelPopup.target = self
        levelPopup.action = #selector(levelPopupChanged)
        content.addSubview(levelPopup)
        levelSlider.minValue = 0
        levelSlider.maxValue = 9
        levelSlider.numberOfTickMarks = 10
        levelSlider.allowsTickMarkValuesOnly = true
        levelSlider.isContinuous = true
        levelSlider.controlSize = .small
        levelSlider.frame = NSRect(x: 246, y: 170, width: 200, height: 22)
        levelSlider.target = self
        levelSlider.action = #selector(levelSliderChanged)
        content.addSubview(levelSlider)
        levelValueLabel.font = NSFont.systemFont(ofSize: 12)
        levelValueLabel.textColor = .secondaryLabelColor
        levelValueLabel.frame = NSRect(x: 454, y: 174, width: 100, height: 16)
        content.addSubview(levelValueLabel)

        // 线程数
        addLabel(L("CPU 线程数："), y: 206)
        threadsField.font = NSFont.systemFont(ofSize: 13)
        threadsField.bezelStyle = .roundedBezel
        threadsField.frame = NSRect(x: 112, y: 202, width: 50, height: 24)
        threadsField.alignment = .right
        content.addSubview(threadsField)
        threadsStepper.minValue = 0
        threadsStepper.maxValue = 64
        threadsStepper.increment = 1
        threadsStepper.valueWraps = false
        threadsStepper.frame = NSRect(x: 164, y: 201, width: 16, height: 26)
        threadsStepper.target = self
        threadsStepper.action = #selector(threadsStepperChanged)
        content.addSubview(threadsStepper)
        let threadsHint = NSTextField(labelWithString: L("0 = 自动（使用全部核心）"))
        threadsHint.font = NSFont.systemFont(ofSize: 11)
        threadsHint.textColor = .secondaryLabelColor
        threadsHint.frame = NSRect(x: 190, y: 206, width: 240, height: 16)
        content.addSubview(threadsHint)

        // 分卷大小
        addLabel(L("分卷大小："), y: 242)
        volumePopup.addItems(withTitles: volumeTitles)
        volumePopup.font = NSFont.systemFont(ofSize: 12)
        volumePopup.frame = NSRect(x: 112, y: 236, width: 130, height: 26)
        volumePopup.target = self
        volumePopup.action = #selector(volumeChanged)
        content.addSubview(volumePopup)
        volumeCustomField.font = NSFont.systemFont(ofSize: 13)
        volumeCustomField.bezelStyle = .roundedBezel
        volumeCustomField.placeholderString = "如 100m、1g（b/k/m/g）"
        volumeCustomField.frame = NSRect(x: 250, y: 237, width: 180, height: 24)
        volumeCustomField.isHidden = true
        content.addSubview(volumeCustomField)

        func addSeparator(y: CGFloat) {
            let line = NSBox(frame: NSRect(x: 20, y: y, width: width - 40, height: 1))
            line.boxType = .separator
            content.addSubview(line)
        }
        addSeparator(y: 274)

        // 加密
        addLabel(L("加密密码："), y: 288)
        passwordField.font = NSFont.systemFont(ofSize: 13)
        passwordField.bezelStyle = .roundedBezel
        passwordField.placeholderString = "留空表示不加密"
        passwordField.frame = NSRect(x: 112, y: 284, width: 170, height: 24)
        content.addSubview(passwordField)
        let confirmLabel = NSTextField(labelWithString: L("确认密码："))
        confirmLabel.font = NSFont.systemFont(ofSize: 12)
        confirmLabel.alignment = .right
        confirmLabel.frame = NSRect(x: 290, y: 291, width: 70, height: 16)
        content.addSubview(confirmLabel)
        confirmField.font = NSFont.systemFont(ofSize: 13)
        confirmField.bezelStyle = .roundedBezel
        confirmField.frame = NSRect(x: 368, y: 284, width: 170, height: 24)
        content.addSubview(confirmField)

        encryptNamesCheckbox.font = NSFont.systemFont(ofSize: 12)
        encryptNamesCheckbox.frame = NSRect(x: 112, y: 318, width: 250, height: 20)
        content.addSubview(encryptNamesCheckbox)
        encryptHint.font = NSFont.systemFont(ofSize: 11)
        encryptHint.textColor = .secondaryLabelColor
        encryptHint.frame = NSRect(x: 368, y: 320, width: 190, height: 16)
        content.addSubview(encryptHint)

        addSeparator(y: 350)

        solidCheckbox.font = NSFont.systemFont(ofSize: 13)
        solidCheckbox.frame = NSRect(x: 112, y: 364, width: 300, height: 20)
        content.addSubview(solidCheckbox)
        excludeCheckbox.font = NSFont.systemFont(ofSize: 13)
        excludeCheckbox.frame = NSRect(x: 112, y: 392, width: 200, height: 20)
        content.addSubview(excludeCheckbox)
        excludeEditButton.bezelStyle = .rounded
        excludeEditButton.controlSize = .small
        excludeEditButton.font = NSFont.systemFont(ofSize: 12)
        excludeEditButton.frame = NSRect(x: 318, y: 388, width: 82, height: 24)
        excludeEditButton.target = self
        excludeEditButton.action = #selector(editExcludeRules)
        excludeEditButton.toolTip = "编辑自定义排除规则（每行一个模式，递归生效）"
        content.addSubview(excludeEditButton)
        excludeRulesLabel.font = NSFont.systemFont(ofSize: 11)
        excludeRulesLabel.textColor = .secondaryLabelColor
        excludeRulesLabel.frame = NSRect(x: 408, y: 392, width: 150, height: 16)
        content.addSubview(excludeRulesLabel)
        deleteCheckbox.font = NSFont.systemFont(ofSize: 13)
        deleteCheckbox.frame = NSRect(x: 112, y: 420, width: 420, height: 20)
        content.addSubview(deleteCheckbox)
        openCheckbox.font = NSFont.systemFont(ofSize: 13)
        openCheckbox.frame = NSRect(x: 112, y: 448, width: 420, height: 20)
        content.addSubview(openCheckbox)

        let buttons = SheetBuilder.addActionButtons(to: content, width: width, y: height - 46, okTitle: L("压缩"),
                                                    target: self, cancelAction: #selector(cancelClicked), okAction: #selector(okClicked))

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
                base = "归档"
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
        levelValueLabel.stringValue = "等级 \(clamped)"
    }

    private func applyFormatUI() {
        let format = ArchiveFormat.allCases[max(0, formatPopup.indexOfSelectedItem)]
        let enc = format.supportsEncryption
        passwordField.isEnabled = enc
        confirmField.isEnabled = enc
        encryptNamesCheckbox.isEnabled = format == .sevenZip
        if format == .sevenZip {
            encryptHint.stringValue = "加密文件名可隐藏包内文件列表"
        } else if format == .zip {
            encryptHint.stringValue = "ZIP 使用 AES-256 加密"
        } else {
            encryptHint.stringValue = "该格式不支持加密"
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
            levelValueLabel.stringValue = "等级 \(level)"
        } else {
            levelSlider.integerValue = levelSlider.integerValue
            levelValueLabel.stringValue = "等级 \(levelSlider.integerValue)"
        }
    }

    @objc private func levelSliderChanged() {
        let level = levelSlider.integerValue
        if let idx = presetLevels.firstIndex(of: level) {
            levelPopup.selectItem(at: idx)
        } else {
            levelPopup.selectItem(at: presetLevels.count)
        }
        levelValueLabel.stringValue = "等级 \(level)"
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
        excludeRulesLabel.stringValue = count == 0 ? "未设置规则" : "当前 \(count) 条规则"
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
        panel.message = "请选择压缩包保存位置"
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
            Dialogs.alert("请输入压缩包名称", message: L("压缩包名称不能为空。"), window: window)
            return
        }
        if name == "." || name == ".." || name.contains("/") || name.contains(":") {
            Dialogs.alert(L("压缩包名称无效"), message: "名称不能是 . 或 ..，也不能包含 / 或 :，请修改。", window: window)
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
                    Dialogs.alert("请输入分卷大小", message: "例如 100m、650m 或 1g。", window: window)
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
                Dialogs.alert(L("两次输入的密码不一致"), message: "请重新确认加密密码。", window: window)
                return
            }
        }

        if FileManager.default.fileExists(atPath: target.path) {
            if !Dialogs.confirm(L("目标文件已存在"), message: "「\(name)」已存在，是否覆盖？", okTitle: L("覆盖"), destructive: true) {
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
