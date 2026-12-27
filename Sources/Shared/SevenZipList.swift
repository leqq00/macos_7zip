import Foundation

// MARK: - 列表与 wrapped tar（tar.gz / tar.bz2 / tar.xz / tar.zst）透明处理

extension SevenZip {
    private var wrappedTarCacheDir: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("7zipgui-cache", isDirectory: true)
    }

    /// 清理本进程创建的临时 tar 文件（应用退出时调用，避免大包长期占用临时目录）。
    func clearTemporaryCache() {
        cacheLock.lock()
        let urls = wrappedTarCache.values.map(\.tar)
        wrappedTarCache.removeAll()
        wrappedTarOrder.removeAll()
        detectedWrappedTarPaths.removeAll()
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

    /// 是否为 gzip/bzip2/xz/zstd 包裹的 tar（标准复合后缀，或列表阶段已识别出的同内容文件）。
    func isWrappedTar(_ archive: URL) -> Bool {
        if ArchiveNaming.isWrappedTarFile(archive) { return true }
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return detectedWrappedTarPaths.contains(archive.path) || wrappedTarCache[archive.path] != nil
    }

    /// 若压缩包是 gzip/bzip2/xz/zstd 包裹的 tar（如 .tar.gz），返回解包后的临时 tar 文件；否则返回 nil。
    /// 只在真正需要读取内部 tar 时才调用，避免拒绝修改等场景触发无谓的整包解包。
    func innerTarURL(for archive: URL) -> URL? {
        guard isWrappedTar(archive) else { return nil }
        return try? innerTar(for: archive)
    }

    func isTarWrappedInfo(_ info: ArchiveInfo) -> Bool {
        guard ["gzip", "bzip2", "xz", "zstd"].contains(info.format.lowercased()) else { return false }
        let real = info.allNodes.filter { !$0.isSynthetic }
        guard real.count == 1, let only = real.first, !only.isDirectory else { return false }
        return only.name.lowercased().hasSuffix(".tar")
    }

    /// 解压外层压缩，把内部的 tar 流式写到临时文件。
    /// 缓存按压缩包路径 + mtime + size 失效，并按最近使用淘汰，避免长期运行占用过多临时磁盘。
    func innerTar(for archive: URL, force: Bool = false) throws -> URL {
        guard force || isWrappedTar(archive) else {
            throw SevenZipError.failed(code: -1, message: "不是 tar 包裹的压缩包")
        }
        let fm = FileManager.default
        let attrs = try? fm.attributesOfItem(atPath: archive.path)
        let mtime = (attrs?[.modificationDate] as? Date) ?? Date.distantPast
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        cacheLock.lock()
        if let cached = wrappedTarCache[archive.path], cached.mtime == mtime, cached.size == size,
           fm.fileExists(atPath: cached.tar.path) {
            cacheLock.unlock()
            return cached.tar
        }
        cacheLock.unlock()

        let dir = wrappedTarCacheDir
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let tarURL = dir.appendingPathComponent(UUID().uuidString + ".tar")
        do {
            try streamExtractToFile(archive: archive, destination: tarURL)
        } catch {
            try? fm.removeItem(at: tarURL)
            throw error
        }
        var result = tarURL
        var garbage: [URL] = []
        cacheLock.lock()
        if let cached = wrappedTarCache[archive.path], cached.mtime == mtime, cached.size == size,
           fm.fileExists(atPath: cached.tar.path) {
            // 另一个线程已为同一版本生成缓存，丢弃本次重复产物
            result = cached.tar
            garbage.append(tarURL)
        } else {
            if let old = wrappedTarCache[archive.path]?.tar, old != tarURL { garbage.append(old) }
            wrappedTarCache[archive.path] = WrappedTarCacheEntry(mtime: mtime, size: size, tar: tarURL)
            wrappedTarOrder.removeAll { $0 == archive.path }
            wrappedTarOrder.append(archive.path)
            // 最近使用淘汰：只保留最近 maxWrappedTarCacheCount 个解包结果
            while wrappedTarOrder.count > maxWrappedTarCacheCount {
                let victim = wrappedTarOrder.removeFirst()
                if let entry = wrappedTarCache.removeValue(forKey: victim), entry.tar != result {
                    garbage.append(entry.tar)
                }
            }
        }
        cacheLock.unlock()
        for url in garbage where url != result { try? fm.removeItem(at: url) }
        return result
    }

    func streamExtractToFile(archive: URL, destination: URL) throws {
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
        // 必须与进程并行读取 stderr：若等进程退出后再读，stderr 超过管道缓冲会死锁
        let group = DispatchGroup()
        let lock = NSLock()
        var errData = Data()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            lock.lock()
            errData = data
            lock.unlock()
            group.leave()
        }
        process.waitUntilExit()
        group.wait()
        if process.terminationStatus != 0 {
            lock.lock()
            let raw = errData
            lock.unlock()
            let message = cleanError(String(decoding: raw, as: UTF8.self))
            if process.terminationReason == .uncaughtSignal || process.terminationStatus == 255 {
                throw SevenZipError.cancelled
            }
            throw SevenZipError.failed(code: process.terminationStatus, message: message)
        }
    }

    // MARK: - 列表

    static let maxListEntries = ListParser.defaultMaxEntries

    /// 列出压缩包内容。密码错误/需要密码时抛出 `SevenZipError.passwordRequired`。
    /// 列表输出按行流式解析（不把完整 `-slt` 文本读入内存），条目数/单行长度超限时给出明确错误；
    /// `onProgress` 报告已解析条目数（节流约 100ms）。
    func list(archive: URL, password: String? = nil, onProgress: ((Int) -> Void)? = nil) throws -> ArchiveInfo {
        // 标准结尾的 tar 包裹（.tar.gz/.tgz/...）：先用进程内 libarchive 直接读取内部条目，
        // 避免列表时把整个 tar 解到临时目录（打开大包更快、不占双倍磁盘）。
        if ArchiveNaming.isWrappedTarFile(archive), let info = try? LibArchiveLister.list(archive: archive) {
            return info
        }
        var args = ["l", "-slt", "-sccUTF-8"]
        if let password, !password.isEmpty { args.append("-p\(password)") }
        args.append(archive.path)
        let info = try runListStreaming(args: args, archive: archive,
                                        fallbackName: singleStreamEntryName(for: archive),
                                        onProgress: onProgress, maxEntries: Self.maxListEntries)
        // 内容为 tar 包裹但文件名未使用标准复合后缀（如 data.gz）：识别后同样透明展开内部 tar。
        let detected = isTarWrappedInfo(info)
        if detected {
            cacheLock.lock()
            detectedWrappedTarPaths.insert(archive.path)
            cacheLock.unlock()
        }
        if ArchiveNaming.isWrappedTarFile(archive) || detected, let tar = try? innerTar(for: archive, force: detected) {
            let innerArgs = ["l", "-slt", "-sccUTF-8", tar.path]
            if let inner = try? runListStreaming(args: innerArgs, archive: tar, fallbackName: nil,
                                                 onProgress: nil, maxEntries: Self.maxListEntries) {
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
    func singleStreamEntryName(for archive: URL) -> String {
        let name = archive.lastPathComponent
        let base = (name as NSString).deletingPathExtension
        return base.isEmpty ? name : base
    }

    /// 启动 7zz 列表命令：stdout 在当前线程流式喂给 ListParser，stderr 在后台并发读取；
    /// stdout/stderr 仅保留有界诊断文本（各 64KB）用于密码/错误识别。
    private func runListStreaming(args: [String], archive: URL, fallbackName: String?,
                                  onProgress: ((Int) -> Void)?, maxEntries: Int) throws -> ArchiveInfo {
        guard binaryExists else { throw SevenZipError.toolNotFound }
        let process = Process()
        process.executableURL = binaryURL
        process.arguments = args
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch {
            throw SevenZipError.failed(code: -1, message: error.localizedDescription)
        }

        let errGroup = DispatchGroup()
        let errLock = NSLock()
        var errData = Data()
        errGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            errLock.lock()
            errData = data.count > 65536 ? data.prefix(65536) : data
            errLock.unlock()
            errGroup.leave()
        }

        var parser = ListParser(fallbackName: fallbackName, maxEntries: maxEntries)
        var diagnostic = Data()
        var parseError: Error?
        var lastReportedCount = -1
        var lastReport = Date.distantPast
        let outHandle = outPipe.fileHandleForReading
        while true {
            let chunk = outHandle.availableData
            if chunk.isEmpty { break }
            if diagnostic.count < 65536 {
                diagnostic.append(chunk.prefix(65536 - diagnostic.count))
            }
            if parseError == nil {
                do { try parser.feed(chunk) } catch { parseError = error }
            }
            let count = parser.entryCount
            if count != lastReportedCount, let onProgress, Date().timeIntervalSince(lastReport) >= 0.1 {
                lastReport = Date()
                lastReportedCount = count
                onProgress(count)
            }
        }
        try? outHandle.close()
        process.waitUntilExit()
        errGroup.wait()

        if let parseError { throw parseError }
        errLock.lock()
        let err = errData
        errLock.unlock()
        let outcome = RunOutcome(exitCode: process.terminationStatus,
                                 terminationReason: process.terminationReason,
                                 stdout: String(decoding: diagnostic, as: UTF8.self),
                                 stderr: String(decoding: err, as: UTF8.self),
                                 data: diagnostic)
        if outcome.exitCode != 0 {
            // 列表命令把密码问题（包括加密文件头）统一报为「需要密码」，由调用方决定是否提示输入
            if SevenZip.outputIndicatesPasswordIssue(outcome.output) { throw SevenZipError.passwordRequired }
            throw mapFailure(outcome, allowWarning: false)
                ?? SevenZipError.failed(code: outcome.exitCode, message: cleanError(outcome.output))
        }
        if let onProgress, parser.entryCount != lastReportedCount {
            onProgress(parser.entryCount)
        }
        return try parser.finish(archive: archive, diagnostic: outcome.output)
    }

    /// 兼容入口：对完整 `-slt` 文本做解析（自测/小样本使用）；默认同样受条目数/行长度上限保护。
    func parseList(_ output: String, archive: URL, fallbackName: String? = nil,
                   maxEntries: Int = ListParser.defaultMaxEntries) throws -> ArchiveInfo {
        var parser = ListParser(fallbackName: fallbackName, maxEntries: maxEntries)
        try parser.feed(Data(output.utf8))
        return try parser.finish(archive: archive, diagnostic: output)
    }
}
