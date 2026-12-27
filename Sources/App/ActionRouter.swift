import AppKit

/// 处理 Finder 扩展 / URL scheme（sevenzip://action/<name>?paths=<base64url>）触发的动作。
///
/// 安全策略：URL scheme 可被网页或其他进程伪造调用，因此
/// 1. 只接受绝对路径并标准化，过滤不存在的输入；
/// 2. 所有写操作（解压/压缩/删除原包）在来自 URL 时都先由用户确认；
/// 3. 解压冲突默认自动重命名，绝不静默覆盖已有文件。
enum ActionRouter {
    static func handle(url: URL) {
        guard url.scheme?.lowercased() == FinderProtocol.scheme else { return }
        let parts = url.pathComponents.filter { $0 != "/" }
        let action = parts.first ?? ""
        let encoded = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "paths" })?.value ?? ""
        let paths = FinderProtocol.decodePaths(encoded)
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            handle(action: action, paths: paths, viaURLScheme: true)
        }
    }

    static func handle(action: String, paths: [String], viaURLScheme: Bool = false) {
        // 动作名由共享枚举统一校验，未知动作直接忽略
        guard let act = FinderProtocol.Action(rawValue: action) else { return }
        let urls = sanitizedPaths(paths)
        guard !urls.isEmpty || act == .setPassword else {
            if viaURLScheme {
                Dialogs.alert("请求无效", message: "没有可处理的文件（路径必须是已存在的绝对路径）。")
            }
            return
        }
        // URL scheme 来源的写操作统一二次确认，防止网页或其它进程伪造调用
        if viaURLScheme && isMutating(act) {
            guard confirmExternalAction(act, urls: urls) else { return }
        }
        switch act {
        case .extractSeparate:
            extractArchives(urls, separate: true, deleteArchive: false)
        case .extractSeparateDelete:
            extractArchives(urls, separate: true, deleteArchive: true)
        case .extractHere:
            extractArchives(urls, separate: false, deleteArchive: false)
        case .extractHereDelete:
            extractArchives(urls, separate: false, deleteArchive: true)

        case .quick7z: Workflow.quickCompress(paths: urls, format: .sevenZip, level: 1, encrypt: false, separate: false)
        case .quickZip: Workflow.quickCompress(paths: urls, format: .zip, level: 1, encrypt: false, separate: false)
        case .quick7zSeparate: Workflow.quickCompress(paths: urls, format: .sevenZip, level: 1, encrypt: false, separate: true)
        case .quickZipSeparate: Workflow.quickCompress(paths: urls, format: .zip, level: 1, encrypt: false, separate: true)

        case .compress7z: Workflow.quickCompress(paths: urls, format: .sevenZip, level: 5, encrypt: false, separate: false)
        case .compressZip: Workflow.quickCompress(paths: urls, format: .zip, level: 5, encrypt: false, separate: false)
        case .compress7zSeparate: Workflow.quickCompress(paths: urls, format: .sevenZip, level: 5, encrypt: false, separate: true)
        case .compressZipSeparate: Workflow.quickCompress(paths: urls, format: .zip, level: 5, encrypt: false, separate: true)

        case .encrypt7z: Workflow.quickCompress(paths: urls, format: .sevenZip, level: 5, encrypt: true, separate: false)
        case .encryptZip: Workflow.quickCompress(paths: urls, format: .zip, level: 5, encrypt: true, separate: false)
        case .encrypt7zSeparate: Workflow.quickCompress(paths: urls, format: .sevenZip, level: 5, encrypt: true, separate: true)
        case .encryptZipSeparate: Workflow.quickCompress(paths: urls, format: .zip, level: 5, encrypt: true, separate: true)

        case .customCompress:
            WindowManager.shared.showCompressDialog(sources: urls)

        case .setPassword:
            setEncryptPassword()

        case .open:
            for u in urls { WindowManager.shared.openArchive(at: u) }
        }
    }

    /// 只保留绝对路径、已存在且标准化后的文件 URL，避免 URL 注入相对路径或伪造不存在路径。
    static func sanitizedPaths(_ paths: [String]) -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        for raw in paths {
            guard raw.hasPrefix("/"), !raw.contains("\0") else { continue }
            let url = URL(fileURLWithPath: raw).standardizedFileURL
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            guard seen.insert(url.path).inserted else { continue }
            result.append(url)
        }
        return result
    }

    static func isMutating(_ action: FinderProtocol.Action) -> Bool {
        switch action {
        case .open, .customCompress, .setPassword:
            return false
        default:
            return true
        }
    }

    private static func actionTitle(_ action: FinderProtocol.Action) -> String {
        switch action {
        case .extractSeparate: return "解压到单独文件夹"
        case .extractSeparateDelete: return "解压到单独文件夹并删除原压缩包"
        case .extractHere: return "解压到当前文件夹"
        case .extractHereDelete: return "解压到当前文件夹并删除原压缩包"
        case .quick7z: return "秒速打包为“归档.7z”"
        case .quickZip: return "秒速打包为“归档.zip”"
        case .quick7zSeparate: return "秒速打包到单独的 7Z"
        case .quickZipSeparate: return "秒速打包到单独的 zip"
        case .compress7z: return "压缩为“归档.7z”"
        case .compressZip: return "压缩为“归档.zip”"
        case .compress7zSeparate: return "压缩到单独的 7Z"
        case .compressZipSeparate: return "压缩到单独的 zip"
        case .encrypt7z: return "加密压缩为“归档.7z”"
        case .encryptZip: return "加密压缩为“归档.zip”"
        case .encrypt7zSeparate: return "加密压缩到单独的 7Z"
        case .encryptZipSeparate: return "加密压缩到单独的 zip"
        case .customCompress: return "自定义压缩"
        case .setPassword: return "设置加密密码"
        case .open: return "用 7-Zip GUI 打开"
        }
    }

    private static func confirmExternalAction(_ action: FinderProtocol.Action, urls: [URL]) -> Bool {
        let destructive = action == .extractHereDelete || action == .extractSeparateDelete
        let names = urls.prefix(8).map { "· \($0.lastPathComponent)" }.joined(separator: "\n")
        let more = urls.count > 8 ? "\n… 共 \(urls.count) 个项目" : ""
        return Dialogs.confirm("确认执行「\(actionTitle(action))」？",
                               message: "该操作由外部链接（sevenzip://）请求执行，请确认是否为你在访达中选择的操作：\n\(names)\(more)",
                               okTitle: "继续", destructive: destructive)
    }

    private static func setEncryptPassword() {
        // 不预填已保存的当前密码：外部触发的弹窗不应暴露旧密码
        guard let entered = Dialogs.promptPassword(title: "设置加密密码",
                                                   message: "设置后，「加密压缩」操作将使用此密码。",
                                                   initial: "", showRemember: true, remember: true),
              !entered.password.isEmpty else { return }
        SettingsStore.shared.update { $0.encryptPassword = entered.password }
        if entered.remember { SettingsStore.shared.rememberCompressPassword(entered.password) }
        Dialogs.alert("已设置加密密码", message: "之后的「加密压缩」将使用新密码。", style: .informational)
    }

    private static func extractArchives(_ urls: [URL], separate: Bool, deleteArchive: Bool) {
        let archives = urls.filter { ArchiveNaming.isArchiveFile($0) }
        guard !archives.isEmpty else {
            Dialogs.alert("没有可解压的压缩包", message: "请选择压缩包文件后再试。")
            return
        }
        var queue = archives
        func next() {
            guard !queue.isEmpty else { return }
            let url = queue.removeFirst()
            let settings = SettingsStore.shared.settings
            let destination: URL
            if separate {
                destination = url.deletingLastPathComponent().appendingPathComponent(ArchiveNaming.baseName(for: url), isDirectory: true)
            } else {
                destination = url.deletingLastPathComponent()
            }
            let window = WindowManager.shared.ensureWindow()
            Workflow.openArchive(at: url, window: window) { result in
                switch result {
                case .success(let (info, pw)):
                    Workflow.extract(archive: url, info: info, entries: nil, destination: destination,
                                     // Finder 快捷解压使用自动重命名策略，绝不静默覆盖已有文件
                                     overwrite: .rename, knownPassword: pw, deleteArchive: deleteArchive,
                                     openFolder: settings.openFolderAfterExtract, window: window, completion: { _ in
                        next()
                    })
                case .failure(let error):
                    if !Workflow.isCancelled(error) {
                        Dialogs.alert("解压失败", message: "「\(url.lastPathComponent)」：\(error.localizedDescription)")
                    }
                    next()
                }
            }
        }
        next()
    }
}
