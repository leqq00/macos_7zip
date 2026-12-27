import AppKit

// MARK: - 全键盘操作支持

/// 绘制统一的键盘焦点环（系统「全键盘控制」关闭时也能看清当前焦点）。
enum FocusRing {
    static func draw(in view: NSView) {
        guard view.window?.firstResponder === view else { return }
        let rect = view.bounds.insetBy(dx: 1.5, dy: 1.5)
        guard rect.width > 2, rect.height > 2 else { return }
        let path = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
        path.lineWidth = 2
        NSColor.keyboardFocusIndicatorColor.setStroke()
        path.stroke()
    }
}

/// 可被 Tab 聚焦的按钮（普通按钮 / 复选框 / 单选按钮），空格触发点击。
final class FocusableButton: NSButton {
    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }
    override var canBecomeKeyView: Bool { isEnabled && !isHidden }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusRingType = .none
        refusesFirstResponder = false
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        needsDisplay = true
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        needsDisplay = true
        return ok
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        FocusRing.draw(in: self)
    }

    override func keyDown(with event: NSEvent) {
        // 不依赖系统「全键盘控制」设置：空格直接触发按钮（按钮自身的 keyDown 在无全键盘控制时不会处理）
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.keyCode == 49 && mods.isEmpty {
            performClick(nil)
            return
        }
        super.keyDown(with: event)
    }
}

/// 可被 Tab 聚焦的弹出菜单（空格 / 方向键由 NSPopUpButton 原生处理）。
final class FocusablePopUpButton: NSPopUpButton {
    convenience init() {
        self.init(frame: .zero, pullsDown: false)
    }

    override init(frame buttonFrame: NSRect, pullsDown flag: Bool) {
        super.init(frame: buttonFrame, pullsDown: flag)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }
    override var canBecomeKeyView: Bool { isEnabled && !isHidden }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusRingType = .none
        refusesFirstResponder = false
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        needsDisplay = true
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        needsDisplay = true
        return ok
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        FocusRing.draw(in: self)
    }
}

/// 可被 Tab 聚焦的滑块（方向键调整数值）。
final class FocusableSlider: NSSlider {
    convenience init() {
        self.init(frame: .zero)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }
    override var canBecomeKeyView: Bool { isEnabled && !isHidden }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusRingType = .none
        refusesFirstResponder = false
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        needsDisplay = true
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        needsDisplay = true
        return ok
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        FocusRing.draw(in: self)
    }
}

/// 可被 Tab 聚焦的步进器（方向键调整数值）。
final class FocusableStepper: NSStepper {
    convenience init() {
        self.init(frame: .zero)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }
    override var canBecomeKeyView: Bool { isEnabled && !isHidden }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusRingType = .none
        refusesFirstResponder = false
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        needsDisplay = true
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        needsDisplay = true
        return ok
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        FocusRing.draw(in: self)
    }
}

/// 多行文本视图：Tab / ⇧Tab 把焦点移到下一个 / 上一个控件，而不是插入制表符。
final class TabNavigatingTextView: NSTextView {
    override func insertTab(_ sender: Any?) {
        window?.selectNextKeyView(sender)
    }

    override func insertBacktab(_ sender: Any?) {
        window?.selectPreviousKeyView(sender)
    }
}

/// 表格键盘回调（空格 / 回车 / 删除 / ⌘A），供设置密码本与文件类型关联窗口使用。
final class KeyTableView: NSTableView {
    var onSpaceKey: (() -> Void)?
    var onReturnKey: (() -> Void)?
    var onDeleteKey: (() -> Void)?
    var onSelectAllKey: (() -> Void)?

