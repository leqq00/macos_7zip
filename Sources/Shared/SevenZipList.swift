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

    /// 列出压缩包内容。密码错误/需要密码时抛出 `SevenZipError.passwordRequired`。
    func list(archive: URL, password: String? = nil) throws -> ArchiveInfo {
        // 标准结尾的 tar 包裹（.tar.gz/.tgz/...）：先用进程内 libarchive 直接读取内部条目，
        // 避免列表时把整个 tar 解到临时目录（打开大包更快、不占双倍磁盘）。
        if ArchiveNaming.isWrappedTarFile(archive), let info = try? LibArchiveLister.list(archive: archive) {
            return info
        }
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
        // 内容为 tar 包裹但文件名未使用标准复合后缀（如 data.gz）：识别后同样透明展开内部 tar。
        let detected = isTarWrappedInfo(info)
        if detected {
            cacheLock.lock()
            detectedWrappedTarPaths.insert(archive.path)
            cacheLock.unlock()
        }
        if ArchiveNaming.isWrappedTarFile(archive) || detected, let tar = try? innerTar(for: archive, force: detected) {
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
    func singleStreamEntryName(for archive: URL) -> String {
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
}
