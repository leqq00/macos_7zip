import AppKit

// MARK: - 解压对话框

struct ExtractDialogResult {
    var destination: URL
    var overwrite: OverwriteMode
    var deleteArchive: Bool
    var openFolder: Bool
}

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
        if base.isEmpty { base = "解压文件" }
        separateDir = dir.appendingPathComponent(base, isDirectory: true)

        let width: CGFloat = 540
        let height: CGFloat = 300
        let built = SheetBuilder.makeWindow(title: title, width: width, height: height)
        window = built.window
        currentRadio = FocusableButton(radioButtonWithTitle: "当前文件夹", target: nil, action: nil)
        separateRadio = FocusableButton(radioButtonWithTitle: "单独文件夹", target: nil, action: nil)
        customRadio = FocusableButton(radioButtonWithTitle: "选择文件夹", target: nil, action: nil)
        deleteCheckbox = FocusableButton(checkboxWithTitle: "解压完成后删除原压缩包", target: nil, action: nil)
        openCheckbox = FocusableButton(checkboxWithTitle: "解压完成后打开文件夹", target: nil, action: nil)
        super.init()

        let content = built.content

        let header = NSTextField(labelWithString: "解压到")
        header.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        header.frame = NSRect(x: 20, y: 18, width: 200, height: 18)
        content.addSubview(header)

        let radios = [currentRadio, separateRadio, customRadio]
        let radioTitles = ["当前文件夹", "单独文件夹", "选择文件夹"]
        for (i, r) in radios.enumerated() {
            r.title = radioTitles[i]
            r.font = NSFont.systemFont(ofSize: 13)
            r.target = self
            r.action = #selector(destinationChanged)
        }
        currentRadio.frame = NSRect(x: 24, y: 48, width: 120, height: 20)
        separateRadio.frame = NSRect(x: 24, y: 78, width: 120, height: 20)
        customRadio.frame = NSRect(x: 24, y: 108, width: 120, height: 20)
        content.addSubview(currentRadio)
        content.addSubview(separateRadio)
        content.addSubview(customRadio)

        let currentPath = NSTextField(labelWithString: dir.path)
        currentPath.font = NSFont.systemFont(ofSize: 12)
        currentPath.textColor = .secondaryLabelColor
        currentPath.lineBreakMode = .byTruncatingMiddle
        currentPath.frame = NSRect(x: 150, y: 50, width: width - 176, height: 16)
        content.addSubview(currentPath)

        let separatePath = NSTextField(labelWithString: separateDir.path)
        separatePath.font = NSFont.systemFont(ofSize: 12)
        separatePath.textColor = .secondaryLabelColor
        separatePath.lineBreakMode = .byTruncatingMiddle
        separatePath.frame = NSRect(x: 150, y: 80, width: width - 176, height: 16)
        content.addSubview(separatePath)

        customPathLabel.font = NSFont.systemFont(ofSize: 12)
        customPathLabel.textColor = .secondaryLabelColor
        customPathLabel.lineBreakMode = .byTruncatingMiddle
        customPathLabel.frame = NSRect(x: 150, y: 110, width: width - 262, height: 16)
        customPathLabel.stringValue = "（未选择）"
        content.addSubview(customPathLabel)

        let browse = FocusableButton(title: "浏览…", target: self, action: #selector(browseClicked))
        browse.bezelStyle = .rounded
        browse.controlSize = .small
        browse.font = NSFont.systemFont(ofSize: 12)
        browse.toolTip = "选择解压目标文件夹"
        browse.frame = NSRect(x: width - 102, y: 103, width: 80, height: 24)
        content.addSubview(browse)

        let overwriteLabel = NSTextField(labelWithString: "如果文件已存在：")
        overwriteLabel.font = NSFont.systemFont(ofSize: 13)
        overwriteLabel.frame = NSRect(x: 24, y: 150, width: 130, height: 18)
        content.addSubview(overwriteLabel)

        overwritePopup.addItems(withTitles: OverwriteMode.allCases.map(\.title))
        overwritePopup.font = NSFont.systemFont(ofSize: 12)
        overwritePopup.frame = NSRect(x: 150, y: 144, width: 220, height: 26)
        content.addSubview(overwritePopup)

        deleteCheckbox.font = NSFont.systemFont(ofSize: 13)
        deleteCheckbox.state = settings.deleteArchiveAfterExtract ? .on : .off
        deleteCheckbox.frame = NSRect(x: 24, y: 186, width: 320, height: 20)
        content.addSubview(deleteCheckbox)

        openCheckbox.font = NSFont.systemFont(ofSize: 13)
        openCheckbox.state = settings.openFolderAfterExtract ? .on : .off
        openCheckbox.frame = NSRect(x: 24, y: 212, width: 320, height: 20)
        content.addSubview(openCheckbox)

        let buttons = SheetBuilder.addActionButtons(to: content, width: width, y: height - 44, okTitle: "解压",
                                                    target: self, cancelAction: #selector(cancelClicked), okAction: #selector(okClicked))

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
        panel.prompt = "选择"
        panel.message = "请选择需要解压缩到的文件夹"
        if panel.runModal() == .OK, let url = panel.url {
            customDir = url
            customPathLabel.stringValue = url.path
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
                Dialogs.alert("请选择文件夹", message: "请先点击「浏览…」选择解压目标文件夹。")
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
