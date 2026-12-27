import Foundation

/// 一次进度更新。
struct ProgressUpdate {
    var percent: Double?
    var currentFile: String?
}

/// 解析 7zz `-bsp1` 的输出（用退格符刷新的百分比 + 当前文件名）。
final class ProgressParser {
    private var raw = Data()
    private var lastPercent: Double = -1
    private var lastFile: String?
    // 7zz 的进度格式形如 " 21% + 文件名"（前面可能跟退格/空白，用于覆盖上一行），或单独一个 "  0%" 后跟退格/换行；
    // 只把这两种形态当作进度标记，避免把普通文本/文件名中的 "50%" 之类误识别成新的进度。
    private static let regex = try! NSRegularExpression(
        pattern: "(?:^|[ \\t\\x08\\r])([0-9]{1,3})%(?: +([+\\-UR]) ?([^\\n\\x08]{0,200})|(?=[ \\t]*(?:\\x08|\\n|$)))",
        options: [.anchorsMatchLines])

    func feed(_ data: Data) -> ProgressUpdate? {
        raw.append(data)
        if raw.count > 16384 {
            raw = raw.suffix(8192)
        }
        let text = String(decoding: raw, as: UTF8.self)
        let ns = text as NSString
        let matches = ProgressParser.regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard let last = matches.last else { return nil }
        guard let pctRange = Range(last.range(at: 1), in: text) else { return nil }
        let pct = Double(text[pctRange]) ?? 0
        var file: String?
        if last.range(at: 3).location != NSNotFound, let r = Range(last.range(at: 3), in: text) {
            var rest = String(text[r])
            // 去掉退格覆盖残留
            rest = rest.replacingOccurrences(of: "\u{08}", with: "")
            rest = rest.trimmingCharacters(in: .whitespacesAndNewlines)
            if !rest.isEmpty { file = rest }
        }
        if pct == lastPercent && (file == nil || file == lastFile) { return nil }
        if let f = file { lastFile = f }
        lastPercent = pct
        return ProgressUpdate(percent: pct, currentFile: file ?? lastFile)
    }
}

/// 官方 7-Zip 26.06 命令行版（7zz，arm64）的封装。
final class SevenZip {
    static let shared = SevenZip()

    let binaryURL: URL

