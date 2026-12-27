import AppKit

/// 排除规则多行编辑器（设置窗口与「自定义排除规则」弹窗共用）。
final class ExcludeRulesEditorView: NSView, NSTextViewDelegate {
    let textView = TabNavigatingTextView()
    /// 用户编辑或恢复默认后回调当前文本。
    var onTextChanged: ((String) -> Void)?

    init(patterns: [String], width: CGFloat, height: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        textView.frame = NSRect(x: 0, y: 0, width: width, height: height)
        textView.minSize = NSSize(width: 0, height: height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isRichText = false
        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainerInset = NSSize(width: 4, height: 4)
        textView.string = patterns.joined(separator: "\n")
        textView.delegate = self
        scroll.documentView = textView
        addSubview(scroll)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setPatterns(_ patterns: [String]) {
        textView.string = patterns.joined(separator: "\n")
        onTextChanged?(textView.string)
    }

    func textDidChange(_ notification: Notification) {
        onTextChanged?(textView.string)
    }
}

/// 「自定义排除规则」弹窗的多行编辑器容器（负责「恢复默认」按钮）。
@MainActor
final class ExcludeRulesPromptHelper: NSObject {
    let view = FlippedView()
    let editor: ExcludeRulesEditorView
    private let resetButton = FocusableButton(title: L("恢复默认"), target: nil, action: nil)

    init(patterns: [String]) {
        editor = ExcludeRulesEditorView(patterns: patterns, width: 380, height: 126)
        super.init()
        view.frame = NSRect(x: 0, y: 0, width: 380, height: 156)
        editor.frame = NSRect(x: 0, y: 0, width: 380, height: 126)
        view.addSubview(editor)

        resetButton.target = self
        resetButton.action = #selector(resetClicked)
        resetButton.bezelStyle = .rounded
        resetButton.controlSize = .small
        resetButton.font = NSFont.systemFont(ofSize: 12)
        resetButton.toolTip = L("恢复默认排除规则（Tab 切换焦点，空格触发）")
        resetButton.frame = NSRect(x: 0, y: 132, width: 88, height: 24)
        view.addSubview(resetButton)
    }

    /// 编辑器 Tab → 恢复默认 → 编辑器循环；确定 / 取消由回车 / Esc 触发。
    func installKeyLoop(in window: NSWindow) {
        KeyLoop.connect([editor.textView, resetButton], in: window, initial: editor.textView)
    }

    @objc private func resetClicked() {
        editor.setPatterns(CompressionExclusions.defaults)
    }
}
