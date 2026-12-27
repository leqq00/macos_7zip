import Foundation

/// 压缩包格式与命名的共享知识：归档后缀表、归档判定、基名/唯一文件名计算与路径规范化。
/// 主应用、Finder 扩展与快速查看扩展共用同一份规则，避免各处维护的列表漂移。
enum ArchiveNaming {
    /// 外层压缩器包裹的 tar 后缀 → 界面展示的格式名。
    static let wrappedTarFormats: [(suffix: String, format: String)] = [
        (".tar.gz", "tar.gz"), (".tgz", "tar.gz"),
        (".tar.bz2", "tar.bz2"), (".tbz", "tar.bz2"), (".tbz2", "tar.bz2"),
        (".tar.xz", "tar.xz"), (".txz", "tar.xz"),
        (".tar.zst", "tar.zst"), (".tzst", "tar.zst"),
    ]

    /// 所有被视为「包裹 tar」的文件后缀（含点）。
    static let wrappedTarSuffixes: [String] = wrappedTarFormats.map(\.suffix)

    /// 单文件流式压缩后缀（含点）：不保存内部文件名，界面按外层文件名派生条目名。
    static let singleCompressedSuffixes: [String] = [".gz", ".bz2", ".xz", ".zst", ".lzma", ".z"]

    /// 内置压缩包后缀的规范顺序（唯一事实源：归档判定、文件类型目录、plist 一致性校验共用）。
    static let archiveExtensionOrder: [String] = [
        "7z", "zip", "rar", "tar", "gz", "tgz", "bz2", "tbz", "tbz2", "xz", "txz", "zst", "tzst",
        "lzma", "cab", "iso", "wim", "arj", "lzh", "chm", "cpio", "rpm", "deb", "xar", "z", "jar", "apk",
    ]

    /// 7z / zip 等常见归档扩展名（不含点）。
    static let archiveExtensions: Set<String> = Set(archiveExtensionOrder)

    /// 已知归档后缀（含点，按长度从长到短，保证复合后缀优先匹配），用于替换压缩包扩展名。
    static let knownArchiveSuffixes: [String] = {
        let compound = wrappedTarFormats.map(\.suffix)
        let single = archiveExtensions.map { "." + $0 }
        return (compound + single).sorted { $0.count > $1.count }
    }()

    /// 包裹 tar 的展示格式名（如 "a.tgz" → "tar.gz"）；不是则返回 nil。
    static func wrappedTarFormat(forFileName name: String) -> String? {
        let lower = name.lowercased()
        return wrappedTarFormats.first { lower.hasSuffix($0.suffix) }?.format
    }

    /// 是否为 gzip/bzip2/xz/zstd 包裹的 tar（纯后缀判定，不触发解包）。
    static func isWrappedTarFile(_ url: URL) -> Bool {
        wrappedTarFormat(forFileName: url.lastPathComponent) != nil
    }

    /// 主应用根据「文件类型关联」配置注入的自定义后缀（小写、不含点）。
    /// 扩展进程（Finder / QuickLook）不设置该值，保持内置列表。
    /// 使用锁保护：列表/后台线程与主线程都会读取归档判定结果。
    private static let extraLock = NSLock()
    // 所有读写都在 extraLock 内完成；Swift 6 无法静态识别外部锁，故用 nonisolated(unsafe) 显式声明。
    nonisolated(unsafe) private static var _extraArchiveExtensions: Set<String> = []
    static var extraArchiveExtensions: Set<String> {
        get {
            extraLock.lock()
            defer { extraLock.unlock() }
            return _extraArchiveExtensions
        }
        set {
            extraLock.lock()
            _extraArchiveExtensions = newValue
            extraLock.unlock()
        }
    }

    /// 是否为压缩包（主应用打开、Finder 菜单判定的统一入口）。
    static func isArchiveFile(_ url: URL) -> Bool {
        isArchiveFileName(url.lastPathComponent)
    }

    static func isArchiveExtension(_ ext: String) -> Bool {
        let lower = ext.lowercased()
        if archiveExtensions.contains(lower) { return true }
        extraLock.lock()
        defer { extraLock.unlock() }
        return _extraArchiveExtensions.contains(lower)
    }

    static func isArchiveFileName(_ name: String) -> Bool {
        let lower = name.lowercased()
        if wrappedTarFormats.contains(where: { lower.hasSuffix($0.suffix) }) { return true }
        return isArchiveExtension((name as NSString).pathExtension)
    }

    /// 去掉归档扩展名后的基名（如 "a.tar.gz" → "a"）；没有扩展名时返回原名。
    static func baseName(forFileName name: String) -> String {
        let lower = name.lowercased()
        if let hit = wrappedTarFormats.first(where: { lower.hasSuffix($0.suffix) }) {
            let stripped = String(name.dropLast(hit.suffix.count))
            return stripped.isEmpty ? name : stripped
        }
        let stripped = (name as NSString).deletingPathExtension
        return stripped.isEmpty ? name : stripped
    }

    static func baseName(for url: URL) -> String {
        baseName(forFileName: url.lastPathComponent)
    }

    /// 拆分归档名称为「基名 + 后缀（含点）」；无扩展名时后缀为空。
    /// 复合后缀返回表中规范写法（如 ".tar.gz"），普通扩展名保留原始大小写。
    static func splitArchiveName(_ name: String) -> (base: String, suffix: String) {
        let lower = name.lowercased()
        if let hit = wrappedTarFormats.first(where: { lower.hasSuffix($0.suffix) }) {
            return (String(name.dropLast(hit.suffix.count)), hit.suffix)
        }
        let ext = (name as NSString).pathExtension
        if ext.isEmpty { return (name, "") }
        return ((name as NSString).deletingPathExtension, "." + ext)
    }

    /// 为已存在的目标生成不冲突的副本名（"a.zip" → "a 2.zip"）。
    static func uniqueFileURL(for url: URL) -> URL {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) { return url }
        let dir = url.deletingLastPathComponent()
        let (base, suffix) = splitArchiveName(url.lastPathComponent)
        let stem = base.isEmpty ? url.lastPathComponent : base
        var i = 2
        while true {
            let candidate = dir.appendingPathComponent("\(stem) \(i)\(suffix)")
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            i += 1
        }
    }

    /// 把名称里的已知归档后缀替换为新扩展名；不是已知归档名则直接追加。
    static func replacingArchiveExtension(in name: String, with ext: String) -> String {
        let lower = name.lowercased()
        for suffix in knownArchiveSuffixes where lower.hasSuffix(suffix) {
            return String(name.dropLast(suffix.count)) + "." + ext
        }
        return name + "." + ext
    }

    /// 规范化压缩包内路径：统一分隔符、去掉前导 "./" 与 "/"，拆成路径组件。
    static func normalizedComponents(_ raw: String) -> [String] {
        var p = raw.replacingOccurrences(of: "\\", with: "/")
        while p.hasPrefix("./") { p.removeFirst(2) }
        if p.hasPrefix("/") { p.removeFirst() }
        return p.split(separator: "/").map(String.init).filter { !$0.isEmpty }
    }
}
