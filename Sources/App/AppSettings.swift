import Foundation

/// 应用设置（含解压/压缩密码本），保存在 ~/Library/Application Support/7ZipGUI/settings.json。
struct AppSettings: Codable, Sendable {
    static let currentSchemaVersion = 1

    /// 设置文件结构版本，用于后续字段迁移与兼容判断。
    var schemaVersion: Int = AppSettings.currentSchemaVersion
    var openFolderAfterExtract: Bool = false
    var deleteArchiveAfterExtract: Bool = false
    var openFolderAfterCompress: Bool = false
    var addDateToArchiveName: Bool = false
    var excludeJunkWhenCompressing: Bool = true
    /// 压缩时排除的忽略文件模式（可自定义，递归匹配任意层级）。
    var compressExcludePatterns: [String] = CompressionExclusions.defaults
    var compressionThreads: Int = 0
    var autoTryPasswords: Bool = true
    var autoSavePasswords: Bool = true
    var defaultCompressionFormat: ArchiveFormat = .sevenZip
    var decompressPasswords: [String] = []
    var compressPasswords: [String] = []
    /// 「设置加密密码」保存的当前加密密码。
    var encryptPassword: String = ""
    /// 上次自定义压缩的参数。
    var lastCompressionOptions: CompressionOptions?
    /// 文件类型关联配置（后缀 + 是否关联）；为空表示尚未自定义，打开管理窗口时按系统当前状态初始化。
    var fileTypeAssociations: [FileTypeAssociation] = []
    /// 关联前各 UTI 的默认打开应用 bundle id，用于取消关联时恢复。
    var previousFileTypeHandlers: [String: String] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        openFolderAfterExtract = try c.decodeIfPresent(Bool.self, forKey: .openFolderAfterExtract) ?? false
        deleteArchiveAfterExtract = try c.decodeIfPresent(Bool.self, forKey: .deleteArchiveAfterExtract) ?? false
        openFolderAfterCompress = try c.decodeIfPresent(Bool.self, forKey: .openFolderAfterCompress) ?? false
        addDateToArchiveName = try c.decodeIfPresent(Bool.self, forKey: .addDateToArchiveName) ?? false
        excludeJunkWhenCompressing = try c.decodeIfPresent(Bool.self, forKey: .excludeJunkWhenCompressing) ?? true
        compressExcludePatterns = try c.decodeIfPresent([String].self, forKey: .compressExcludePatterns) ?? CompressionExclusions.defaults
        compressionThreads = try c.decodeIfPresent(Int.self, forKey: .compressionThreads) ?? 0
        autoTryPasswords = try c.decodeIfPresent(Bool.self, forKey: .autoTryPasswords) ?? true
        autoSavePasswords = try c.decodeIfPresent(Bool.self, forKey: .autoSavePasswords) ?? true
        defaultCompressionFormat = try c.decodeIfPresent(ArchiveFormat.self, forKey: .defaultCompressionFormat) ?? .sevenZip
        decompressPasswords = try c.decodeIfPresent([String].self, forKey: .decompressPasswords) ?? []
        compressPasswords = try c.decodeIfPresent([String].self, forKey: .compressPasswords) ?? []
        encryptPassword = try c.decodeIfPresent(String.self, forKey: .encryptPassword) ?? ""
        var lastOptions = try c.decodeIfPresent(CompressionOptions.self, forKey: .lastCompressionOptions)
        // 旧版可能把上次压缩密码写进了 lastCompressionOptions，加载时清除，避免明文留存与对话框预填
        lastOptions?.password = ""
        lastCompressionOptions = lastOptions
        fileTypeAssociations = try c.decodeIfPresent([FileTypeAssociation].self, forKey: .fileTypeAssociations) ?? []
        previousFileTypeHandlers = try c.decodeIfPresent([String: String].self, forKey: .previousFileTypeHandlers) ?? [:]
    }
}

extension AppSettings {
    /// 以「上次压缩选项 + 通用设置」为公共默认值构造压缩参数，各压缩入口共用。
    /// 新增通用压缩设置时只需改这里，避免漏改某个入口。
    func defaultCompressionOptions() -> CompressionOptions {
        var options = lastCompressionOptions ?? CompressionOptions()
        options.threads = compressionThreads
        options.excludeJunk = excludeJunkWhenCompressing
        options.excludePatterns = compressExcludePatterns
        return options
    }
}

@MainActor
final class SettingsStore {
    static let shared = SettingsStore()
    static let didChangeNotification = Notification.Name("SettingsStoreDidChange")
    /// 写盘失败时在主线程发出，AppDelegate 据此提示用户（只提示一次）。
    static let saveFailedNotification = Notification.Name("SettingsStoreSaveFailedNotification")
    /// 设置写盘防抖间隔：排除规则编辑器等高频输入不再每次按键都同步写盘。
    static let saveDebounceInterval: TimeInterval = 0.25