    /// 菜单「全选」（⌘A）会沿响应链调用 selectAll:；文件类型表格借此把 ⌘A 映射为「全选勾选」。
    override func selectAll(_ sender: Any?) {
        if let onSelectAllKey {
            onSelectAllKey()
        } else {
            super.selectAll(sender)
        }
    }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if mods.isEmpty {
            switch event.keyCode {
            case 49: onSpaceKey?(); return
            case 36, 76: onReturnKey?(); return
            case 51, 117: onDeleteKey?(); return
            default: break
            }
        }
        if mods == [.command], event.keyCode == 51 || event.keyCode == 117 {
            onDeleteKey?()
            return
        }
        if mods == [.command], event.charactersIgnoringModifiers?.lowercased() == "a", let onSelectAllKey {
            onSelectAllKey()
            return
        }
        super.keyDown(with: event)
    }
}

/// 按给定顺序把控件串成 Tab 循环，并关闭系统的自动重算（避免顺序被系统打乱）。
enum KeyLoop {
    static func connect(_ views: [NSView], in window: NSWindow, initial: NSView? = nil) {
        guard !views.isEmpty else { return }
        for (i, v) in views.enumerated() {
            v.nextKeyView = views[(i + 1) % views.count]
        }
        window.autorecalculatesKeyViewLoop = false
        if let initial { window.initialFirstResponder = initial }
    }
}

/// 支持 Delete / 空格 / 回车键的 NSOutlineView。
final class ArchiveOutlineView: NSOutlineView {
    var onDeleteKey: (() -> Void)?
    var onPreviewKey: (() -> Void)?
    var onActivateKey: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        // 51 = Delete（退格），117 = 前向删除，49 = 空格，36/76 = 回车
        if mods.isEmpty, selectedRow >= 0 {
            switch event.keyCode {
            case 51, 117: onDeleteKey?(); return
            case 49: onPreviewKey?(); return
            case 36, 76: onActivateKey?(); return
            default: break
            }
        }
        super.keyDown(with: event)
    }
}

/// 支持右键菜单与方向键 / 空格 / 回车 / Delete 的 NSCollectionView（网格视图用）。
final class ArchiveCollectionView: NSCollectionView {
    var onDeleteKey: (() -> Void)?
    var onPreviewKey: (() -> Void)?
    var onSelectAll: (() -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        if let indexPath = indexPathForItem(at: point), !selectionIndexPaths.contains(indexPath) {
            selectionIndexPaths = [indexPath]
            delegate?.collectionView?(self, didSelectItemsAt: [indexPath])
        }
        return super.menu(for: event)
    }

    override func selectAll(_ sender: Any?) {
        onSelectAll?()
    }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if mods.isEmpty {
            switch event.keyCode {
            case 51, 117: onDeleteKey?(); return
            case 49, 36, 76: onPreviewKey?(); return
            case 123, 124, 125, 126, 115, 119, 116, 121:
                moveSelection(keyCode: event.keyCode)
                return
            default: break
            }
        }
        super.keyDown(with: event)
    }

    /// 当前每行可容纳的网格项数量（按实际宽度计算，窗口缩放后仍正确）。
    private var itemsPerRow: Int {
        guard let layout = collectionViewLayout as? NSCollectionViewFlowLayout else { return 1 }
        let inset = layout.sectionInset
        let available = max(1, bounds.width - inset.left - inset.right)
        let step = layout.itemSize.width + layout.minimumInteritemSpacing
        return max(1, Int((available + layout.minimumInteritemSpacing) / max(1, step)))
    }

    private func moveSelection(keyCode: UInt16) {
        let count = numberOfItems(inSection: 0)
        guard count > 0 else { return }
        let cols = itemsPerRow
        let base = selectionIndexPaths.map(\.item).min() ?? 0
        var target = base
        switch keyCode {
        case 123: target = base - 1
        case 124: target = base + 1
        case 125: target = base + cols
        case 126: target = base - cols
        case 115: target = 0
        case 119: target = count - 1
        case 116: target = base - cols * 3
        case 121: target = base + cols * 3
        default: return
        }
        target = max(0, min(count - 1, target))
        let indexPath = IndexPath(item: target, section: 0)
        selectionIndexPaths = [indexPath]
        scrollToItems(at: [indexPath], scrollPosition: .centeredVertically)
        delegate?.collectionView?(self, didSelectItemsAt: [indexPath])
    }
}

