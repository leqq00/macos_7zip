import AppKit

/// 工具栏上的五个主操作（对应 FastZip：添加 / 解压 / 全部解压 / 删除 / 清理）。
enum ToolbarAction: String, CaseIterable {
    case add
    case extract
    case extractAll
    case delete
    case clean

    var title: String {
        switch self {
        case .add: return L("添加")
        case .extract: return L("解压")
        case .extractAll: return L("全部解压")
        case .delete: return L("删除")
        case .clean: return L("清理")
        }
    }

    var symbol: String {
        switch self {
        case .add: return "plus"
        case .extract: return "arrow.up.doc"
        case .extractAll: return "archivebox"
        case .delete: return "xmark"
        case .clean: return "paintbrush.fill"
        }
    }

    var tooltip: String {
        switch self {
        case .add: return L("向压缩包中添加文件或文件夹（%@）", Shortcuts.addFiles.display)
        case .extract: return L("解压所选文件（%@）", Shortcuts.extract.display)
        case .extractAll: return L("解压压缩包中的全部文件（%@）", Shortcuts.extractAll.display)
        case .delete: return L("删除所选条目（Delete 或 %@）", Shortcuts.delete.display)
        case .clean: return L("清理压缩包内的系统隐藏文件（%@）", Shortcuts.clean.display)
        }
    }

    var colors: (NSColor, NSColor) {
        switch self {
        case .add:
            return (NSColor(calibratedRed: 0.42, green: 0.88, blue: 0.42, alpha: 1),
                    NSColor(calibratedRed: 0.16, green: 0.72, blue: 0.30, alpha: 1))
        case .extract:
            return (NSColor(calibratedRed: 0.80, green: 0.52, blue: 1.00, alpha: 1),
                    NSColor(calibratedRed: 0.55, green: 0.26, blue: 0.92, alpha: 1))
        case .extractAll:
            return (NSColor(calibratedRed: 1.00, green: 0.72, blue: 0.30, alpha: 1),
                    NSColor(calibratedRed: 0.96, green: 0.50, blue: 0.10, alpha: 1))
        case .delete:
            return (NSColor(calibratedRed: 1.00, green: 0.48, blue: 0.48, alpha: 1),
                    NSColor(calibratedRed: 0.88, green: 0.20, blue: 0.22, alpha: 1))
        case .clean:
            return (NSColor(calibratedRed: 0.36, green: 0.84, blue: 0.80, alpha: 1),
                    NSColor(calibratedRed: 0.08, green: 0.62, blue: 0.62, alpha: 1))
        }
    }
}

enum ToolbarIconRenderer {
    /// 画一个彩色圆形底 + 白色 SF Symbol 的工具栏图标。
    static func circleIcon(symbol: String, top: NSColor, bottom: NSColor, size: CGFloat = 42) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        let rect = NSRect(x: 0, y: 0, width: size, height: size)
        let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5))
        if let gradient = NSGradient(starting: top, ending: bottom) {
            gradient.draw(in: circle, angle: -90)
        }
        // 顶部高光
        NSGraphicsContext.saveGraphicsState()
        circle.addClip()
        let highlight = NSBezierPath(ovalIn: NSRect(x: size * 0.12, y: size * 0.52, width: size * 0.76, height: size * 0.62))
        NSColor.white.withAlphaComponent(0.16).setFill()
        highlight.fill()
        NSGraphicsContext.restoreGraphicsState()

        if let base = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: size * 0.42, weight: .semibold)
            let palette = NSImage.SymbolConfiguration(paletteColors: [.white])
            let styled = base.withSymbolConfiguration(config)?.withSymbolConfiguration(palette) ?? base
            let s = styled.size
            let target = NSRect(x: (size - s.width) / 2, y: (size - s.height) / 2, width: s.width, height: s.height)
            styled.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1)
        }
        image.unlockFocus()
        image.isTemplate = false
        return image
    }
}

/// 大图标 + 文字的工具栏按钮。
final class BigToolbarButton: NSView {
    private let button = NSButton()
    private let label = NSTextField(labelWithString: "")
    private let action: ToolbarAction
    var onClick: ((ToolbarAction) -> Void)?
    private var hovered = false
    private var trackingArea: NSTrackingArea?

    var isEnabled: Bool = true {
        didSet {
            button.isEnabled = isEnabled
            label.textColor = isEnabled ? .labelColor : .disabledControlTextColor
            alphaValue = isEnabled ? 1.0 : 0.45
        }
    }

    init(action: ToolbarAction) {
        self.action = action
        super.init(frame: NSRect(x: 0, y: 0, width: 70, height: 72))
        wantsLayer = true
        layer?.cornerRadius = 10

        let icon = ToolbarIconRenderer.circleIcon(symbol: action.symbol, top: action.colors.0, bottom: action.colors.1)
        button.image = icon
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.imageScaling = .scaleNone
        button.target = self
        button.action = #selector(clicked)
        button.toolTip = action.tooltip
        button.setAccessibilityLabel(action.title)

        label.stringValue = action.title
        label.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        label.alignment = .center
        label.textColor = .labelColor

        addSubview(button)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        let w = bounds.width
        let iconSide: CGFloat = 42
        button.frame = NSRect(x: (w - iconSide) / 2, y: 4, width: iconSide, height: iconSide)
        label.frame = NSRect(x: 0, y: bounds.height - 20, width: w, height: 16)
    }

