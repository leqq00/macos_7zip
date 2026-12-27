import Foundation

/// 官方 7-Zip 26.06 命令行版（7zz，arm64）的进程封装核心。
/// 列表 / 解压 / 压缩等具体操作拆分在 `SevenZipList.swift` 与 `SevenZipOperations.swift`。
/// 线程安全说明：`binaryURL` 与 `binaryExists` 只读；wrapped tar 缓存、已识别 tar 路径均由 `cacheLock` 保护，
/// 其余计算为每次调用的局部状态，因此可显式声明为 @unchecked Sendable。
final class SevenZip: @unchecked Sendable {
    static let shared = SevenZip()

    let binaryURL: URL

    init() {
        // 仅开发/测试构建允许通过环境变量指定其他 7zz；正式构建只信任应用内置二进制，
        // 避免外部环境变量或 /usr/local/bin 下的同名程序劫持压缩引擎。
        #if SELFTEST || DEBUG
        if let override = ProcessInfo.processInfo.environment["ZIP7_7ZZ_PATH"],
           FileManager.default.isExecutableFile(atPath: override) {
            binaryURL = URL(fileURLWithPath: override)
            return
        }
        #endif
        if let res = Bundle.main.resourceURL?.appendingPathComponent("bin/7zz"),
           FileManager.default.isExecutableFile(atPath: res.path) {
            binaryURL = res
            return
        }
        #if SELFTEST || DEBUG
        if let exe = Bundle.main.executableURL {
            // 开发态（未打包成 .app 的命令行二进制）：依次尝试可执行文件旁与项目根的 Resources/bin/7zz
            let candidates = [
                exe.deletingLastPathComponent().appendingPathComponent("Resources/bin/7zz"),
                exe.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/bin/7zz"),
            ]
            if let hit = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) {
                binaryURL = hit
                return
            }
        }
        #endif
        binaryURL = Bundle.main.resourceURL?.appendingPathComponent("bin/7zz")
            ?? URL(fileURLWithPath: "/nonexistent/7zz")
    }

    var binaryExists: Bool {
        FileManager.default.isExecutableFile(atPath: binaryURL.path)
    }

    // MARK: - wrapped tar 缓存状态（实现见 SevenZipList.swift）

    struct WrappedTarCacheEntry: Sendable {
        let mtime: Date
        let size: Int64
        let tar: URL
    }

    var wrappedTarCache: [String: WrappedTarCacheEntry] = [:]
    var wrappedTarOrder: [String] = []
    /// 列表阶段识别出的「未使用标准复合后缀但内容为 tar 包裹」的路径，供后续解压/预览复用。
    var detectedWrappedTarPaths: Set<String> = []
    let cacheLock = NSLock()
    let maxWrappedTarCacheCount = 3

    // MARK: - 底层进程执行

    struct RunOutcome: Sendable {
        var exitCode: Int32
        var terminationReason: Process.TerminationReason
        var stdout: String
        var stderr: String
        var data: Data
        var output: String { stdout + stderr }
        /// 被信号终止（例如取消操作时调用 terminate()）同样视为用户取消。
        var wasTerminatedBySignal: Bool { terminationReason == .uncaughtSignal }
    }

    @discardableResult
    func run(_ args: [String], currentDirectory: URL? = nil, onOutput: ((Data) -> Void)? = nil,
             register: ((Process) -> Void)? = nil) throws -> RunOutcome {
        guard binaryExists else { throw SevenZipError.toolNotFound }
        let process = Process()
        process.executableURL = binaryURL
        process.arguments = args
        if let cwd = currentDirectory { process.currentDirectoryURL = cwd }
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        let outputLock = NSLock()
        let buffer = LockedBox((out: Data(), err: Data()))
        let boxedOnOutput = onOutput.map { UncheckedSendableBox(value: $0) }
        let group = DispatchGroup()

        // 两个读取线程共享同一 Sendable 闭包：字节缓冲由 LockedBox 互斥，进度回调由 outputLock 串行。
        let pump: @Sendable (FileHandle, Bool) -> Void = { handle, isErr in
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                buffer.withLock { state in
                    if isErr { state.err.append(chunk) } else { state.out.append(chunk) }
                }
                if let onOutput = boxedOnOutput?.value {
                    outputLock.lock()
                    onOutput(chunk)
                    outputLock.unlock()
                }
            }
            try? handle.close()
        }

        // 先启动进程再启动读取线程：启动失败时不会留下阻塞在管道上的线程与文件描述符
        do {
            try process.run()
        } catch {
            throw SevenZipError.failed(code: -1, message: error.localizedDescription)
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            pump(outPipe.fileHandleForReading, false)
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            pump(errPipe.fileHandleForReading, true)
            group.leave()
        }
        register?(process)
        process.waitUntilExit()
        group.wait()

        let (out, err) = buffer.withLock { ($0.out, $0.err) }
        return RunOutcome(exitCode: process.terminationStatus,
                          terminationReason: process.terminationReason,
                          stdout: String(decoding: out, as: UTF8.self),
                          stderr: String(decoding: err, as: UTF8.self),
                          data: out)
    }

    /// 带 `-bsp1` 进度解析地执行 7zz，并把失败统一映射为 `SevenZipError`。
    /// 两段式压缩（先 tar 后压缩器）用 `progressOffset` / `progressScale` 把两段进度拼成 0–100。
    @discardableResult
    func runWithProgress(_ args: [String], currentDirectory: URL? = nil,
                         progressOffset: Double = 0, progressScale: Double = 1,
                         includeFileName: Bool = true,
                         onProgress: ((ProgressUpdate) -> Void)? = nil,
                         register: ((Process) -> Void)? = nil) throws -> RunOutcome {
        let parser = ProgressParser()
        let res = try run(args, currentDirectory: currentDirectory, onOutput: { data in
            guard let update = parser.feed(data), let onProgress else { return }
            let percent = update.percent.map { progressOffset + $0 * progressScale }
            onProgress(ProgressUpdate(percent: percent, currentFile: includeFileName ? update.currentFile : nil))
        }, register: register)
        try check(res)
        return res
    }

    /// 7zz 输出中的密码问题特征串（实现位于 SevenZipError.swift，供列表解析器与快速查看扩展共用）。
    /// 7zz 没有独立的「密码错误」退出码（统一为 2），因此密码识别仍需结合输出文本。
    static func outputIndicatesPasswordIssue(_ output: String) -> Bool {
        sevenZipOutputIndicatesPasswordIssue(output)
    }

    /// 把失败的 7zz 执行结果映射为统一错误：取消 / 密码错误 / 其他失败。
    /// 7zz 退出码约定：0 成功、1 警告、2 致命错误、7 命令行错误、8 内存不足、255 用户中止。
    func mapFailure(_ res: RunOutcome, allowWarning: Bool = true) -> SevenZipError? {
        if res.exitCode == 0 { return nil }
        if allowWarning && res.exitCode == 1 { return nil }
        // 7zz 在需要密码却没有输入时会以 255 + "Break signaled" 退出，必须先识别密码问题，不能误判为取消
        if SevenZip.outputIndicatesPasswordIssue(res.output) { return .wrongPassword }
        if res.wasTerminatedBySignal || res.exitCode == 255 || res.output.contains("Break signaled") {
            return .cancelled
        }
        // 其余按 7zz 退出码约定（2 致命错误 / 7 命令行错误 / 8 内存不足等）统一为失败
        return .failed(code: res.exitCode, message: cleanError(res.output))
    }

    func check(_ res: RunOutcome, allowWarning: Bool = true) throws {
        if let error = mapFailure(res, allowWarning: allowWarning) { throw error }
    }

    func cleanError(_ output: String) -> String {
        let lines = output.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).map { String($0).trimmingCharacters(in: .whitespaces) }
        let wanted = lines.filter { line in
            let lower = line.lowercased()
            return lower.contains("error") || lower.contains("can not") || lower.contains("cannot") || lower.contains("wrong")
                || lower.contains("unsupported") || lower.contains("no such file") || lower.contains("access is denied")
        }
        if !wanted.isEmpty {
            var seen = Set<String>()
            let unique = wanted.filter { seen.insert($0).inserted }
            return unique.prefix(4).joined(separator: "；")
        }
        let meaningful = lines.filter { !$0.isEmpty && !$0.hasPrefix("7-Zip (z)") && !$0.hasPrefix("64-bit") && !$0.hasPrefix("--") && !$0.hasPrefix("Path =") && !$0.hasPrefix("Type =") && !$0.hasPrefix("Physical Size") && !$0.hasPrefix("Folders:") && !$0.hasPrefix("Files:") && !$0.hasPrefix("Size:") && !$0.hasPrefix("Compressed:") }
        return meaningful.suffix(3).joined(separator: "；")
    }
}
