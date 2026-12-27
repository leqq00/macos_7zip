import AppKit
import Foundation
import UniformTypeIdentifiers

/// 将字节数格式化为界面显示文本（如 "37.7 MB"、"676 字节"）。
func formatBytes(_ bytes: Int64) -> String {
    if bytes < 0 { return L("0 字节") }
    if bytes < 1024 { return L("%@ 字节", String(describing: bytes)) }
    let kb = Double(bytes) / 1024.0
    if kb < 1024 { return String(format: "%.1f KB", kb) }
    let mb = kb / 1024.0
    if mb < 1024 { return String(format: "%.1f MB", mb) }
    let gb = mb / 1024.0
    if gb < 1024 { return String(format: "%.2f GB", gb) }
    return String(format: "%.2f TB", gb / 1024.0)
}

private let displayDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd HH:mm"
    return f
}()

/// 列表中的修改日期（精确到分钟，与 FastZip 一致）。
func formatDate(_ date: Date?) -> String {
    guard let date else { return "" }
    return displayDateFormatter.string(from: date)
}

private let sltDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return f
}()

/// 解析 7zz `-slt` 输出的 Modified 字段（"2026-12-26 11:55:31.5609874"）。
func parseSevenZipDate(_ raw: String) -> Date? {
    let trimmed = raw.trimmingCharacters(in: .whitespaces)
    guard trimmed.count >= 19 else { return nil }
    return sltDateFormatter.date(from: String(trimmed.prefix(19)))
}

/// 剩余时间文本（"大约 28 秒"）。
func formatRemaining(_ seconds: Double) -> String {
    if seconds < 1 || !seconds.isFinite { return L("不到 1 秒") }
    let total = Int(seconds.rounded())
    if total < 60 { return L("%@ 秒", String(describing: total)) }
    let m = total / 60
    let s = total % 60
    if m < 60 { return s == 0 ? L("%@ 分钟", String(describing: m)) : L("%@ 分 %@ 秒", String(describing: m), String(describing: s)) }
    let h = m / 60
    return L("%@ 小时 %@ 分", String(describing: h), String(describing: m % 60))
}

private let knownKinds: [String: String] = [
    "png": L("PNG 图像"), "jpg": L("JPEG 图像"), "jpeg": L("JPEG 图像"), "gif": L("GIF 图像"),
    "bmp": L("BMP 图像"), "webp": L("WebP 图像"), "heic": L("HEIC 图像"), "tiff": L("TIFF 图像"), "tif": L("TIFF 图像"),
    "svg": L("SVG 图像"), "ico": L("图标"), "icns": L("图标"),
    "txt": L("文本"), "md": L("Markdown 文档"), "json": L("JSON 文件"), "xml": L("XML 文件"), "plist": L("属性列表"),
    "html": L("HTML 文件"), "htm": L("HTML 文件"), "css": L("CSS 文件"), "js": L("JavaScript 文件"), "ts": L("TypeScript 文件"),
    "swift": L("Swift 源码"), "go": L("Go 源码"), "py": L("Python 脚本"), "sh": L("Shell 脚本"), "c": L("C 源码"), "h": L("C 头文件"),
    "cpp": L("C++ 源码"), "rs": L("Rust 源码"), "java": L("Java 源码"), "yml": L("YAML 文件"), "yaml": L("YAML 文件"),
    "csv": L("CSV 文件"), "log": L("日志"), "ini": L("配置文件"), "conf": L("配置文件"),
    "pdf": L("PDF 文稿"), "rtf": L("RTF 文稿"),
    "mp3": L("MP3 音频"), "wav": L("WAV 音频"), "flac": L("FLAC 音频"), "aac": L("AAC 音频"), "m4a": L("M4A 音频"),
    "mp4": L("MP4 影片"), "mov": L("QuickTime 影片"), "mkv": L("MKV 影片"), "avi": L("AVI 影片"), "webm": L("WebM 影片"),
    "dmg": L("磁盘映像"), "exe": L("Windows 可执行文件"), "dll": L("Windows 动态库"), "app": L("应用程序"),
    "dylib": L("动态库"), "ttf": L("TrueType 字体"), "otf": L("OpenType 字体"), "epub": L("EPUB 电子书"),
]

