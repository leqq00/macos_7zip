import AppKit

/// 处理 Finder 扩展 / URL scheme（sevenzip://action/<name>?paths=<base64url>）触发的动作。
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
            handle(action: action, paths: paths)
        }
    }

    static func handle(action: String, paths: [String]) {
        // 动作名由共享枚举统一校验，未知动作直接忽略
        guard let act = FinderProtocol.Action(rawValue: action) else { return }
        let urls = paths.map { URL(fileURLWithPath: $0) }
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

    private static func setEncryptPassword() {
        let current = SettingsStore.shared.settings.encryptPassword
        guard let entered = Dialogs.promptPassword(title: "设置加密密码",
                                                   message: "设置后，「加密压缩」操作将使用此密码。",
                                                   initial: current, showRemember: true, remember: true),
              !entered.password.isEmpty else { return }
        SettingsStore.shared.update { $0.encryptPassword = entered.password }
        if entered.remember { SettingsStore.shared.rememberCompressPassword(entered.password) }
        Dialogs.alert("已设置加密密码", message: "之后的「加密压缩」将使用新密码。", style: .informational)
    }

    private static func extractArchives(_ urls: [URL], separate: Bool, deleteArchive: Bool) {
        let archives = urls.filter { Workflow.isArchiveFile($0) }
        guard !archives.isEmpty else {
            Dialogs.alert("没有可解压的压缩包", message: "请选择压缩包文件后再试。")
            return
        }
        if deleteArchive {
            // URL scheme 可能被网页或其他进程伪造调用；删除原压缩包前必须由用户明确确认
            let names = archives.map { "· \($0.lastPathComponent)" }.joined(separator: "\n")
            guard Dialogs.confirm("确认解压并删除原压缩包？",
                                  message: "以下压缩包将在解压完成后被删除：\n\(names)\n\n只有当你主动选择了「解压并删除原压缩包」时才应继续。",
                                  okTitle: "解压并删除", destructive: true) else { return }
        }
        var queue = archives
        func next() {
            guard !queue.isEmpty else { return }
            let url = queue.removeFirst()
            let settings = SettingsStore.shared.settings
            let destination: URL
            if separate {
                destination = url.deletingLastPathComponent().appendingPathComponent(Workflow.archiveBaseName(url), isDirectory: true)
            } else {
                destination = url.deletingLastPathComponent()
            }
            let window = WindowManager.shared.ensureWindow()
            Workflow.openArchive(at: url, window: window) { result in
                switch result {
                case .success(let (info, pw)):
                    Workflow.extract(archive: url, info: info, entries: nil, destination: destination,
                                     overwrite: .overwrite, knownPassword: pw, deleteArchive: deleteArchive,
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
