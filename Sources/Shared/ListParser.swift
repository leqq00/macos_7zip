import Foundation

/// 7zz `l -slt -sccUTF-8` 输出的流式解析器：按行增量解析，避免把大归档的完整列表文本同时保存在内存。
/// 同时限制单行长度与条目总数，防止损坏/恶意压缩包耗尽内存。
struct ListParser {
    /// 单个压缩包允许解析的最大条目数（含补出的父目录之前的原始条目）。
    static let defaultMaxEntries = 300_000
    /// 单行列表文本的最大字节数（路径通常远小于此值）。
    static let maxLineLength = 1_048_576

    private let fallbackName: String?
    private let maxEntries: Int
    private var header: [String: String] = [:]
    private var entries: [(key: String, node: ArchiveNode)] = []
    private var state = 0 // 0 起始 / 1 头部 / 2 条目
    private var current: [String: String]?
    private var foundSeparator = false
    private var buffer: [UInt8] = []

    init(fallbackName: String? = nil, maxEntries: Int = ListParser.defaultMaxEntries) {
        self.fallbackName = fallbackName
        self.maxEntries = maxEntries
    }

    var entryCount: Int { entries.count }

    /// 输入一段 stdout 数据（可任意切分在 UTF-8 字符中间，按字节缓冲到换行再解码）。
    mutating func feed(_ data: Data) throws {
        buffer.append(contentsOf: data)
        var consumed = 0
        while let nl = buffer[consumed...].firstIndex(of: 0x0A) {
            let lineBytes = buffer[consumed..<nl]
            guard lineBytes.count <= ListParser.maxLineLength else {
                throw SevenZipError.failed(code: -1, message: L("压缩包列表输出行过长，无法解析"))
            }
            let line = String(decoding: lineBytes, as: UTF8.self).replacingOccurrences(of: "\r", with: "")
            try process(line: line)
            consumed = nl + 1
        }
        if consumed > 0 { buffer.removeFirst(consumed) }
        guard buffer.count <= ListParser.maxLineLength else {
            throw SevenZipError.failed(code: -1, message: L("压缩包列表输出行过长，无法解析"))
        }
    }

    private mutating func process(line: String) throws {
        if state < 2 {
            if line == "--" { state = 1; return }
            if line == "----------" { state = 2; foundSeparator = true; return }
            if state == 1, let r = line.range(of: " = ") {
                header[String(line[..<r.lowerBound])] = String(line[r.upperBound...])
            }
        } else {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                try finalizeCurrent()
            } else if let r = line.range(of: " = ") {
                if current == nil { current = [:] }
                current![String(line[..<r.lowerBound])] = String(line[r.upperBound...])
            }
        }
    }

    private mutating func finalizeCurrent() throws {
        guard let c = current, !c.isEmpty else { return }
        current = nil
        var rawPath = c["Path"] ?? ""
        if rawPath.isEmpty { rawPath = fallbackName ?? "" }
        guard !rawPath.isEmpty else { return }
        let comps = ArchiveNaming.normalizedComponents(rawPath)
        guard !comps.isEmpty else { return }
        let key = comps.joined(separator: "/")
        let attrs = c["Attributes"] ?? ""
        let isDir = c["Folder"] == "+" || attrs.hasPrefix("D")
        let size = Int64((c["Size"] ?? "0").trimmingCharacters(in: .whitespaces)) ?? 0
        let packed = Int64((c["Packed Size"] ?? "0").trimmingCharacters(in: .whitespaces)) ?? 0
        let modified = parseSevenZipDate(c["Modified"] ?? "")
        let encrypted = c["Encrypted"] == "+"
        var cleanPath = rawPath
        if cleanPath.hasSuffix("/") { cleanPath = String(cleanPath.dropLast()) }
        let node = ArchiveNode(path: cleanPath, name: comps.last!, size: isDir ? 0 : size,
                               packedSize: packed, modified: modified, isDirectory: isDir,
                               isEncrypted: encrypted, method: c["Method"] ?? "", crc: c["CRC"] ?? "",
                               attributes: attrs, isSynthetic: false)
        entries.append((key, node))
        guard entries.count <= maxEntries else {
            throw SevenZipError.failed(code: -1, message: L("压缩包条目数超过上限（%@ 项），无法在图形界面中打开", String(describing: maxEntries)))
        }
    }

    /// 结束解析并组装目录树与统计信息。`diagnostic` 用于错误/密码问题识别。
    mutating func finish(archive: URL, diagnostic: String = "") throws -> ArchiveInfo {
        if !buffer.isEmpty {
            let line = String(decoding: buffer, as: UTF8.self).replacingOccurrences(of: "\r", with: "")
            buffer.removeAll()
            try process(line: line)
        }
        try finalizeCurrent()
        guard foundSeparator else {
            if sevenZipOutputIndicatesPasswordIssue(diagnostic) {
                throw SevenZipError.passwordRequired
            }
            throw SevenZipError.failed(code: 2, message: L("无法解析压缩包列表"))
        }
        let physical = Int64((header["Physical Size"] ?? "").trimmingCharacters(in: .whitespaces))
        let format = header["Type"] ?? archive.pathExtension
        return assembleArchiveInfo(url: archive, format: format, physicalSize: physical, entries: entries,
                                   headerEncrypted: header["Encrypted"] == "+", solid: header["Solid"] == "+",
                                   method: header["Method"] ?? "")
    }
}
