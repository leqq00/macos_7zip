import AppKit

/// 处理 Finder 扩展 / URL scheme（sevenzip://action/<name>?paths=<base64url>）触发的动作，主 Actor 隔离。
///
/// 安全策略：URL scheme 可被网页或其他进程伪造调用，因此
/// 1. 只接受绝对路径并标准化，过滤不存在的输入；
/// 2. 所有写操作（解压/压缩/删除原包）在来自 URL 时都先由用户确认；
/// 3. 解压冲突默认自动重命名，绝不静默覆盖已有文件。
///
/// 通过 `dependencies` 可注入确认框与动作分发，自动化测试无需真实弹窗或执行压缩。
@MainActor
enum ActionRouter {
    struct Dependencies {
        var confirm: @MainActor (_ title: String, _ message: String, _ okTitle: String, _ destructive: Bool) -> Bool
        var alert: @MainActor (_ title: String, _ message: String) -> Void
        var quickCompress: @MainActor (_ paths: [URL], _ format: ArchiveFormat, _ level: Int, _ encrypt: Bool, _ separate: Bool) -> Void
        var customCompress: @MainActor (_ paths: [URL]) -> Void
        var setPassword: @MainActor () -> Void
        var open: @MainActor (_ paths: [URL]) -> Void
        var extractArchives: @MainActor (_ urls: [URL], _ separate: Bool, _ deleteArchive: Bool) -> Void
    }

    static var dependencies = Dependencies(
        confirm: { Dialogs.confirm($0, message: $1, okTitle: $2, destructive: $3) },
        alert: { Dialogs.alert($0, message: $1) },
        quickCompress: { Workflow.quickCompress(paths: $0, format: $1, level: $2, encrypt: $3, separate: $4) },
        customCompress: { WindowManager.shared.showCompressDialog(sources: $0) },
        setPassword: { setEncryptPasswordLive() },
        open: { urls in for u in urls { WindowManager.shared.openArchive(at: u) } },
        extractArchives: { extractArchivesLive($0, separate: $1, deleteArchive: $2) }
    )

    /// 恢复真实依赖（测试结束后调用）。
    static func resetDependencies() {
        dependencies = Dependencies(
            confirm: { Dialogs.confirm($0, message: $1, okTitle: $2, destructive: $3) },
            alert: { Dialogs.alert($0, message: $1) },
            quickCompress: { Workflow.quickCompress(paths: $0, format: $1, level: $2, encrypt: $3, separate: $4) },
            customCompress: { WindowManager.shared.showCompressDialog(sources: $0) },
            setPassword: { setEncryptPasswordLive() },
            open: { urls in for u in urls { WindowManager.shared.openArchive(at: u) } },
            extractArchives: { extractArchivesLive($0, separate: $1, deleteArchive: $2) }
        )
    }