    init() {
        if let override = ProcessInfo.processInfo.environment["ZIP7_7ZZ_PATH"],
           FileManager.default.isExecutableFile(atPath: override) {
            binaryURL = URL(fileURLWithPath: override)
        } else if let res = Bundle.main.resourceURL?.appendingPathComponent("bin/7zz"),
                  FileManager.default.isExecutableFile(atPath: res.path) {
            binaryURL = res
        } else if let exe = Bundle.main.executableURL {
            // 开发态（未打包成 .app 的命令行二进制）：可执行文件旁的 Resources/bin/7zz
            let candidate = exe.deletingLastPathComponent().appendingPathComponent("Resources/bin/7zz")
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                binaryURL = candidate
            } else {
                binaryURL = URL(fileURLWithPath: "/usr/local/bin/7zz")
            }
        } else {
            binaryURL = URL(fileURLWithPath: "/usr/local/bin/7zz")
        }
    }

    private var binaryExists: Bool {
        FileManager.default.isExecutableFile(atPath: binaryURL.path)
    }

    // MARK: - tar.gz / tar.bz2 / tar.xz 透明处理

    private struct WrappedTarCacheEntry {
        let mtime: Date
        let size: Int64
        let tar: URL
    }

    private var wrappedTarCache: [String: WrappedTarCacheEntry] = [:]
    private let cacheLock = NSLock()

    private var wrappedTarCacheDir: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("7zipgui-cache", isDirectory: true)
    }

    /// 清理本进程创建的临时 tar 文件（应用退出时调用，避免大包长期占用临时目录）。
    func clearTemporaryCache() {
        cacheLock.lock()
        let urls = wrappedTarCache.values.map(\.tar)
        wrappedTarCache.removeAll()
        cacheLock.unlock()
        for url in urls { try? FileManager.default.removeItem(at: url) }
    }

    /// 清理上次运行遗留的临时 tar（启动时调用；保留最近 24 小时内的文件，避免误删其他实例正在使用的缓存）。
    func purgeStaleCache(olderThan seconds: TimeInterval = 24 * 3600) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: wrappedTarCacheDir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let cutoff = Date().addingTimeInterval(-seconds)
        for item in items where item.pathExtension.lowercased() == "tar" {
            let modified = (try? item.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if modified < cutoff { try? fm.removeItem(at: item) }
        }
    }

    /// 是否为 gzip/bzip2/xz/zstd 包裹的 tar（纯判定，不触发解包；后缀表与快速查看扩展共用）。
    private func isWrappedTar(_ archive: URL) -> Bool {
        if ArchiveNaming.isWrappedTarFile(archive) { return true }
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return wrappedTarCache[archive.path] != nil
    }

    /// 若压缩包是 gzip/bzip2/xz/zstd 包裹的 tar（如 .tar.gz），返回解包后的临时 tar 文件；否则返回 nil。
    /// 只在真正需要读写内部 tar 时才调用，避免拒绝修改等场景触发无谓的整包解包。
    private func innerTarURL(for archive: URL) -> URL? {
        guard isWrappedTar(archive) else { return nil }
        return try? innerTar(for: archive)
    }

    private func isTarWrappedInfo(_ info: ArchiveInfo) -> Bool {
        guard ["gzip", "bzip2", "xz", "zstd"].contains(info.format.lowercased()) else { return false }
        let real = info.allNodes.filter { !$0.isSynthetic }
        guard real.count == 1, let only = real.first, !only.isDirectory else { return false }
        return only.name.lowercased().hasSuffix(".tar")
    }

    /// 解压外层压缩，把内部的 tar 流式写到临时文件。
    private func innerTar(for archive: URL) throws -> URL {
        let attrs = try? FileManager.default.attributesOfItem(atPath: archive.path)
        let mtime = (attrs?[.modificationDate] as? Date) ?? Date.distantPast
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        cacheLock.lock()
        if let cached = wrappedTarCache[archive.path], cached.mtime == mtime, cached.size == size,
           FileManager.default.fileExists(atPath: cached.tar.path) {
            cacheLock.unlock()
            return cached.tar
        }
        cacheLock.unlock()

        let dir = wrappedTarCacheDir
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tarURL = dir.appendingPathComponent(UUID().uuidString + ".tar")
        do {
            try streamExtractToFile(archive: archive, destination: tarURL)
        } catch {
            try? FileManager.default.removeItem(at: tarURL)
            throw error
        }
        var replaced: URL?
        var result = tarURL
        cacheLock.lock()
        if let cached = wrappedTarCache[archive.path], cached.mtime == mtime, cached.size == size,
           FileManager.default.fileExists(atPath: cached.tar.path) {
            // 另一个线程已为同一版本生成缓存，丢弃本次重复产物
            result = cached.tar
        } else {
            replaced = wrappedTarCache[archive.path]?.tar
            wrappedTarCache[archive.path] = WrappedTarCacheEntry(mtime: mtime, size: size, tar: tarURL)
        }
        cacheLock.unlock()
        if result != tarURL { try? FileManager.default.removeItem(at: tarURL) }
        if let replaced, replaced != result { try? FileManager.default.removeItem(at: replaced) }
        return result
    }

    private func streamExtractToFile(archive: URL, destination: URL) throws {
        guard binaryExists else { throw SevenZipError.toolNotFound }
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw SevenZipError.failed(code: -1, message: "无法创建临时缓存文件")
        }
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }
        let process = Process()
        process.executableURL = binaryURL
        process.arguments = ["x", "-so", "-sccUTF-8", "-y", archive.path]
        process.standardOutput = handle
        let errPipe = Pipe()
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch {
            throw SevenZipError.failed(code: -1, message: error.localizedDescription)
        }
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let message = cleanError(String(decoding: errData, as: UTF8.self))
            throw SevenZipError.failed(code: process.terminationStatus, message: message)
        }
    }

    // MARK: - 底层进程执行

    struct RunOutcome {
        var exitCode: Int32
        var stdout: String
        var stderr: String
        var data: Data
        var output: String { stdout + stderr }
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

        let lock = NSLock()
        let outputLock = NSLock()
        var outData = Data()
        var errData = Data()
        let group = DispatchGroup()

        func pump(_ handle: FileHandle, isErr: Bool) {
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                lock.lock()
                if isErr { errData.append(chunk) } else { outData.append(chunk) }
                lock.unlock()
                if let onOutput {
                    // stdout/stderr 两个读取线程串行回调，保证 ProgressParser 与进度回调没有数据竞争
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
            pump(outPipe.fileHandleForReading, isErr: false)
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            pump(errPipe.fileHandleForReading, isErr: true)
            group.leave()
        }
        register?(process)
        process.waitUntilExit()
        group.wait()

        lock.lock()
        let out = outData
        let err = errData
        lock.unlock()
        return RunOutcome(exitCode: process.terminationStatus,
                          stdout: String(decoding: out, as: UTF8.self),
                          stderr: String(decoding: err, as: UTF8.self),
                          data: out)
    }

    /// 带 `-bsp1` 进度解析地执行 7zz，并把失败统一映射为 `SevenZipError`。
    /// 两段式压缩（先 tar 后压缩器）用 `progressOffset` / `progressScale` 把两段进度拼成 0–100。
    @discardableResult
    private func runWithProgress(_ args: [String], currentDirectory: URL? = nil,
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

    /// 7zz 输出中的密码问题特征串（各命令提示略有差异，统一在这里维护）。
    private static func outputIndicatesPasswordIssue(_ output: String) -> Bool {
        output.contains("Wrong password") || output.contains("Headers Error")
            || output.contains("Enter password") || output.contains("Can not open encrypted archive")
    }

    /// 把失败的 7zz 执行结果映射为统一错误：取消 / 密码错误 / 其他失败。
    private func mapFailure(_ res: RunOutcome, allowWarning: Bool = true) -> SevenZipError? {
        if res.exitCode == 0 { return nil }
        if allowWarning && res.exitCode == 1 { return nil }
        // 7zz 在需要密码却没有输入时会以 255 + "Break signaled" 退出，必须先识别密码问题，不能误判为取消
        if SevenZip.outputIndicatesPasswordIssue(res.output) { return .wrongPassword }
        if res.exitCode == 255 || res.output.contains("Break signaled") { return .cancelled }
        return .failed(code: res.exitCode, message: cleanError(res.output))
    }

    private func check(_ res: RunOutcome, allowWarning: Bool = true) throws {
        if let error = mapFailure(res, allowWarning: allowWarning) { throw error }
    }

    private func cleanError(_ output: String) -> String {
        let lines = output.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).map { String($0).trimmingCharacters(in: .whitespaces) }
        let wanted = lines.filter { line in
            let lower = line.lowercased()
            return lower.contains("error") || lower.contains("can not") || lower.contains("cannot") || lower.contains("wrong")
                || lower.contains("unsupported") || lower.contains("no such file") || lower.contains("access is denied")
        }
        if !wanted.isEmpty {
            return Array(NSOrderedSet(array: wanted).array as? [String] ?? wanted).prefix(4).joined(separator: "；")
        }
        let meaningful = lines.filter { !$0.isEmpty && !$0.hasPrefix("7-Zip (z)") && !$0.hasPrefix("64-bit") && !$0.hasPrefix("--") && !$0.hasPrefix("Path =") && !$0.hasPrefix("Type =") && !$0.hasPrefix("Physical Size") && !$0.hasPrefix("Folders:") && !$0.hasPrefix("Files:") && !$0.hasPrefix("Size:") && !$0.hasPrefix("Compressed:") }
        return meaningful.suffix(3).joined(separator: "；")
    }

    // MARK: - 列表

    /// 列出压缩包内容。密码错误/需要密码时抛出 `SevenZipError.passwordRequired`。
    func list(archive: URL, password: String? = nil) throws -> ArchiveInfo {
        var args = ["l", "-slt", "-sccUTF-8"]
        if let password, !password.isEmpty { args.append("-p\(password)") }
        args.append(archive.path)
        let res = try run(args)
        if res.exitCode != 0 {
            // 列表命令把密码问题（包括加密文件头）统一报为「需要密码」，由调用方决定是否提示输入
            if SevenZip.outputIndicatesPasswordIssue(res.output) { throw SevenZipError.passwordRequired }
            throw mapFailure(res, allowWarning: false) ?? SevenZipError.failed(code: res.exitCode, message: cleanError(res.output))
        }
        let info = try parseList(res.stdout, archive: archive, fallbackName: singleStreamEntryName(for: archive))
        // tar.gz / tar.bz2 / tar.xz / tar.zst 等：按后缀直接透明展开内部 tar，让界面直接展示真实文件。
        // 不能只依赖外层 7zz 列表：xz/bzip2/zstd 单流压缩不保存内部文件名，7zz 的 -slt 输出没有 Path 条目。
        if ArchiveNaming.isWrappedTarFile(archive) || isTarWrappedInfo(info), let tar = try? innerTar(for: archive) {
            let innerRes = try run(["l", "-slt", "-sccUTF-8", tar.path])
            if innerRes.exitCode == 0, let inner = try? parseList(innerRes.stdout, archive: tar) {
                let format = ArchiveNaming.wrappedTarFormat(forFileName: archive.lastPathComponent) ?? "tar"
                let fileSize = (try? FileManager.default.attributesOfItem(atPath: archive.path)[.size] as? NSNumber)?.int64Value ?? 0
                return ArchiveInfo(url: archive, format: format, physicalSize: info.physicalSize > 0 ? info.physicalSize : fileSize,
                                   roots: inner.roots, allNodes: inner.allNodes, fileCount: inner.fileCount,
                                   folderCount: inner.folderCount, junkCount: inner.junkCount, totalSize: inner.totalSize,
                                   hasEncryptedEntries: false, solid: false, method: inner.method)
            }
        }
        return info
    }

    /// 单文件流式压缩（.bz2 / .xz / .zst / .lzma 等）不保存内部文件名，7zz 列表里没有 Path 字段；
    /// 与 7zz 对 gzip 的处理一致，用外层文件名去掉最后一个扩展名作为条目名。
    private func singleStreamEntryName(for archive: URL) -> String {
        let name = archive.lastPathComponent
        let base = (name as NSString).deletingPathExtension
        return base.isEmpty ? name : base
    }

    func parseList(_ output: String, archive: URL, fallbackName: String? = nil) throws -> ArchiveInfo {
        let rawLines = output.split(separator: "\n", omittingEmptySubsequences: false).map {
            String($0).replacingOccurrences(of: "\r", with: "")
        }
        var header: [String: String] = [:]
        var entryDicts: [[String: String]] = []
        var state = 0 // 0 起始 / 1 头部 / 2 条目
        var current: [String: String]?
        var foundSeparator = false
        for line in rawLines {
            if state < 2 {
                if line == "--" { state = 1; continue }
                if line == "----------" { state = 2; foundSeparator = true; continue }
                if state == 1, let r = line.range(of: " = ") {
                    header[String(line[..<r.lowerBound])] = String(line[r.upperBound...])
                }
            } else {
                if line.trimmingCharacters(in: .whitespaces).isEmpty {
                    if let c = current, !c.isEmpty { entryDicts.append(c); current = nil }
                } else if let r = line.range(of: " = ") {
                    if current == nil { current = [:] }
                    current![String(line[..<r.lowerBound])] = String(line[r.upperBound...])
                }
            }
        }
        if let c = current, !c.isEmpty { entryDicts.append(c) }
        if !foundSeparator {
            if SevenZip.outputIndicatesPasswordIssue(output) {
                throw SevenZipError.passwordRequired
            }
            throw SevenZipError.failed(code: 2, message: "无法解析压缩包列表")
        }

        var entries: [(key: String, node: ArchiveNode)] = []
        for d in entryDicts {
            var rawPath = d["Path"] ?? ""
            if rawPath.isEmpty { rawPath = fallbackName ?? "" }
            guard !rawPath.isEmpty else { continue }
            let comps = ArchiveNaming.normalizedComponents(rawPath)
            if comps.isEmpty { continue }
            let key = comps.joined(separator: "/")
            let attrs = d["Attributes"] ?? ""
            let isDir = d["Folder"] == "+" || attrs.hasPrefix("D")
            let size = Int64((d["Size"] ?? "0").trimmingCharacters(in: .whitespaces)) ?? 0
            let packed = Int64((d["Packed Size"] ?? "0").trimmingCharacters(in: .whitespaces)) ?? 0
            let modified = parseSevenZipDate(d["Modified"] ?? "")
            let encrypted = d["Encrypted"] == "+"
            var cleanPath = rawPath
            if cleanPath.hasSuffix("/") { cleanPath = String(cleanPath.dropLast()) }
            let node = ArchiveNode(path: cleanPath, name: comps.last!, size: isDir ? 0 : size,
                                   packedSize: packed, modified: modified, isDirectory: isDir,
                                   isEncrypted: encrypted, method: d["Method"] ?? "", crc: d["CRC"] ?? "",
                                   attributes: attrs, isSynthetic: false)
            entries.append((key, node))
        }

        let physical = Int64((header["Physical Size"] ?? "").trimmingCharacters(in: .whitespaces))
        let format = header["Type"] ?? archive.pathExtension
        return assembleArchiveInfo(url: archive, format: format, physicalSize: physical, entries: entries,
                                   headerEncrypted: header["Encrypted"] == "+", solid: header["Solid"] == "+",
                                   method: header["Method"] ?? "")
    }

    // MARK: - 解压

    /// 解压压缩包。`entries` 为 nil 或空表示全部解压；`destination` 不存在时会自动创建。
    @discardableResult
    func extract(archive: URL, entries: [String]? = nil, to destination: URL, password: String? = nil,
                 overwrite: OverwriteMode = .overwrite, onProgress: ((ProgressUpdate) -> Void)? = nil,
                 register: ((Process) -> Void)? = nil) throws -> String {
        try? FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let actualArchive = innerTarURL(for: archive) ?? archive
        var args = ["x", "-bsp1", "-sccUTF-8", "-bb0", "-y", overwrite.switchArg, "-o\(destination.path)"]
        if let password, !password.isEmpty { args.append("-p\(password)") }
        args.append(actualArchive.path)
        if let entries, !entries.isEmpty {
            // "--" 之后的参数一律按文件名解析，避免归档条目以 "-" 开头时被 7zz 当成开关（如 -p 导致整包提取）
            args.append("--")
            args.append(contentsOf: entries)
        }
        return try runWithProgress(args, onProgress: onProgress, register: register).output
    }

    /// 将压缩包内某个条目流式输出（用于预览）。
    func extractData(archive: URL, entry: String, password: String? = nil) throws -> Data {
        let actualArchive = innerTarURL(for: archive) ?? archive
        var args = ["x", "-so", "-sccUTF-8", "-y"]
        if let password, !password.isEmpty { args.append("-p\(password)") }
        args.append(actualArchive.path)
        args.append("--")
        args.append(entry)
        let res = try run(args)
        if let error = mapFailure(res, allowWarning: false) { throw error }
        return res.data
    }

    // MARK: - 压缩 / 追加

    /// 计算压缩时的工作目录与相对文件名（保证压缩包内路径干净）。
    func relativeItems(for sources: [URL]) -> (cwd: URL, names: [String]) {
        let urls = sources.map { $0.standardizedFileURL }
        guard let first = urls.first else { return (URL(fileURLWithPath: "/"), []) }
        if urls.count == 1 {
            return (first.deletingLastPathComponent(), [first.lastPathComponent])
        }
        var common = first.deletingLastPathComponent().pathComponents
        for u in urls.dropFirst() {
            let comps = u.deletingLastPathComponent().pathComponents
            var i = 0
            while i < common.count && i < comps.count && common[i] == comps[i] { i += 1 }
            common = Array(common.prefix(i))
        }
        if common.isEmpty { common = ["/"] }
        let cwd = URL(fileURLWithPath: NSString.path(withComponents: common))
        var names: [String] = []
        for u in urls {
            let rel = Array(u.pathComponents.dropFirst(common.count)).joined(separator: "/")
            if !rel.isEmpty { names.append(rel) }
        }
        // 去掉被其他项包含的子路径，避免重复打包
        let unique = names.filter { name in
            !names.contains { other in other != name && name.hasPrefix(other + "/") }
        }
        return (cwd, unique)
    }

    @discardableResult
    func add(archive: URL, sources: [URL], options: CompressionOptions,
             onProgress: ((ProgressUpdate) -> Void)? = nil,
             register: ((Process) -> Void)? = nil) throws -> String {
        let fm = FileManager.default
        let (cwd, names) = relativeItems(for: sources)
        guard !names.isEmpty else {
            throw SevenZipError.failed(code: -1, message: "没有可压缩的文件")
        }
        let existed = fm.fileExists(atPath: archive.path)
        try? fm.createDirectory(at: archive.deletingLastPathComponent(), withIntermediateDirectories: true)
        // 自定义排除规则统一转成 -xr! 递归参数，对任意层级目录生效
        let excludeArgs = options.excludeJunk ? CompressionExclusions.sevenZipArguments(for: options.excludePatterns) : []

        do {
            if let inner = options.format.innerTarType {
                // tar.gz / tar.bz2 / tar.xz：先打包 tar，再压缩（tar 阶段同样应用递归排除）
                let tmpDir = fm.temporaryDirectory.appendingPathComponent("7zipgui-tar-\(UUID().uuidString)")
                try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
                defer { try? fm.removeItem(at: tmpDir) }
                let tarURL = tmpDir.appendingPathComponent("archive.tar")
                let tarArgs = ["a", "-ttar", "-sccUTF-8", "-bsp1", "-bb0", "-y"] + excludeArgs + [tarURL.path, "--"] + names
                try runWithProgress(tarArgs, currentDirectory: cwd, progressScale: 0.5,
                                    onProgress: onProgress, register: register)

                var compArgs = ["a", "-t\(inner)", "-mx\(options.level)", "-sccUTF-8", "-bsp1", "-bb0", "-y"]
                if options.threads > 0 { compArgs.append("-mmt\(options.threads)") }
                compArgs.append(contentsOf: [archive.path, "--", tarURL.path])
                // 第二段只贡献压缩器进度，不显示内部 tar 的临时文件名
                let r2 = try runWithProgress(compArgs, currentDirectory: tmpDir, progressOffset: 50, progressScale: 0.5,
                                             includeFileName: false, onProgress: onProgress, register: register)
                return r2.output
            }

            var args = ["a", "-t\(options.format.typeName)", "-sccUTF-8", "-bsp1", "-bb0", "-y", "-mx\(options.level)"]
            args.append(options.threads > 0 ? "-mmt\(options.threads)" : "-mmt")
            if options.format.supportsEncryption, !options.password.isEmpty {
                args.append("-p\(options.password)")
                if options.format == .sevenZip, options.encryptNames { args.append("-mhe=on") }
                if options.format == .zip { args.append("-mem=AES256") }
            }
            if options.format.supportsSolid {
                args.append(options.solid ? "-ms=on" : "-ms=off")
            }
            if !options.volumeSize.isEmpty { args.append("-v\(options.volumeSize)") }
            args.append(contentsOf: excludeArgs)
            args.append(archive.path)
            // 源文件名以 "-" 开头（如 -mx=0、-xr!*）时不能当开关解析
            args.append("--")
            args.append(contentsOf: names)

            return try runWithProgress(args, currentDirectory: cwd, onProgress: onProgress, register: register).output
        } catch {
            // 原本不存在的目标，失败后清理残片（分卷时清理 .001 等）
            if !existed {
                try? fm.removeItem(at: archive)
                let dir = archive.deletingLastPathComponent()
                let prefix = archive.lastPathComponent + "."
                if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                    for item in items where item.lastPathComponent.hasPrefix(prefix) {
                        try? fm.removeItem(at: item)
                    }
                }
            }
            throw error
        }
    }

    // MARK: - 修改压缩包

    @discardableResult
    func deleteEntries(archive: URL, entries: [String], password: String? = nil,
                       onProgress: ((ProgressUpdate) -> Void)? = nil,
                       register: ((Process) -> Void)? = nil) throws -> String {
        guard !entries.isEmpty else { return "" }
        if isWrappedTar(archive) {
            throw SevenZipError.failed(code: -1, message: "该格式不支持修改压缩包内容")
        }
        var args = ["d", "-sccUTF-8", "-bsp1", "-bb0", "-y"]
        // 加密 7z（尤其是加密文件头）执行删除/重命名需要密码
        if let password, !password.isEmpty { args.append("-p\(password)") }
        args.append(archive.path)
        // 条目名可能以 "-" 开头（如 -p/out.txt），加 "--" 防止被 7zz 当开关（否则 d 无文件名会清空整个压缩包）
        args.append("--")
        args.append(contentsOf: entries)
        return try runWithProgress(args, onProgress: onProgress, register: register).output
    }

    @discardableResult
    func renameEntry(archive: URL, from: String, to: String, password: String? = nil) throws -> String {
        if isWrappedTar(archive) {
            throw SevenZipError.failed(code: -1, message: "该格式不支持修改压缩包内容")
        }
        var args = ["rn", "-sccUTF-8", "-y"]
        if let password, !password.isEmpty { args.append("-p\(password)") }
        args.append(archive.path)
        args.append("--")
        args.append(from)
        args.append(to)
        let res = try run(args)
        try check(res)
        return res.output
    }

    /// 校验压缩包（含密码正确性）。
    func test(archive: URL, password: String? = nil) -> Bool {
        var args = ["t", "-sccUTF-8", "-bd"]
        if let password, !password.isEmpty { args.append("-p\(password)") }
        args.append((innerTarURL(for: archive) ?? archive).path)
        guard let res = try? run(args) else { return false }
        return res.exitCode == 0
    }
}
