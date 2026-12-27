import AppKit

// 可聚焦控件的公共配置（NSButton / NSPopUpButton / NSSlider / NSStepper 基类不同，无法共享父类）。
@MainActor
enum FocusableSupport {
    static func configure(_ control: NSControl) {
        control.focusRingType = .none
        control.refusesFirstResponder = false
    }

    static func focusStateChanged(_ view: NSView) {
        view.needsDisplay = true
    }
}

/// 绘制统一的键盘焦点环（系统「全键盘控制」关闭时也能看清当前焦点）。
@MainActor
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
        FocusableSupport.configure(self)
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        FocusableSupport.focusStateChanged(self)
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        FocusableSupport.focusStateChanged(self)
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
        FocusableSupport.configure(self)
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        FocusableSupport.focusStateChanged(self)
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        FocusableSupport.focusStateChanged(self)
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
        FocusableSupport.configure(self)
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        FocusableSupport.focusStateChanged(self)
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        FocusableSupport.focusStateChanged(self)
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
        FocusableSupport.configure(self)
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        FocusableSupport.focusStateChanged(self)
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        FocusableSupport.focusStateChanged(self)
        return ok
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        FocusRing.draw(in: self)
    }
}