    private(set) var settings: AppSettings
    let fileURL: URL
    /// 串行写盘队列：只承载纯值快照的编码与原子写入，不访问任何 UI/主 Actor 状态。
    private let ioQueue = DispatchQueue(label: "7zipgui.settings-io", qos: .utility)
    private var pendingSave: DispatchWorkItem?
    private(set) var lastSaveError: String?
    private var hasReportedSaveError = false
    private(set) var loadWarning: String?

    private static var defaultFileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("7ZipGUI", isDirectory: true).appendingPathComponent("settings.json")
    }

    private convenience init() {
        self.init(fileURL: SettingsStore.defaultFileURL)
    }

    /// 可注入路径的初始化器，供测试在临时目录验证损坏恢复 / 兼容解码 / 写盘行为。
    init(fileURL: URL) {
        self.fileURL = fileURL
        settings = AppSettings()
        load()
    }

    private func load() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            settings = try JSONDecoder().decode(AppSettings.self, from: data)
            settings.schemaVersion = max(settings.schemaVersion, AppSettings.currentSchemaVersion)
        } catch {
            // 不静默丢弃：先把损坏文件备份出来，再使用默认设置，并在启动后提示用户。
            let backupURL = corruptBackupURL()
            try? fm.copyItem(at: fileURL, to: backupURL)
            loadWarning = L("无法读取设置文件（%@）。已备份原文件到 %@，本次使用默认设置。", String(describing: error.localizedDescription), String(describing: backupURL.lastPathComponent))
            settings = AppSettings()
        }
    }

    private func corruptBackupURL() -> URL {
        let dir = fileURL.deletingLastPathComponent()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let base = "\(fileURL.deletingPathExtension().lastPathComponent).corrupt-\(formatter.string(from: Date()))"
        var candidate = dir.appendingPathComponent(base + ".json")
        var i = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(base)-\(i).json")
            i += 1
        }
        return candidate
    }

    func consumeLoadWarning() -> String? {
        defer { loadWarning = nil }
        return loadWarning
    }

    /// 修改设置（仅主 Actor）：内存立即生效并通知界面，写盘按防抖异步执行。
    func update(_ mutate: (inout AppSettings) -> Void) {
        mutate(&settings)
        NotificationCenter.default.post(name: SettingsStore.didChangeNotification, object: self)
        pendingSave?.cancel()
        let snapshot = settings
        let url = fileURL
        // 防抖计时器挂在主队列；到期后才把纯值快照交给串行 IO 队列编码写盘。
        let work = DispatchWorkItem { [weak self] in
            self?.enqueueWrite(snapshot, to: url)
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + SettingsStore.saveDebounceInterval, execute: work)
    }

    /// 立即同步写盘（退出前 / 测试 / 关键设置保存后调用）。
    func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        let snapshot = settings
        let url = fileURL
        let error = ioQueue.sync { SettingsStore.writeSnapshot(snapshot, to: url) }
        if let error { recordSaveError(error) } else { recordSaveSuccess() }
    }

    private func enqueueWrite(_ snapshot: AppSettings, to url: URL) {
        ioQueue.async { [weak self] in
            let error = SettingsStore.writeSnapshot(snapshot, to: url)
            Task { @MainActor [weak self] in
                if let error { self?.recordSaveError(error) } else { self?.recordSaveSuccess() }
            }
        }
    }

    private func recordSaveSuccess() {
        lastSaveError = nil
        hasReportedSaveError = false
    }

    private func recordSaveError(_ message: String) {
        lastSaveError = message
        guard !hasReportedSaveError else { return }
        hasReportedSaveError = true
        NotificationCenter.default.post(name: SettingsStore.saveFailedNotification,
                                        object: self, userInfo: ["message": message])
    }

    /// 纯值写盘：不访问任何主 Actor 状态，可在串行 IO 队列安全执行。
    nonisolated private static func writeSnapshot(_ snapshot: AppSettings, to fileURL: URL) -> String? {
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// 把密码加入解压密码本（去重）。
    func rememberDecompressPassword(_ password: String) {
        guard !password.isEmpty else { return }
        update { s in
            s.decompressPasswords.removeAll { $0 == password }
            s.decompressPasswords.insert(password, at: 0)
            if s.decompressPasswords.count > 50 { s.decompressPasswords = Array(s.decompressPasswords.prefix(50)) }
        }
    }

    /// 把密码加入压缩密码本（去重）。
    func rememberCompressPassword(_ password: String) {
        guard !password.isEmpty else { return }
        update { s in
            s.compressPasswords.removeAll { $0 == password }
            s.compressPasswords.insert(password, at: 0)
            if s.compressPasswords.count > 50 { s.compressPasswords = Array(s.compressPasswords.prefix(50)) }
        }
    }
}

extension Notification.Name {
    /// 压缩包内容或磁盘上的压缩包发生变化，打开的窗口需要刷新。
    /// object 为发生变化的压缩包 URL；userInfo["origin"] 标记发起变更的窗口，userInfo["selectPaths"] 为其期望恢复选中的路径。
    static let archivesDidChange = Notification.Name("archivesDidChange")
}