/// 列表与预览之间的可拖动分隔条。
final class SplitDividerView: NSView {
    var onDragStart: (() -> CGFloat)?
    var onDrag: ((CGFloat) -> Void)?
    private var startX: CGFloat = 0
    private var startWidth: CGFloat = 360

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        let line = NSRect(x: (bounds.width - 1) / 2, y: 0, width: 1, height: bounds.height)
        line.fill()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func mouseDown(with event: NSEvent) {
        startX = event.locationInWindow.x
        startWidth = onDragStart?() ?? 360
    }

    override func mouseDragged(with event: NSEvent) {
        let dx = event.locationInWindow.x - startX
        onDrag?(startWidth - dx)
    }
}

/// 接收文件拖放的根视图。
final class RootDropView: NSView {
    var onDropFiles: (([URL]) -> Void)?
    var onDropHighlight: ((Bool) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func fileURLs(from info: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]) ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let ok = !fileURLs(from: sender).isEmpty
        onDropHighlight?(ok)
        return ok ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDropHighlight?(false)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDropHighlight?(false)
        let urls = fileURLs(from: sender)
        guard !urls.isEmpty else { return false }
        onDropFiles?(urls)
        return true
    }
}

/// 名称列单元格：图标 + 文件名。
final class NameCellView: NSTableCellView {
    private let iconView = NSImageView()
    private let nameField = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        iconView.imageScaling = .scaleProportionallyDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        nameField.translatesAutoresizingMaskIntoConstraints = false
        nameField.lineBreakMode = .byTruncatingMiddle
        nameField.font = NSFont.systemFont(ofSize: 13)
        nameField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(iconView)
        addSubview(nameField)
        imageView = iconView
        textField = nameField
        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),
            nameField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 5),
            nameField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            nameField.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(node: ArchiveNode) {
        nameField.stringValue = node.name
        nameField.textColor = node.isJunk ? .secondaryLabelColor : .labelColor
        nameField.toolTip = node.path
        let icon: NSImage
        if node.isDirectory {
            icon = NSWorkspace.shared.icon(for: .folder)
        } else {
            let ext = (node.name as NSString).pathExtension.lowercased()
            icon = fileIcon(forExtension: ext)
        }
        icon.size = NSSize(width: 18, height: 18)
        iconView.image = icon
    }
}

/// 网格视图的单元格。
final class GridItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("GridItem")
    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")

    override func loadView() {
        let v = NSView(frame: NSRect(x: 0, y: 0, width: 96, height: 106))
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.frame = NSRect(x: 18, y: 28, width: 60, height: 60)
        iconView.autoresizingMask = [.minXMargin, .maxXMargin]
        nameLabel.frame = NSRect(x: 2, y: 4, width: 92, height: 20)
        nameLabel.alignment = .center
        nameLabel.font = NSFont.systemFont(ofSize: 11)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.autoresizingMask = [.width]
        v.addSubview(iconView)
        v.addSubview(nameLabel)
        view = v
    }

    func configure(node: ArchiveNode) {
        nameLabel.stringValue = node.name
        nameLabel.textColor = node.isJunk ? .secondaryLabelColor : .labelColor
        nameLabel.toolTip = node.path
        let icon: NSImage
        if node.isDirectory {
            icon = NSWorkspace.shared.icon(for: .folder)
        } else {
            icon = fileIcon(forExtension: (node.name as NSString).pathExtension.lowercased())
        }
        icon.size = NSSize(width: 60, height: 60)
        iconView.image = icon
    }
}

