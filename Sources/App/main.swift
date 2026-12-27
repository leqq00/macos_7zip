import AppKit

let arguments = CommandLine.arguments

// 自测模式：不启动 GUI，直接验证 7zz 封装的核心功能
if arguments.contains("--selftest") {
    exit(SelfTest.run() ? 0 : 1)
}

// 截图模式：加载压缩包并渲染主窗口为 PNG（用于无屏幕录制权限时检查界面）
if let idx = arguments.firstIndex(of: "--snapshot"), idx + 1 < arguments.count {
    let archive = arguments[idx + 1]
    let output = arguments.count > idx + 2 ? arguments[idx + 2] : "snapshot.png"
    let preferred = arguments.count > idx + 3 ? arguments[idx + 3] : nil
    exit(SnapshotTool.run(archivePath: archive, outputPath: output, preferring: preferred))
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
