import AppKit

// 独立测试 / 截图工具入口：编译为 build/bin/7ZipGUI-tests，不编进正式 App。
// 用法：
//   ｜7ZipGUI-tests --selftest              运行全部自测
//   ｜7ZipGUI-tests --snapshot <archive|-> <out.png> [文件名关键字]
MainActor.assumeIsolated {
    let arguments = CommandLine.arguments
    if arguments.contains("--selftest") {
        exit(SelfTest.run() ? 0 : 1)
    }
    if let idx = arguments.firstIndex(of: "--snapshot"), idx + 1 < arguments.count {
        let archive = arguments[idx + 1]
        let output = arguments.count > idx + 2 ? arguments[idx + 2] : "snapshot.png"
        let preferred = arguments.count > idx + 3 ? arguments[idx + 3] : nil
        exit(SnapshotTool.run(archivePath: archive, outputPath: output, preferring: preferred))
    }
    fputs("用法：7ZipGUI-tests --selftest | --snapshot <archive|-> <out.png> [关键字]\n", stderr)
    exit(2)
}
