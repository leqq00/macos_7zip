import AppKit

// MARK: - 解压对话框

struct ExtractDialogResult {
    var destination: URL
    var overwrite: OverwriteMode
    var deleteArchive: Bool
    var openFolder: Bool
}

/// 解压 sheet：使用 NSStackView + Auto Layout 布局（替代手算 frame），随文字宽度/本地化文案自适应。
@MainActor
final class ExtractSheetController: NSObject {
    let window: NSWindow
    let archiveURL: URL
    let defaultDir: URL
    let separateDir: URL
    var result: ExtractDialogResult?

    private let currentRadio: NSButton
    private let separateRadio: NSButton
    private let customRadio: NSButton
    private let customPathLabel = NSTextField(labelWithString: "")
    private let overwritePopup = FocusablePopUpButton()
    private let deleteCheckbox: NSButton
    private let openCheckbox: NSButton
    private var customDir: URL?

    init(archiveURL: URL, title: String, settings: AppSettings) {
        self.archiveURL = archiveURL
        let dir = archiveURL.deletingLastPathComponent()
        defaultDir = dir
        var base = ArchiveNaming.baseName(for: archiveURL)
        if base.isEmpty { base = L("解压文件") }
        separateDir = dir.appendingPathComponent(base, isDirectory: true)

        let built = SheetBuilder.makeWindow(title: title, width: 540, height: 300)
        window = built.window
        currentRadio = FocusableButton(radioButtonWithTitle: L("当前文件夹"), target: nil, action: nil)
        separateRadio = FocusableButton(radioButtonWithTitle: L("单独文件夹"), target: nil, action: nil)
        customRadio = FocusableButton(radioButtonWithTitle: L("选择文件夹"), target: nil, action: nil)
        deleteCheckbox = FocusableButton(checkboxWithTitle: L("解压完成后删除原压缩包"), target: nil, action: nil)
        openCheckbox = FocusableButton(checkboxWithTitle: L("解压完成后打开文件夹"), target: nil, action: nil)
        super.init()

        let content = built.content
        let header = NSTextField(labelWithString: L("解压到"))
        header.font = NSFont.systemFont(ofSize: 13, weight: .semibold)

        for r in [currentRadio, separateRadio, customRadio] {
            r.font = NSFont.systemFont(ofSize: 13)
            r.target = self
            r.action = #selector(destinationChanged)
            r.widthAnchor.constraint(equalToConstant: 118).isActive = true
        }

        func pathLabel(_ text: String) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.font = NSFont.systemFont(ofSize: 12)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingMiddle
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.toolTip = text
            return label
        }
        let currentPath = pathLabel(dir.path)
        let separatePath = pathLabel(separateDir.path)
        customPathLabel.font = NSFont.systemFont(ofSize: 12)
        customPathLabel.textColor = .secondaryLabelColor
        customPathLabel.lineBreakMode = .byTruncatingMiddle
        customPathLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        customPathLabel.stringValue = L("（未选择）")

        let browse = FocusableButton(title: L("浏览…"), target: self, action: #selector(browseClicked))
        browse.bezelStyle = .rounded
        browse.controlSize = .small
        browse.font = NSFont.systemFont(ofSize: 12)
        browse.toolTip = L("选择解压目标文件夹")
        browse.setContentHuggingPriority(.required, for: .horizontal)

        func row(_ views: [NSView]) -> NSStackView {
            let stack = NSStackView(views: views)
            stack.orientation = .horizontal
            stack.alignment = .centerY
            stack.spacing = 8
            return stack
        }
        let currentRow = row([currentRadio, currentPath])
        let separateRow = row([separateRadio, separatePath])
        let customRow = row([customRadio, customPathLabel, browse])

        let overwriteLabel = NSTextField(labelWithString: L("如果文件已存在："))
        overwriteLabel.font = NSFont.systemFont(ofSize: 13)
        overwritePopup.addItems(withTitles: OverwriteMode.allCases.map(\.title))
        overwritePopup.font = NSFont.systemFont(ofSize: 12)
        overwritePopup.selectItem(at: 0)
        let overwriteRow = row([overwriteLabel, overwritePopup])
        overwriteRow.spacing = 14

        deleteCheckbox.font = NSFont.systemFont(ofSize: 13)
        deleteCheckbox.state = settings.deleteArchiveAfterExtract ? .on : .off
        openCheckbox.font = NSFont.systemFont(ofSize: 13)
        openCheckbox.state = settings.openFolderAfterExtract ? .on : .off
        let checkboxStack = NSStackView(views: [deleteCheckbox, openCheckbox])
        checkboxStack.orientation = .vertical
        checkboxStack.alignment = .leading
        checkboxStack.spacing = 6

        let form = NSStackView(views: [header, currentRow, separateRow, customRow, overwriteRow, checkboxStack])
        form.orientation = .vertical
        form.alignment = .leading
        form.spacing = 9
        form.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(form)
        for rowStack in [currentRow, separateRow, customRow] {
            rowStack.widthAnchor.constraint(equalTo: form.widthAnchor).isActive = true
        }

        let buttons = SheetBuilder.addAutoLayoutActionButtons(to: content, okTitle: L("解压"),
                                                              target: self, cancelAction: #selector(cancelClicked),
                                                              okAction: #selector(okClicked))
        NSLayoutConstraint.activate([
            form.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            form.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            form.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            form.bottomAnchor.constraint(lessThanOrEqualTo: buttons.ok.topAnchor, constant: -14),
        ])

        currentRadio.state = .on
        // 全部控件可 Tab 聚焦，顺序与界面从上到下一致；空格 / 方向键操作，回车解压，Esc 取消
        KeyLoop.connect([currentRadio, separateRadio, customRadio, browse, overwritePopup,
                         deleteCheckbox, openCheckbox, buttons.cancel, buttons.ok],
                        in: window, initial: currentRadio)
    }

    @objc private func destinationChanged() {
        // 单选按钮由 AppKit 自动分组
    }

    @objc private func browseClicked() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = L("选择")
        panel.message = L("请选择需要解压缩到的文件夹")
        if panel.runModal() == .OK, let url = panel.url {
            customDir = url
            customPathLabel.stringValue = url.path
            customPathLabel.toolTip = url.path
            customRadio.state = .on
        }
    }

    @objc private func cancelClicked() {
        window.sheetParent?.endSheet(window, returnCode: .cancel)
    }

    @objc private func okClicked() {
        let dest: URL
        if currentRadio.state == .on {
            dest = defaultDir
        } else if separateRadio.state == .on {
            dest = separateDir
        } else {
            guard let dir = customDir else {
                Dialogs.alert(L("请选择文件夹"), message: L("请先点击「浏览…」选择解压目标文件夹。"))
                return
            }
            dest = dir
        }
        result = ExtractDialogResult(destination: dest,
                                     overwrite: OverwriteMode.allCases[max(0, overwritePopup.indexOfSelectedItem)],
                                     deleteArchive: deleteCheckbox.state == .on,
                                     openFolder: openCheckbox.state == .on)
        window.sheetParent?.endSheet(window, returnCode: .OK)
    }
}
