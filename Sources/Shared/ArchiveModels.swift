import Foundation

/// 可创建的压缩格式。
enum ArchiveFormat: String, CaseIterable, Codable, Sendable {
    case sevenZip = "7z"
    case zip = "zip"
    case tar = "tar"
    case tarGz = "tar.gz"
    case tarBz2 = "tar.bz2"
    case tarXz = "tar.xz"

    var title: String { rawValue }
    var fileExtension: String { rawValue }

    /// 传给 7zz `-t` 的格式名。
    var typeName: String {
        switch self {
        case .sevenZip: return "7z"
        case .zip: return "zip"
        case .tar: return "tar"
        case .tarGz: return "gzip"
        case .tarBz2: return "bzip2"
        case .tarXz: return "xz"
        }
    }

    var supportsEncryption: Bool { self == .sevenZip || self == .zip }
    var supportsSolid: Bool { self == .sevenZip }

    /// tar.* 格式先打包成 tar，再用对应压缩器压缩。
    var innerTarType: String? {
        switch self {
        case .tarGz: return "gzip"
        case .tarBz2: return "bzip2"
        case .tarXz: return "xz"
        default: return nil
        }
    }
}

/// 解压时的覆盖策略。
enum OverwriteMode: String, CaseIterable, Codable, Sendable {
    case overwrite
    case skip
    case rename

    var switchArg: String {
        switch self {
        case .overwrite: return "-aoa"
        case .skip: return "-aos"
        case .rename: return "-aot"
        }
    }

    var title: String {
        switch self {
        case .overwrite: return L("覆盖已存在的文件")
        case .skip: return L("跳过已存在的文件")
        case .rename: return L("自动重命名已存在的文件")
        }
    }
}

/// 压缩时排除忽略文件的规则（每项对应 7zz 的 `-xr!`，递归匹配任意层级的文件与文件夹）。
enum CompressionExclusions {
    /// 默认排除的 macOS/Windows 系统垃圾文件与目录。
    static let defaults: [String] = [
        "__MACOSX", ".DS_Store", "._*", "Thumbs.db",
        ".Spotlight-V100", ".fseventsd", ".Trashes", ".TemporaryItems",
    ]

    /// 按行拆分用户输入并规范化。
    static func parse(_ text: String) -> [String] {
        normalize(text.components(separatedBy: .newlines))
    }

    /// 规范化规则：去空白、去空项、去重，并容忍误写的 `-xr!` 前缀。
    static func normalize(_ patterns: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in patterns {
            var p = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            while p.lowercased().hasPrefix("-xr!") {
                p = String(p.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            }
            guard !p.isEmpty, !seen.contains(p) else { continue }
            seen.insert(p)
            result.append(p)
        }
        return result
    }

    /// 生成 7zz 排除参数：`-xr!` 表示递归匹配任意层级。
    static func sevenZipArguments(for patterns: [String]) -> [String] {
        normalize(patterns).map { "-xr!\($0)" }
    }
}

/// 压缩目标与源路径的冲突检查：防止把压缩包写进源内后「删除原文件」把刚生成的压缩包一起删掉，
/// 或把压缩包保存成源文件本身导致边读边写。
enum CompressionTargetCheck {
    /// 标准化路径并去掉尾部 "/"（根目录除外），用于可靠的前缀比较。
    static func normalizedPath(_ url: URL) -> String {
        var p = url.standardizedFileURL.path
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }

    /// 源路径（文件或文件夹）是否等于或包含目标路径。
    static func sourceContainsTarget(source: URL, target: URL) -> Bool {
        let s = normalizedPath(source)
        let t = normalizedPath(target)
        if t == s { return true }
        return t.hasPrefix(s == "/" ? "/" : s + "/")
    }

