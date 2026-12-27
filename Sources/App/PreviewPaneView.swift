import AppKit

/// 右侧预览面板：图片 / 文本 / 文件信息 / 占位提示。
final class PreviewPaneView: NSView {
    private let eyeButton = NSButton()
    private let placeholderIcon = NSImageView()
    private let placeholderLabel = NSTextField(labelWithString: L("请选择一个文件进行预览"))
    private let imageView = NSImageView()
    private let textScroll = NSScrollView()
    private let textView = NSTextView()
    private let infoIcon = NSImageView()
    private let infoName = NSTextField(wrappingLabelWithString: "")
    private let infoDetail = NSTextField(wrappingLabelWithString: "")
    private let spinner = NSProgressIndicator()
    private let loadingLabel = NSTextField(labelWithString: L("正在预览…"))

    var onTogglePreview: (() -> Void)?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true

        eyeButton.isBordered = false
        eyeButton.bezelStyle = .regularSquare
        eyeButton.image = NSImage(systemSymbolName: "eye", accessibilityDescription: L("显示或隐藏预览"))
        eyeButton.contentTintColor = .secondaryLabelColor
        eyeButton.toolTip = L("显示或隐藏预览面板（%@）", String(describing: Shortcuts.togglePreview.display))
        eyeButton.setAccessibilityLabel(L("显示或隐藏预览面板"))
        eyeButton.target = self
        eyeButton.action = #selector(eyeClicked)
        addSubview(eyeButton)

        placeholderIcon.image = NSImage(systemSymbolName: "eye", accessibilityDescription: nil)
        placeholderIcon.contentTintColor = .tertiaryLabelColor
        placeholderIcon.imageScaling = .scaleProportionallyUpOrDown
        addSubview(placeholderIcon)

        placeholderLabel.font = NSFont.systemFont(ofSize: 13)
        placeholderLabel.textColor = .secondaryLabelColor
        placeholderLabel.alignment = .center
        addSubview(placeholderLabel)

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.isHidden = true
        addSubview(imageView)

        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textColor = .labelColor
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

        textScroll.hasVerticalScroller = true
        textScroll.autohidesScrollers = true
        textScroll.drawsBackground = false
        textScroll.borderType = .noBorder
        textScroll.documentView = textView
        textScroll.isHidden = true
        addSubview(textScroll)

        infoIcon.imageScaling = .scaleProportionallyUpOrDown
        infoIcon.isHidden = true
        addSubview(infoIcon)

        infoName.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
        infoName.alignment = .center
        infoName.lineBreakMode = .byTruncatingMiddle
        infoName.isHidden = true
        addSubview(infoName)

        infoDetail.font = NSFont.systemFont(ofSize: 11)
        infoDetail.textColor = .secondaryLabelColor
        infoDetail.alignment = .center
        infoDetail.isHidden = true
        addSubview(infoDetail)

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.isHidden = true
        addSubview(spinner)

        loadingLabel.font = NSFont.systemFont(ofSize: 12)
        loadingLabel.textColor = .secondaryLabelColor
        loadingLabel.isHidden = true
        addSubview(loadingLabel)

        showPlaceholder()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func eyeClicked() {
        onTogglePreview?()
    }

    private var contentRect: NSRect {
        NSRect(x: 10, y: 40, width: max(0, bounds.width - 20), height: max(0, bounds.height - 52))
    }

    private func hideAllContent() {
        placeholderIcon.isHidden = true
        placeholderLabel.isHidden = true
        imageView.isHidden = true
        imageView.image = nil
        textScroll.isHidden = true
        infoIcon.isHidden = true
        infoName.isHidden = true
        infoDetail.isHidden = true
        spinner.isHidden = true
        spinner.stopAnimation(nil)
        loadingLabel.isHidden = true
    }

    func showPlaceholder() {
        hideAllContent()
        placeholderIcon.isHidden = false
        placeholderLabel.isHidden = false
        placeholderLabel.stringValue = L("请选择一个文件进行预览")
        needsLayout = true
    }

    func showMessage(_ message: String) {
        hideAllContent()
        placeholderIcon.isHidden = false
        placeholderLabel.isHidden = false
        placeholderLabel.stringValue = message
        needsLayout = true
    }

    func showLoading() {
        hideAllContent()
        spinner.isHidden = false
        spinner.startAnimation(nil)
        loadingLabel.isHidden = false
        needsLayout = true
    }

    func showImage(_ image: NSImage, name: String) {
        hideAllContent()
        imageView.image = image
        imageView.isHidden = false
        needsLayout = true
    }

    func showText(_ text: String) {
        hideAllContent()
        textView.string = text
        textScroll.isHidden = false
        textView.scrollRangeToVisible(NSRange(location: 0, length: 0))
        needsLayout = true
    }

    func showInfo(node: ArchiveNode) {
        hideAllContent()
        let icon = fileIcon(forExtension: (node.name as NSString).pathExtension.lowercased())
        infoIcon.image = icon
        infoIcon.isHidden = false
        infoName.stringValue = node.name
        infoName.isHidden = false
        var lines: [String] = []
        lines.append(L("大小：%@", String(describing: formatBytes(node.size))))
        lines.append(L("种类：%@", String(describing: node.kind)))
        if let d = node.modified { lines.append(L("修改日期：%@", String(describing: formatDate(d)))) }
        if !node.method.isEmpty { lines.append(L("压缩方法：%@", String(describing: node.method))) }
        if !node.crc.isEmpty { lines.append("CRC：\(node.crc)") }
        lines.append(L("路径：%@", String(describing: node.path)))
        if node.isEncrypted { lines.append(L("已加密")) }
        infoDetail.stringValue = lines.joined(separator: "\n")
        infoDetail.isHidden = false
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        eyeButton.frame = NSRect(x: w - 34, y: 8, width: 26, height: 24)

        let content = contentRect
        imageView.frame = content
        textScroll.frame = content
        if !textScroll.isHidden {
            let cs = textScroll.contentSize
            if abs(textView.frame.width - cs.width) > 1 || textView.frame.height < cs.height {
                textView.frame = NSRect(x: 0, y: 0, width: cs.width, height: max(cs.height, textView.frame.height))
            }
        }

        let centerX = content.midX
        let centerY = content.midY
        if !placeholderLabel.isHidden || !placeholderIcon.isHidden {
            placeholderIcon.frame = NSRect(x: centerX - 22, y: centerY - 44, width: 44, height: 44)
            placeholderLabel.frame = NSRect(x: content.minX, y: centerY + 8, width: content.width, height: 20)
        }
        if !loadingLabel.isHidden {
            spinner.frame = NSRect(x: centerX - 26, y: centerY - 10, width: 16, height: 16)
            loadingLabel.frame = NSRect(x: centerX - 4, y: centerY - 9, width: 120, height: 16)
        }
        if !infoName.isHidden {
            let iconSide: CGFloat = 84
            infoIcon.frame = NSRect(x: centerX - iconSide / 2, y: centerY - 150, width: iconSide, height: iconSide)
            infoName.frame = NSRect(x: content.minX, y: centerY - 56, width: content.width, height: 20)
            let detailHeight = min(120, content.maxY - (centerY - 30))
            infoDetail.frame = NSRect(x: content.minX + 8, y: centerY - 30, width: content.width - 16, height: max(0, detailHeight))
        }
    }
}
