import Foundation

/// 一次进度更新。
struct ProgressUpdate: Sendable {
    var percent: Double?
    var currentFile: String?
}

/// 解析 7zz `-bsp1` 的输出（用退格符刷新的百分比 + 当前文件名）。
final class ProgressParser {
    private var raw = Data()
    private var lastPercent: Double = -1
    private var lastFile: String?
    // 7zz 的进度格式形如 " 21% + 文件名"（前面可能跟退格/空白，用于覆盖上一行），或单独一个 "  0%" 后跟退格/换行；
    // 只把这两种形态当作进度标记，避免把普通文本/文件名中的 "50%" 之类误识别成新的进度。
    private static let regex = try! NSRegularExpression(
        pattern: "(?:^|[ \\t\\x08\\r])([0-9]{1,3})%(?: +([+\\-UR]) ?([^\\n\\x08]{0,200})|(?=[ \\t]*(?:\\x08|\\n|$)))",
        options: [.anchorsMatchLines])

    func feed(_ data: Data) -> ProgressUpdate? {
        raw.append(data)
        if raw.count > 16384 {
            raw = raw.suffix(8192)
        }
        let text = String(decoding: raw, as: UTF8.self)
        let ns = text as NSString
        let matches = ProgressParser.regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard let last = matches.last else { return nil }
        guard let pctRange = Range(last.range(at: 1), in: text) else { return nil }
        let pct = Double(text[pctRange]) ?? 0
        var file: String?
        if last.range(at: 3).location != NSNotFound, let r = Range(last.range(at: 3), in: text) {
            var rest = String(text[r])
            // 去掉退格覆盖残留
            rest = rest.replacingOccurrences(of: "\u{08}", with: "")
            rest = rest.trimmingCharacters(in: .whitespacesAndNewlines)
            if !rest.isEmpty { file = rest }
        }
        if pct == lastPercent && (file == nil || file == lastFile) { return nil }
        if let f = file { lastFile = f }
        lastPercent = pct
        return ProgressUpdate(percent: pct, currentFile: file ?? lastFile)
    }
}