    /// 返回阻止压缩的错误提示；nil 表示允许。
    static func validate(archive: URL, sources: [URL], deleteOriginals: Bool) -> String? {
        let target = normalizedPath(archive)
        for source in sources where normalizedPath(source) == target {
            return L("压缩包的保存位置不能与要压缩的文件相同，请更换名称或保存位置。")
        }
        if deleteOriginals {
            for source in sources where sourceContainsTarget(source: source, target: archive) {
                return L("压缩包位于要压缩的文件夹「%@」内，无法同时删除原文件。请更换保存位置，或取消勾选「压缩完成后删除原文件」。", String(describing: source.lastPathComponent))
            }
        }
        return nil
    }
}

/// 压缩参数（对应 FastZip 的压缩选项）。
struct CompressionOptions: Codable, Equatable, Sendable {
    var format: ArchiveFormat = .sevenZip
    /// 0 存储 / 1 最快 / 3 快速 / 5 标准 / 7 最大 / 9 极限
    var level: Int = 5
    /// 0 表示自动（全部核心）
    var threads: Int = 0
    var password: String = ""
    var encryptNames: Bool = false
    var volumeSize: String = ""
    var solid: Bool = true
    var excludeJunk: Bool = true
    /// 排除忽略文件时使用的模式（仅当 excludeJunk 为 true 时生效）。
    var excludePatterns: [String] = CompressionExclusions.defaults

    static let levelTitles: [(Int, String)] = [
        (0, L("仅存储")), (1, L("最快")), (3, L("快速")), (5, L("标准")), (7, L("最大")), (9, L("极限")),
    ]

    init() {}

    // 旧版 settings.json 中没有 excludePatterns，缺失时补默认规则，避免整份设置解码失败。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decodeIfPresent(ArchiveFormat.self, forKey: .format) ?? .sevenZip
        level = try c.decodeIfPresent(Int.self, forKey: .level) ?? 5
        threads = try c.decodeIfPresent(Int.self, forKey: .threads) ?? 0
        password = try c.decodeIfPresent(String.self, forKey: .password) ?? ""
        encryptNames = try c.decodeIfPresent(Bool.self, forKey: .encryptNames) ?? false
        volumeSize = try c.decodeIfPresent(String.self, forKey: .volumeSize) ?? ""
        solid = try c.decodeIfPresent(Bool.self, forKey: .solid) ?? true
        excludeJunk = try c.decodeIfPresent(Bool.self, forKey: .excludeJunk) ?? true
        excludePatterns = try c.decodeIfPresent([String].self, forKey: .excludePatterns) ?? CompressionExclusions.defaults
    }
}

/// 压缩包内的条目（树节点）。使用引用类型便于 NSOutlineView 按对象身份工作。
/// 构建完成后仅作只读访问（界面只主线程读取），因此标记为 @unchecked Sendable 以便跨并发边界传递。
final class ArchiveNode: NSObject, @unchecked Sendable {
    /// 压缩包内的原始路径（作为 7zz 命令的条目参数）。
    let path: String
    let name: String
    let size: Int64
    let packedSize: Int64
    let modified: Date?
    let isDirectory: Bool
    let isEncrypted: Bool
    let method: String
    let crc: String
    let attributes: String
    /// 压缩包内没有显式记录、由程序补出的目录节点。
    let isSynthetic: Bool
    weak var parent: ArchiveNode?
    var children: [ArchiveNode] = []
    var isJunk: Bool = false

    init(path: String, name: String, size: Int64, packedSize: Int64, modified: Date?, isDirectory: Bool,
         isEncrypted: Bool, method: String, crc: String, attributes: String, isSynthetic: Bool) {
        self.path = path
        self.name = name
        self.size = size
        self.packedSize = packedSize
        self.modified = modified
        self.isDirectory = isDirectory
        self.isEncrypted = isEncrypted
        self.method = method
        self.crc = crc
        self.attributes = attributes
        self.isSynthetic = isSynthetic
        super.init()
    }

    /// 种类文本按需计算一次后缓存：排序比较与列表渲染会反复读取，避免每次触发 UTType 本地化查询。
    lazy var kind: String = kindString(forName: name, isDirectory: isDirectory)
}

/// 压缩包解析结果。
/// 解析完成后不可变（持有的节点树只读），跨并发边界传递时标记为 @unchecked Sendable。
final class ArchiveInfo: @unchecked Sendable {
    let url: URL
    let format: String
    let physicalSize: Int64
    let roots: [ArchiveNode]
    /// 扁平化后的所有节点（含补出的目录，前序遍历）。
    let allNodes: [ArchiveNode]
    let fileCount: Int
    let folderCount: Int
    let junkCount: Int
    let totalSize: Int64
    let hasEncryptedEntries: Bool
    let solid: Bool
    let method: String