    static func handle(url: URL) {
        guard url.scheme?.lowercased() == FinderProtocol.scheme else { return }
        let parts = url.pathComponents.filter { $0 != "/" }
        let action = parts.first ?? ""
        let encoded = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "paths" })?.value ?? ""
        let paths = FinderProtocol.decodePaths(encoded)
        NSApp.activate(ignoringOtherApps: true)
        handle(action: action, paths: paths, viaURLScheme: true)
    }

    static func handle(action: String, paths: [String], viaURLScheme: Bool = false) {
        // 动作名由共享枚举统一校验，未知动作直接忽略
        guard let act = FinderProtocol.Action(rawValue: action) else { return }
        let urls = sanitizedPaths(paths)
        guard !urls.isEmpty || act == .setPassword else {
            if viaURLScheme {
                dependencies.alert(L("请求无效"), L("没有可处理的文件（路径必须是已存在的绝对路径）。"))
            }
            return
        }
        // URL scheme 来源的写操作统一二次确认，防止网页或其它进程伪造调用
        if viaURLScheme && isMutating(act) {
            guard confirmExternalAction(act, urls: urls) else { return }
        }
        switch act {
        case .extractSeparate:
            dependencies.extractArchives(urls, true, false)
        case .extractSeparateDelete:
            dependencies.extractArchives(urls, true, true)
        case .extractHere:
            dependencies.extractArchives(urls, false, false)
        case .extractHereDelete:
            dependencies.extractArchives(urls, false, true)

        case .quick7z: dependencies.quickCompress(urls, .sevenZip, 1, false, false)
        case .quickZip: dependencies.quickCompress(urls, .zip, 1, false, false)
        case .quick7zSeparate: dependencies.quickCompress(urls, .sevenZip, 1, false, true)
        case .quickZipSeparate: dependencies.quickCompress(urls, .zip, 1, false, true)

        case .compress7z: dependencies.quickCompress(urls, .sevenZip, 5, false, false)
        case .compressZip: dependencies.quickCompress(urls, .zip, 5, false, false)
        case .compress7zSeparate: dependencies.quickCompress(urls, .sevenZip, 5, false, true)
        case .compressZipSeparate: dependencies.quickCompress(urls, .zip, 5, false, true)

        case .encrypt7z: dependencies.quickCompress(urls, .sevenZip, 5, true, false)
        case .encryptZip: dependencies.quickCompress(urls, .zip, 5, true, false)
        case .encrypt7zSeparate: dependencies.quickCompress(urls, .sevenZip, 5, true, true)
        case .encryptZipSeparate: dependencies.quickCompress(urls, .zip, 5, true, true)

        case .customCompress:
            dependencies.customCompress(urls)

        case .setPassword:
            dependencies.setPassword()

        case .open:
            dependencies.open(urls)
        }
    }

    /// 只保留绝对路径、已存在且标准化后的文件 URL，避免 URL 注入相对路径或伪造不存在路径。
    nonisolated static func sanitizedPaths(_ paths: [String]) -> [URL] {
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

    nonisolated static func isMutating(_ action: FinderProtocol.Action) -> Bool {
        switch action {
        case .open, .customCompress, .setPassword:
            return false
        default:
            return true
        }
    }

    nonisolated static func actionTitle(_ action: FinderProtocol.Action) -> String {
        switch action {
        case .extractSeparate: return L("解压到单独文件夹")
        case .extractSeparateDelete: return L("解压到单独文件夹并删除原压缩包")
        case .extractHere: return L("解压到当前文件夹")
        case .extractHereDelete: return L("解压到当前文件夹并删除原压缩包")
        case .quick7z: return L("秒速打包为“归档.7z”")
        case .quickZip: return L("秒速打包为“归档.zip”")
        case .quick7zSeparate: return L("秒速打包到单独的 7Z")
        case .quickZipSeparate: return L("秒速打包到单独的 zip")
        case .compress7z: return L("压缩为“归档.7z”")
        case .compressZip: return L("压缩为“归档.zip”")
        case .compress7zSeparate: return L("压缩到单独的 7Z")
        case .compressZipSeparate: return L("压缩到单独的 zip")
        case .encrypt7z: return L("加密压缩为“归档.7z”")
        case .encryptZip: return L("加密压缩为“归档.zip”")
        case .encrypt7zSeparate: return L("加密压缩到单独的 7Z")
        case .encryptZipSeparate: return L("加密压缩到单独的 zip")
        case .customCompress: return L("自定义压缩")
        case .setPassword: return L("设置加密密码")
        case .open: return L("用 7-Zip GUI 打开")
        }
    }

    private static func confirmExternalAction(_ action: FinderProtocol.Action, urls: [URL]) -> Bool {
        let destructive = action == .extractHereDelete || action == .extractSeparateDelete
        let names = urls.prefix(8).map { "· \($0.lastPathComponent)" }.joined(separator: "\n")
        let more = urls.count > 8 ? L("\n… 共 %@ 个项目", String(describing: urls.count)) : ""
        return dependencies.confirm(L("确认执行「%@」？", String(describing: actionTitle(action))),
                                    L("该操作由外部链接（sevenzip://）请求执行，请确认是否为你在访达中选择的操作：\n%@%@", String(describing: names), String(describing: more)),
                                    L("继续"), destructive)
    }

    private static func setEncryptPasswordLive() {
        // 不预填已保存的当前密码：外部触发的弹窗不应暴露旧密码
        guard let entered = Dialogs.promptPassword(title: L("设置加密密码"),
                                                   message: L("设置后，「加密压缩」操作将使用此密码。"),
                                                   initial: "", showRemember: true, remember: true),
              !entered.password.isEmpty else { return }
        SettingsStore.shared.update { $0.encryptPassword = entered.password }
        if entered.remember { SettingsStore.shared.rememberCompressPassword(entered.password) }
        Dialogs.alert(L("已设置加密密码"), message: L("之后的「加密压缩」将使用新密码。"), style: .informational)
    }

    private static func extractArchivesLive(_ urls: [URL], separate: Bool, deleteArchive: Bool) {
        let archives = urls.filter { ArchiveNaming.isArchiveFile($0) }
        guard !archives.isEmpty else {
            Dialogs.alert(L("没有可解压的压缩包"), message: L("请选择压缩包文件后再试。"))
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
                        Dialogs.alert(L("解压失败"), message: "「\(url.lastPathComponent)」：\(error.localizedDescription)")
                    }
                    next()
                }
            }
        }
        next()
    }
}
