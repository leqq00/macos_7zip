import Foundation
import UniformTypeIdentifiers

/// 单个文件类型的关联配置项。
struct FileTypeAssociation: Codable, Equatable, Sendable {
    /// 小写后缀（不含点），如 "7z"、"cbz"。
    var ext: String
    /// 是否关联（即由 7-Zip GUI 作为默认打开方式）。
    var enabled: Bool
}

/// 文件类型目录：内置压缩包类型表 + 自定义后缀的规范化/校验/识别。
/// 内置后缀顺序来自 `ArchiveNaming.archiveExtensionOrder`，避免两处列表漂移。
enum FileTypeCatalog {
    private static let builtinTitles: [String: String] = [
        "7z": L("7-Zip 归档"), "zip": L("ZIP 归档"), "rar": L("RAR 归档"), "tar": L("TAR 归档"),
        "gz": L("GZIP 归档"), "tgz": L("TAR.GZ 归档"), "bz2": L("BZIP2 归档"), "tbz": L("TAR.BZ2 归档"),
        "tbz2": L("TAR.BZ2 归档"), "xz": L("XZ 归档"), "txz": L("TAR.XZ 归档"), "zst": L("Zstandard 归档"),
        "tzst": L("TAR.ZST 归档"), "lzma": L("LZMA 归档"), "cab": L("CAB 归档"), "iso": L("光盘映像"),
        "wim": L("Windows 映像"), "arj": L("ARJ 归档"), "lzh": L("LZH 归档"), "chm": L("CHM 帮助文件"),
        "cpio": L("CPIO 归档"), "rpm": L("RPM 包"), "deb": L("Debian 包"), "xar": L("XAR 归档"),
        "z": L("compress 归档"), "jar": L("Java 归档"), "apk": L("Android 应用包"),
    ]

    /// 内置类型（顺序稳定）：后缀 + 中文说明。
    static let builtin: [(ext: String, title: String)] = ArchiveNaming.archiveExtensionOrder.map {
        ($0, builtinTitles[$0] ?? L("自定义类型"))
    }
    static let builtinExtensions: [String] = builtin.map(\.ext)
    static let builtinSet: Set<String> = Set(builtinExtensions)

    /// 规范化用户输入的后缀：去空白、去前导 `*.` / `.`、转小写；非法（空、含点/空格/路径符、过长）返回 nil。
    static func normalizeExtension(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.hasPrefix("*.") { s.removeFirst(2) } else if s.hasPrefix(".") { s.removeFirst() }
        guard !s.isEmpty, s.count <= 16 else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789_-+")
        guard s.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        guard let first = s.first, first.isASCII, first.isLetter || first.isNumber else { return nil }
        return s
    }

    static func isBuiltin(_ ext: String) -> Bool { builtinSet.contains(ext.lowercased()) }

    /// 是否为系统已注册、但不属于归档/压缩包的后缀（如 png、txt、app）。
    /// 添加自定义后缀时用于提醒：把它当压缩包关联可能劫持普通文件的双击行为。
    static func isKnownNonArchiveType(_ ext: String) -> Bool {
        guard let normalized = normalizeExtension(ext),
              let type = UTType(filenameExtension: normalized), !type.isDynamic else { return false }
        return !type.conforms(to: .archive)
    }

    static func title(for ext: String) -> String {
        builtinTitles[ext.lowercased()] ?? L("自定义类型")
    }

    /// 后缀对应的 UTI（动态 UTI 对任意合法后缀也有效）。
    static func contentType(for ext: String) -> UTType? {
        guard let ext = normalizeExtension(ext) else { return nil }
        return UTType(filenameExtension: ext)
    }

    /// 内置 + 自定义后缀（均小写）用于应用内识别压缩包。
    static func allKnownExtensions(custom: [String]) -> Set<String> {
        builtinSet.union(custom.compactMap { normalizeExtension($0) })
    }
}