    init(url: URL, format: String, physicalSize: Int64, roots: [ArchiveNode], allNodes: [ArchiveNode],
         fileCount: Int, folderCount: Int, junkCount: Int, totalSize: Int64, hasEncryptedEntries: Bool,
         solid: Bool, method: String) {
        self.url = url
        self.format = format
        self.physicalSize = physicalSize
        self.roots = roots
        self.allNodes = allNodes
        self.fileCount = fileCount
        self.folderCount = folderCount
        self.junkCount = junkCount
        self.totalSize = totalSize
        self.hasEncryptedEntries = hasEncryptedEntries
        self.solid = solid
        self.method = method
    }

    var displayName: String { url.lastPathComponent }

    /// 清理功能需要删除的顶层垃圾条目路径：位于垃圾目录内部的子项不再单列，避免重复删除。
    var junkRootPaths: [String] {
        allNodes.filter { node in
            guard node.isJunk, !node.isSynthetic else { return false }
            var ancestor = node.parent
            while let current = ancestor {
                if current.isJunk && !current.isSynthetic { return false }
                ancestor = current.parent
            }
            return true
        }.map(\.path)
    }
}

/// 由原始条目构建目录树并汇总统计。
/// 主应用的 7zz `-slt` 解析与快速查看扩展的 libarchive 解析共用，保证统计口径一致。
func assembleArchiveInfo(url: URL, format: String, physicalSize: Int64?, entries: [(key: String, node: ArchiveNode)],
                         headerEncrypted: Bool, solid: Bool, method: String) -> ArchiveInfo {
    var nodesByKey: [String: ArchiveNode] = [:]
    var realKeys: [String] = []
    for (key, node) in entries where nodesByKey[key] == nil {
        nodesByKey[key] = node
        realKeys.append(key)
    }

    // 补出缺失的父目录
    for key in realKeys {
        let comps = key.split(separator: "/").map(String.init)
        if comps.count > 1 {
            for i in 1..<comps.count {
                let parentKey = comps[0..<i].joined(separator: "/")
                if nodesByKey[parentKey] == nil {
                    nodesByKey[parentKey] = ArchiveNode(path: parentKey, name: comps[i - 1], size: 0, packedSize: 0,
                                                         modified: nil, isDirectory: true, isEncrypted: false,
                                                         method: "", crc: "", attributes: "", isSynthetic: true)
                }
            }
        }
    }

    var roots: [ArchiveNode] = []
    for (key, node) in nodesByKey {
        node.isJunk = isSystemJunkPath(key)
        let comps = key.split(separator: "/").map(String.init)
        if comps.count > 1 {
            let parentKey = comps.dropLast().joined(separator: "/")
            if let parent = nodesByKey[parentKey] {
                node.parent = parent
                parent.children.append(node)
            } else {
                roots.append(node)
            }
        } else {
            roots.append(node)
        }
    }

    func baseSort(_ a: ArchiveNode, _ b: ArchiveNode) -> Bool {
        if a.isDirectory != b.isDirectory { return a.isDirectory }
        return a.name.localizedStandardCompare(b.name) == .orderedAscending
    }
    var allNodes: [ArchiveNode] = []
    func walk(_ list: [ArchiveNode]) {
        for n in list {
            allNodes.append(n)
            n.children.sort(by: baseSort)
            walk(n.children)
        }
    }
    roots.sort(by: baseSort)
    walk(roots)

    var fileCount = 0
    var folderCount = 0
    var junkCount = 0
    var totalSize: Int64 = 0
    var encrypted = headerEncrypted
    for n in allNodes where !n.isSynthetic {
        if n.isDirectory {
            folderCount += 1
        } else {
            fileCount += 1
            totalSize += n.size
            if n.isJunk { junkCount += 1 }
        }
        if n.isEncrypted { encrypted = true }
    }

    let fmSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
    return ArchiveInfo(url: url, format: format, physicalSize: physicalSize ?? fmSize ?? 0, roots: roots, allNodes: allNodes,
                       fileCount: fileCount, folderCount: folderCount, junkCount: junkCount, totalSize: totalSize,
                       hasEncryptedEntries: encrypted, solid: solid, method: method)
}
