import AppKit

// 正式应用入口：仅启动 GUI。自测与离屏截图工具在独立的测试二进制中（Tests/）。
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
