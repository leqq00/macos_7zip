import Foundation
import Darwin

// 快速查看扩展运行在沙盒中，无法执行内嵌的 7zz（Process 启动会被沙盒拒绝，access(X_OK) 返回 EPERM），
// 因此改用 macOS 自带的 libarchive（/usr/lib/libarchive.2.dylib）在进程内解析压缩包。
// 命令行工具 SDK 未提供 archive.h，这里只声明列目录所需的 C 函数。

private typealias PathnameUTF8Function = @convention(c) (OpaquePointer?) -> UnsafePointer<CChar>?
/// archive_entry_pathname_utf8 只在较新的 libarchive 中导出；运行时用 dlsym 查找，
/// 在 macOS 13 等旧系统上不存在时回退到 archive_entry_pathname，避免扩展启动时 dyld 直接崩溃。
private let laEntryPathnameUTF8Function: PathnameUTF8Function? = {
    guard let handle = dlopen("/usr/lib/libarchive.2.dylib", RTLD_LAZY),
          let symbol = dlsym(handle, "archive_entry_pathname_utf8") else { return nil }
    return unsafeBitCast(symbol, to: PathnameUTF8Function.self)
}()

@_silgen_name("archive_read_new") private func laReadNew() -> OpaquePointer?
@_silgen_name("archive_read_support_filter_all") @discardableResult private func laSupportFilterAll(_ a: OpaquePointer?) -> Int32
@_silgen_name("archive_read_support_format_all") @discardableResult private func laSupportFormatAll(_ a: OpaquePointer?) -> Int32
@_silgen_name("archive_read_support_format_raw") @discardableResult private func laSupportFormatRaw(_ a: OpaquePointer?) -> Int32
@_silgen_name("archive_read_open_filename") private func laOpenFilename(_ a: OpaquePointer?, _ filename: UnsafePointer<CChar>?, _ blockSize: Int) -> Int32
@_silgen_name("archive_read_next_header") private func laReadNextHeader(_ a: OpaquePointer?, _ entry: UnsafeMutablePointer<OpaquePointer?>?) -> Int32
@_silgen_name("archive_entry_pathname") private func laEntryPathname(_ e: OpaquePointer?) -> UnsafePointer<CChar>?
@_silgen_name("archive_entry_filetype") private func laEntryFiletype(_ e: OpaquePointer?) -> UInt16
@_silgen_name("archive_entry_size") private func laEntrySize(_ e: OpaquePointer?) -> Int64
@_silgen_name("archive_entry_size_is_set") private func laEntrySizeIsSet(_ e: OpaquePointer?) -> Int32
@_silgen_name("archive_entry_mtime") private func laEntryMtime(_ e: OpaquePointer?) -> Int
@_silgen_name("archive_entry_is_encrypted") private func laEntryIsEncrypted(_ e: OpaquePointer?) -> Int32
@_silgen_name("archive_error_string") private func laErrorString(_ a: OpaquePointer?) -> UnsafePointer<CChar>?
@_silgen_name("archive_format_name") private func laFormatName(_ a: OpaquePointer?) -> UnsafePointer<CChar>?
@_silgen_name("archive_read_free") @discardableResult private func laReadFree(_ a: OpaquePointer?) -> Int32

/// 用系统 libarchive 列出压缩包内容，产出与主应用一致的 `ArchiveInfo`（目录树 + 统计）。
enum LibArchiveLister {
    private static let archiveEOF: Int32 = 1
    private static let archiveWarn: Int32 = -20
    private static let typeDirectory: UInt16 = 0o040000

