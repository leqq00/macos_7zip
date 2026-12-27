import Foundation

/// 经过过滤/排序后的树节点（NSOutlineView 的 item，按对象身份工作）。
final class DisplayNode: NSObject {
    let node: ArchiveNode
    let children: [DisplayNode]

    init(node: ArchiveNode, children: [DisplayNode]) {
        self.node = node
        self.children = children
    }
}

/// 归档列表的过滤器选项。
enum ArchiveFilter: Int, CaseIterable {
    case all = 0
    case folders
    case images
    case documents
    case media
    case archives
    case others

    var title: String {
        switch self {
        case .all: return "全部"
        case .folders: return "文件夹"
        case .images: return "图片"
        case .documents: return "文档"
        case .media: return "音视频"
        case .archives: return "压缩包"
        case .others: return "其他"
        }
    }

    private static let imageExts: Set<String> = ["png", "jpg", "jpeg", "gif", "bmp", "webp", "tiff", "tif", "heic", "heif", "svg", "ico", "icns", "psd", "raw"]
    private static let docExts: Set<String> = ["txt", "md", "markdown", "rtf", "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "json", "xml", "plist", "csv", "html", "htm", "yml", "yaml", "epub"]
    private static let mediaExts: Set<String> = ["mp3", "wav", "flac", "aac", "m4a", "ogg", "mp4", "mov", "mkv", "avi", "webm", "m4v", "wmv", "flv", "mpg", "mpeg"]
    /// 与归档判定共用同一份扩展名表（含用户自定义压缩包后缀），另保留镜像文件 dmg 作为「压缩包」分类。
    private static var archiveExts: Set<String> {
        ArchiveNaming.archiveExtensions.union(ArchiveNaming.extraArchiveExtensions).union(["dmg"])
    }

    func matches(_ node: ArchiveNode) -> Bool {
        switch self {
        case .all: return true
        case .folders: return node.isDirectory
        case .images: return !node.isDirectory && ArchiveFilter.imageExts.contains((node.name as NSString).pathExtension.lowercased())
        case .documents: return !node.isDirectory && ArchiveFilter.docExts.contains((node.name as NSString).pathExtension.lowercased())
        case .media: return !node.isDirectory && ArchiveFilter.mediaExts.contains((node.name as NSString).pathExtension.lowercased())
        case .archives: return !node.isDirectory && ArchiveFilter.archiveExts.contains((node.name as NSString).pathExtension.lowercased())
        case .others:
            if node.isDirectory { return false }
            let ext = (node.name as NSString).pathExtension.lowercased()
            return !ArchiveFilter.imageExts.contains(ext) && !ArchiveFilter.docExts.contains(ext)
                && !ArchiveFilter.mediaExts.contains(ext) && !ArchiveFilter.archiveExts.contains(ext)
        }
    }
}

/// 归档展示树的构建逻辑：按当前过滤器与排序列/方向生成 NSOutlineView 使用的树和网格条目。
/// 纯逻辑、不依赖 AppKit 视图，SelfTest 可直接覆盖。
struct ArchiveTreeBuilder {
    var filter: ArchiveFilter = .all
    var sortColumn: String = "name"
    var sortAscending: Bool = true

    /// 构建过滤后的展示树：保留命中节点及其祖先目录。
    func build(_ nodes: [ArchiveNode]) -> [DisplayNode] {
        var result: [DisplayNode] = []
        for n in sorted(nodes) {
            let kids = build(n.children)
            if filter == .all || filter.matches(n) || !kids.isEmpty {
                result.append(DisplayNode(node: n, children: kids))
            }
        }
        return result
    }

    /// 网格视图展示的扁平文件列表（「文件夹」过滤器下展示目录）。
    func gridItems(from roots: [DisplayNode]) -> [ArchiveNode] {
        var items: [ArchiveNode] = []
        func collect(_ list: [DisplayNode]) {
            for d in list {
                if filter == .folders {
                    if d.node.isDirectory { items.append(d.node) }
                } else if !d.node.isDirectory {
                    if filter == .all || filter.matches(d.node) { items.append(d.node) }
                }
                collect(d.children)
            }
        }
        collect(roots)
        return items
    }

    /// 排序：目录优先；同一列相等时按名称稳定排序。
    func sorted(_ nodes: [ArchiveNode]) -> [ArchiveNode] {
        nodes.sorted { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            var result: ComparisonResult
            switch sortColumn {
            case "size":
                if a.size == b.size { result = .orderedSame }
                else { result = a.size < b.size ? .orderedAscending : .orderedDescending }
            case "date":
                let da = a.modified ?? .distantPast
                let db = b.modified ?? .distantPast
                if da == db { result = .orderedSame }
                else { result = da < db ? .orderedAscending : .orderedDescending }
            case "kind":
                result = a.kind.localizedStandardCompare(b.kind)
            default:
                result = a.name.localizedStandardCompare(b.name)
            }
            if result == .orderedSame {
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
            return sortAscending ? result == .orderedAscending : result == .orderedDescending
        }
    }
}
