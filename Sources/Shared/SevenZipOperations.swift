import Foundation

// MARK: - 解压 / 压缩 / 修改压缩包

extension SevenZip {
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
            // "--" 之后的参数一律按文件名解析，避免归档条目以 "-" 开头时被 7zz 当成开关（如 -p 导致整包解压）
            args.append("--")
            args.append(contentsOf: entries)
        }
        return try runWithProgress(args, onProgress: onProgress, register: register).output
    }

    /// 将压缩包内某个条目流式输出（用于预览）。`register` 便于调用方在切换选中项时取消上一次预览进程。
    func extractData(archive: URL, entry: String, password: String? = nil,
                     register: ((Process) -> Void)? = nil) throws -> Data {
        let actualArchive = innerTarURL(for: archive) ?? archive
        var args = ["x", "-so", "-sccUTF-8", "-y"]
        if let password, !password.isEmpty { args.append("-p\(password)") }
        args.append(actualArchive.path)
        args.append("--")
        args.append(entry)
        let res = try run(args, register: register)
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

    /// 7zz 分卷文件名形如 `name.001`、`name.002`，只允许清理这种纯数字分卷后缀，
    /// 绝不能按 `name.` 前缀清理用户自己的 `name.old` / `name.bak` 等文件。
    static func isGeneratedVolumeFile(_ fileName: String, archiveName: String) -> Bool {
        guard fileName.hasPrefix(archiveName + ".") else { return false }
        let suffix = fileName.dropFirst(archiveName.count + 1)
        return !suffix.isEmpty && suffix.allSatisfy(\.isNumber)
    }

    /// 压缩失败时清理本次可能产生的残片：目标文件本身与数字分卷；目标原先已存在时不动任何文件。
    func cleanupFailedArchiveOutputs(archive: URL, existed: Bool) {
        guard !existed else { return }
        let fm = FileManager.default
        try? fm.removeItem(at: archive)
        let dir = archive.deletingLastPathComponent()
        let archiveName = archive.lastPathComponent
        if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for item in items where SevenZip.isGeneratedVolumeFile(item.lastPathComponent, archiveName: archiveName) {
                try? fm.removeItem(at: item)
            }
        }
    }

    @discardableResult
    func add(archive: URL, sources: [URL], options: CompressionOptions,
             onProgress: ((ProgressUpdate) -> Void)? = nil,
             register: ((Process) -> Void)? = nil) throws -> String {
        let fm = FileManager.default
        let (cwd, names) = relativeItems(for: sources)
        guard !names.isEmpty else {
            throw SevenZipError.failed(code: -1, message: L("没有可压缩的文件"))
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
            cleanupFailedArchiveOutputs(archive: archive, existed: existed)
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
            throw SevenZipError.failed(code: -1, message: L("该格式不支持修改压缩包内容"))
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
            throw SevenZipError.failed(code: -1, message: L("该格式不支持修改压缩包内容"))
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