    static func list(archive: URL) throws -> ArchiveInfo {
        guard let handle = laReadNew() else {
            throw SevenZipError.failed(code: -1, message: L("无法初始化压缩包解析器"))
        }
        defer { laReadFree(handle) }

        laSupportFilterAll(handle)
        let lowerName = archive.lastPathComponent.lowercased()
        let isWrappedTar = ArchiveNaming.isWrappedTarFile(archive)
        let isSingleCompressed = !isWrappedTar && ArchiveNaming.singleCompressedSuffixes.contains { lowerName.hasSuffix($0) }
        if isSingleCompressed {
            // 单文件压缩（如 a.txt.gz）：只注册 raw，避免内容被误判为 mtree 等文本格式
            laSupportFormatRaw(handle)
        } else {
            laSupportFormatAll(handle)
        }

        let openResult = archive.path.withCString { laOpenFilename(handle, $0, 10240) }
        if openResult != 0 {
            throw mappedError(handle, fallback: L("无法打开压缩包"))
        }

        var entries: [(key: String, node: ArchiveNode)] = []
        while true {
            var entry: OpaquePointer?
            let result = laReadNextHeader(handle, &entry)
            if result == archiveEOF { break }
            if result < 0 && result != archiveWarn {
                throw mappedError(handle, fallback: L("无法解析压缩包"))
            }
            guard let entry else { continue }

            let rawPath = [laEntryPathnameUTF8Function?(entry), laEntryPathname(entry)]
                .compactMap { $0.flatMap { String(validatingCString: $0) } }
                .first ?? ""
            let comps = ArchiveNaming.normalizedComponents(rawPath)
            guard let name = comps.last else { continue }
            let key = comps.joined(separator: "/")
            let isDirectory = laEntryFiletype(entry) == typeDirectory || rawPath.hasSuffix("/")
            var rawSize = laEntrySizeIsSet(entry) != 0 ? laEntrySize(entry) : 0
            if rawSize == 0 && !isDirectory && isSingleCompressed {
                // raw 格式不提供解压后大小；gzip 可从尾部 ISIZE 字段读取（文件 < 4 GB）
                rawSize = gzipUncompressedSize(of: archive)
            }
            let mtime = laEntryMtime(entry)
            let modified = mtime > 0 ? Date(timeIntervalSince1970: TimeInterval(mtime)) : nil
            let encrypted = laEntryIsEncrypted(entry) != 0
            let node = ArchiveNode(path: key, name: name, size: isDirectory ? 0 : max(0, rawSize), packedSize: 0,
                                   modified: modified, isDirectory: isDirectory, isEncrypted: encrypted,
                                   method: "", crc: "", attributes: isDirectory ? "D" : "", isSynthetic: false)
            entries.append((key, node))
            guard entries.count <= ListParser.defaultMaxEntries else {
                throw SevenZipError.failed(code: -1, message: L("压缩包条目数超过上限（%@ 项），无法在图形界面中打开", String(describing: ListParser.defaultMaxEntries)))
            }
        }

        let rawFormat = laFormatName(handle).flatMap { String(cString: $0) } ?? ""
        let format = displayFormat(rawFormat, fileName: archive.lastPathComponent)
        return assembleArchiveInfo(url: archive, format: format, physicalSize: nil, entries: entries,
                                   headerEncrypted: false, solid: false, method: "")
    }

    private static func gzipUncompressedSize(of url: URL) -> Int64 {
        guard url.pathExtension.lowercased() == "gz",
              let handle = try? FileHandle(forReadingFrom: url) else { return 0 }
        defer { try? handle.close() }
        guard let end = try? handle.seekToEnd(), end >= 4,
              (try? handle.seek(toOffset: end - 4)) != nil,
              let trailer = try? handle.read(upToCount: 4), trailer.count == 4 else { return 0 }
        let b = [UInt8](trailer)
        return Int64(UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24)
    }

    private static func mappedError(_ handle: OpaquePointer?, fallback: String) -> Error {
        let message = laErrorString(handle).map { String(cString: $0) } ?? ""
        let lower = message.lowercased()
        if lower.contains("encrypted") || lower.contains("passphrase") || lower.contains("password") {
            return SevenZipError.passwordRequired
        }
        return SevenZipError.failed(code: -1, message: message.isEmpty ? fallback : message)
    }

    /// 把 libarchive 的格式名（如 "ZIP 2.0 (deflation)"、"GNU tar format"）规范为界面展示的简称。
    private static func displayFormat(_ raw: String, fileName: String) -> String {
        if let f = ArchiveNaming.wrappedTarFormat(forFileName: fileName) { return f }
        let r = raw.lowercased()
        if r.contains("7-zip") || r.contains("7zip") { return "7z" }
        if r.contains("zip") { return "zip" }
        if r.contains("rar") { return "rar" }
        if r.contains("ustar") || r.contains("tar") { return "tar" }
        if r.contains("iso") { return "iso" }
        if r.contains("cab") { return "cab" }
        if r.contains("xar") { return "xar" }
        if r.contains("cpio") { return "cpio" }
        if r.contains("raw") || r.isEmpty { return (fileName as NSString).pathExtension.lowercased() }
        return raw
    }
}