    override var isFlipped: Bool { true }

    @objc private func clicked() {
        onClick?(action)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        hovered = true
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.07).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        layer?.backgroundColor = NSColor.clear.cgColor
    }
}

/// 顶部工具栏（含标题栏区域，配合 fullSizeContentView 使用）。
final class ToolbarView: NSView {
    let titleLabel = NSTextField(labelWithString: "7-Zip GUI")
    private let filterLabel = NSTextField(labelWithString: L("过滤器:"))
    let filterPopup = NSPopUpButton()
    let viewSegment = NSSegmentedControl()
    let previewButton = NSButton()

    private var buttons: [ToolbarAction: BigToolbarButton] = [:]
    var onAction: ((ToolbarAction) -> Void)?
    var onFilterChange: ((Int) -> Void)?
    var onViewModeChange: ((Int) -> Void)?
    var onTogglePreview: (() -> Void)?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true

        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.alignment = .center
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.textColor = .labelColor
        addSubview(titleLabel)

        for action in ToolbarAction.allCases {
            let b = BigToolbarButton(action: action)
            b.onClick = { [weak self] act in self?.onAction?(act) }
            buttons[action] = b
            addSubview(b)
        }

        filterLabel.font = NSFont.systemFont(ofSize: 12)
        filterLabel.textColor = .labelColor
        addSubview(filterLabel)

        filterPopup.controlSize = .small
        filterPopup.font = NSFont.systemFont(ofSize: 12)
        filterPopup.addItems(withTitles: ArchiveFilter.allCases.map(\.title))
        filterPopup.target = self
        filterPopup.action = #selector(filterChanged)
        filterPopup.toolTip = L("按文件类型过滤列表（%@ – %@）", String(describing: Shortcuts.filter(0).display), String(describing: Shortcuts.filter(ArchiveFilter.allCases.count - 1).display))
        addSubview(filterPopup)

        viewSegment.segmentCount = 2
        viewSegment.trackingMode = .selectOne
        viewSegment.segmentStyle = .rounded
        viewSegment.setImage(NSImage(systemSymbolName: "list.bullet", accessibilityDescription: L("列表")), forSegment: 0)
        viewSegment.setImage(NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: L("网格")), forSegment: 1)
        viewSegment.setToolTip(L("列表视图（%@）", String(describing: Shortcuts.listView.display)), forSegment: 0)
        viewSegment.setToolTip(L("网格视图（%@）", String(describing: Shortcuts.gridView.display)), forSegment: 1)
        viewSegment.selectedSegment = 0
        viewSegment.target = self
        viewSegment.action = #selector(viewModeChanged)
        viewSegment.controlSize = .small
        addSubview(viewSegment)

        previewButton.isBordered = false
        previewButton.bezelStyle = .regularSquare
        previewButton.image = NSImage(systemSymbolName: "eye", accessibilityDescription: L("预览"))
        previewButton.contentTintColor = .controlAccentColor
        previewButton.toolTip = L("显示或隐藏预览面板（%@）", Shortcuts.togglePreview.display)
        previewButton.setAccessibilityLabel(L("显示或隐藏预览面板"))
        previewButton.target = self
        previewButton.action = #selector(previewClicked)
        addSubview(previewButton)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func filterChanged() {
        onFilterChange?(filterPopup.indexOfSelectedItem)
    }

    @objc private func viewModeChanged() {
        onViewModeChange?(viewSegment.selectedSegment)
    }

    @objc private func previewClicked() {
        onTogglePreview?()
    }

    func setEnabled(_ enabled: Bool) {
        for (_, b) in buttons { b.isEnabled = enabled }
        filterPopup.isEnabled = enabled
        viewSegment.isEnabled = enabled
        previewButton.isEnabled = enabled
    }

    func setPreviewShown(_ shown: Bool) {
        previewButton.image = NSImage(systemSymbolName: shown ? "eye" : "eye.slash", accessibilityDescription: L("预览"))
        previewButton.contentTintColor = shown ? .controlAccentColor : .secondaryLabelColor
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        titleLabel.frame = NSRect(x: 80, y: 5, width: w - 160, height: 18)

        var x: CGFloat = 14
        for action in ToolbarAction.allCases {
            if let b = buttons[action] {
                b.frame = NSRect(x: x, y: 26, width: 70, height: 72)
                x += 72
            }
        }

        // 右侧控件组，从右往左排布
        var right = w - 16
        let previewSize: CGFloat = 28
        previewButton.frame = NSRect(x: right - previewSize, y: 50, width: previewSize, height: 24)
        right -= previewSize + 10
        viewSegment.frame = NSRect(x: right - 64, y: 49, width: 64, height: 26)
        right -= 64 + 12
        let popupWidth: CGFloat = 96
        filterPopup.frame = NSRect(x: right - popupWidth, y: 49, width: popupWidth, height: 26)
        right -= popupWidth + 6
        let labelWidth = filterLabel.intrinsicContentSize.width
        filterLabel.frame = NSRect(x: right - labelWidth, y: 53, width: labelWidth, height: 16)
    }
}
