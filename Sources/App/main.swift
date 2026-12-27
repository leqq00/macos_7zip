import AppKit

// 正式应用入口：仅启动 GUI。自测与离屏截图工具在独立的测试二进制中（Tests/）。
// 顶层代码由主线程执行，但编译器将其视为 nonisolated；用 assumeIsolated 显式声明主 Actor 归属。
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}