/// 列表中「种类」列文本。压缩包类型说明统一取自 `FileTypeCatalog`。
func kindString(forName name: String, isDirectory: Bool) -> String {
    if isDirectory { return L("文件夹") }
    let ext = (name as NSString).pathExtension.lowercased()
    if ext.isEmpty { return L("文件") }
    if FileTypeCatalog.isBuiltin(ext) { return FileTypeCatalog.title(for: ext) }
    if let known = knownKinds[ext] { return known }
    if let type = UTType(filenameExtension: ext), let desc = type.localizedDescription {
        return desc
    }
    return L("%@ 文件", String(describing: ext.uppercased()))
}

/// 预览面板对某个条目的处理方式。
enum PreviewKind: Equatable {
    case image
    case text
    case info
}

/// 可预览的图片扩展名（预览面板与截图辅助共用）。
let previewImageExtensions: Set<String> = [
    "png", "jpg", "jpeg", "gif", "bmp", "webp", "tiff", "tif", "heic", "ico", "icns", "svg",
]

/// 根据文件名与大小判定预览类型（只依赖扩展名，不读取压缩包内容）。
func previewKind(forName name: String, size: Int64) -> PreviewKind {
    let ext = (name as NSString).pathExtension.lowercased()
    if previewImageExtensions.contains(ext) { return .image }
    if isTextLikeExtension(ext) || (ext.isEmpty && size <= 512 * 1024) { return .text }
    return .info
}

/// 根据扩展名判断是否可用文本预览。
func isTextLikeExtension(_ ext: String) -> Bool {
    let textExts: Set<String> = [
        "txt", "md", "markdown", "json", "xml", "plist", "html", "htm", "css", "js", "ts", "jsx", "tsx",
        "swift", "go", "py", "rb", "php", "sh", "bash", "zsh", "c", "h", "cc", "cpp", "hpp", "m", "mm",
        "rs", "java", "kt", "scala", "yml", "yaml", "toml", "ini", "conf", "cfg", "csv", "tsv", "log",
        "srt", "gitignore", "gitconfig", "makefile", "dockerfile", "sql", "patch", "diff", "properties",
    ]
    if textExts.contains(ext.lowercased()) { return true }
    if let type = UTType(filenameExtension: ext) {
        return type.conforms(to: .text) || type.conforms(to: .sourceCode) || type.conforms(to: .json) || type.conforms(to: .xml) || type.conforms(to: .propertyList)
    }
    return false
}

/// 按扩展名取系统文件图标（替代已弃用的 NSWorkspace.icon(forFileType:)）。
/// 按扩展名缓存，避免列表/网格/快速查看每次刷新都查询 LaunchServices 与 UTType。
/// 返回的是共享缓存对象：调用方只能设置到 NSImageView 上，不能修改 image.size（由视图约束/ frame 控制尺寸）。
@MainActor private let fileIconCache = NSCache<NSString, NSImage>()

@MainActor func fileIcon(forExtension ext: String) -> NSImage {
    let lower = ext.lowercased()
    let key = (lower.isEmpty ? "__data__" : lower) as NSString
    if let cached = fileIconCache.object(forKey: key) { return cached }
    let icon: NSImage
    if !lower.isEmpty, let type = UTType(filenameExtension: lower) {
        icon = NSWorkspace.shared.icon(for: type)
    } else {
        icon = NSWorkspace.shared.icon(for: .data)
    }
    fileIconCache.setObject(icon, forKey: key)
    return icon
}

/// 判断是否为系统垃圾/隐藏条目（清理功能的删除对象）。
func isSystemJunkPath(_ path: String) -> Bool {
    let normalized = path.replacingOccurrences(of: "\\", with: "/")
    let parts = normalized.split(separator: "/").map(String.init)
    for part in parts {
        if part == "__MACOSX" || part == ".DS_Store" || part == "Thumbs.db" || part == ".Spotlight-V100"
            || part == ".fseventsd" || part == ".Trashes" || part == ".TemporaryItems" || part == ".AppleDouble"
            || part == ".LSOverride" || part == "Icon\r" || part == ".DocumentRevisions-V100" || part == ".VolumeIcon.icns" {
            return true
        }
        if part.hasPrefix("._") { return true }
    }
    return false
}