/// 空状态 / 欢迎页。
final class WelcomeView: NSView {
    var onOpenArchive: (() -> Void)?
    var onCompressFiles: (() -> Void)?
    var onOpenRecent: ((URL) -> Void)?

    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "7-Zip GUI")
    private let subtitleLabel = NSTextField(labelWithString: "拖入压缩包即可浏览、解压与压缩")
    private let openButton = FocusableButton()
    private let compressButton = FocusableButton()
    private let recentTitle = NSTextField(labelWithString: "最近打开")
    private let recentStack = NSStackView()
    private var recentURLs: [URL] = []
    private var recentButtons: [NSButton] = []

    /// 欢迎页可 Tab 聚焦的按钮（打开 / 压缩 / 最近打开）。
    var focusableViews: [NSView] { [openButton, compressButton] + recentButtons }
    var initialFocusView: NSView { openButton }

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        iconView.image = NSApp.applicationIconImage
        iconView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(iconView)

        titleLabel.font = NSFont.systemFont(ofSize: 24, weight: .semibold)
        titleLabel.alignment = .center
        addSubview(titleLabel)

        subtitleLabel.font = NSFont.systemFont(ofSize: 13)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.alignment = .center
        addSubview(subtitleLabel)

        openButton.title = "打开压缩包…"
        openButton.bezelStyle = .rounded
        openButton.controlSize = .large
        openButton.font = NSFont.systemFont(ofSize: 13)
        openButton.target = self
        openButton.action = #selector(openClicked)
        openButton.toolTip = "打开压缩包（\(Shortcuts.openArchive.display)）"
        addSubview(openButton)

        compressButton.title = "压缩文件或文件夹…"
        compressButton.bezelStyle = .rounded
        compressButton.controlSize = .large
        compressButton.font = NSFont.systemFont(ofSize: 13)
        compressButton.target = self
        compressButton.action = #selector(compressClicked)
        compressButton.toolTip = "压缩文件或文件夹（\(Shortcuts.newArchive.display)）"
        addSubview(compressButton)

        recentTitle.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        recentTitle.textColor = .secondaryLabelColor
        recentTitle.alignment = .center
        recentTitle.isHidden = true
        addSubview(recentTitle)

        recentStack.orientation = .vertical
        recentStack.alignment = .centerX
        recentStack.spacing = 4
        addSubview(recentStack)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func openClicked() { onOpenArchive?() }
    @objc private func compressClicked() { onCompressFiles?() }

    @objc private func recentClicked(_ sender: NSButton) {
        guard sender.tag >= 0, sender.tag < recentURLs.count else { return }
        onOpenRecent?(recentURLs[sender.tag])
    }

    func updateRecent(_ urls: [URL]) {
        recentURLs = Array(urls.prefix(6))
        recentButtons = []
        for v in recentStack.arrangedSubviews {
            recentStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        recentTitle.isHidden = recentURLs.isEmpty
        for (i, url) in recentURLs.enumerated() {
            let b = FocusableButton(title: url.lastPathComponent, target: self, action: #selector(recentClicked(_:)))
            b.isBordered = false
            b.font = NSFont.systemFont(ofSize: 12)
            b.contentTintColor = .controlAccentColor
            b.tag = i
            b.toolTip = "\(url.path)\n快捷键 \(Shortcuts.recent(i + 1).display)"
            recentStack.addArrangedSubview(b)
            recentButtons.append(b)
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        let h = bounds.height
        let centerX = w / 2
        let top = max(30, (h - 420) / 2)

        iconView.frame = NSRect(x: centerX - 48, y: top, width: 96, height: 96)
        titleLabel.frame = NSRect(x: 0, y: top + 108, width: w, height: 32)
        subtitleLabel.frame = NSRect(x: 0, y: top + 146, width: w, height: 20)

        let bw: CGFloat = 170
        let bh: CGFloat = 34
        let gap: CGFloat = 14
        openButton.frame = NSRect(x: centerX - bw - gap / 2, y: top + 188, width: bw, height: bh)
        compressButton.frame = NSRect(x: centerX + gap / 2, y: top + 188, width: bw, height: bh)

        recentTitle.frame = NSRect(x: 0, y: top + 250, width: w, height: 16)
        recentStack.frame = NSRect(x: 0, y: top + 272, width: w, height: 24 * CGFloat(max(1, recentURLs.count)))
        recentStack.layoutSubtreeIfNeeded()
    }
}
