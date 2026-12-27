import AppKit

/// 后台执行压缩/解压并驱动浮动进度面板。
final class OperationRunner {
    static let shared = OperationRunner()
    private let panel = ProgressPanelController()
    private let lock = NSLock()
    private var activeProcess: Process?
    private var runningCount = 0
    private var escMonitor: Any?
    /// 压缩/解压任务串行队列：进度面板与取消目标只有一份，多个任务并发会互相覆盖状态
    private let queue = DispatchQueue(label: "7zipgui.operations", qos: .userInitiated)

    init() {
        panel.onCancel = { [weak self] in self?.cancelActive() }
        // 主窗口为焦点窗口时 Esc 也能取消当前操作（对话框 / 模态面板的 Esc 不拦截）
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard event.keyCode == 53, mods.isEmpty else { return event }
            if NSApp.modalWindow != nil || NSApp.keyWindow?.sheetParent != nil { return event }
            guard WindowManager.shared.keyArchiveController != nil || NSApp.keyWindow == nil else { return event }
            guard self.isRunning else { return event }
            self.cancelActive()
            return nil
        }
    }

    deinit {
        if let escMonitor { NSEvent.removeMonitor(escMonitor) }
    }

    /// 是否有压缩/解压任务正在执行（线程安全，主线程菜单验证使用）。
    var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return runningCount > 0
    }

    private func setProcess(_ p: Process) {
        lock.lock()
        activeProcess = p
        lock.unlock()
    }

    private func clearProcess() {
        lock.lock()
        activeProcess = nil
        lock.unlock()
    }

    func cancelActive() {
        lock.lock()
        let p = activeProcess
        lock.unlock()
        if let p, p.isRunning { p.terminate() }
    }

    /// 节流地把进度推到主线程面板。
    private final class ProgressReporter {
        let panel: ProgressPanelController
        let total: Int64
        let start = Date()
        var lastPost = Date.distantPast
        var lastPercent: Double = -1

        init(panel: ProgressPanelController, total: Int64) {
            self.panel = panel
            self.total = total
        }

        func report(_ update: ProgressUpdate) {
            guard let pct = update.percent else { return }
            let now = Date()
            let isFinal = pct >= 100 && lastPercent < 100
            // 统一按 80ms 节流；仅 100% 完成帧额外放行一次，避免 99.5% 附近高频刷新主线程。
            if now.timeIntervalSince(lastPost) < 0.08 && !isFinal { return }
            lastPost = now
            lastPercent = pct
            let elapsed = now.timeIntervalSince(start)
            var detail: String
            if total > 0 {
                let processed = Int64(Double(total) * pct / 100.0)
                detail = "\(formatBytes(processed))/\(formatBytes(total))"
                if pct > 0.5 && pct < 99.5 {
                    let remaining = elapsed * (100.0 - pct) / pct
                    detail += " · 大约 \(formatRemaining(remaining))"
                } else if pct >= 99.5 {
                    detail += " · 即将完成"
                }
            } else {
                detail = "已完成 \(Int(pct))%"
            }
            DispatchQueue.main.async { [panel] in
                panel.update(percent: pct, detail: detail)
            }
        }
    }

    /// 压缩/解压共用的执行骨架：串行排队 → 显示进度面板 → 后台执行 → 主线程收尾（隐藏面板、成功动作、发通知、回调）。
    /// `affectedArchive` 非 nil 且操作成功时，才在主线程发出 `.archivesDidChange`（object 为对应压缩包 URL）。
    private func run(title: String, totalBytes: Int64, affectedArchive: URL? = nil,
                     work: @escaping (_ reporter: ProgressReporter, _ register: @escaping (Process) -> Void) throws -> Void,
                     onSuccess: @escaping () -> Void,
                     completion: ((Result<Void, Error>) -> Void)?) {
        queue.async {
            self.lock.lock()
            self.runningCount += 1
            self.lock.unlock()
            DispatchQueue.main.async { self.panel.show(title: title) }
            let reporter = ProgressReporter(panel: self.panel, total: totalBytes)
            let result: Result<Void, Error>
            do {
                let register: (Process) -> Void = { p in self.setProcess(p) }
                try work(reporter, register)
                result = .success(())
            } catch {
                result = .failure(error)
            }
            self.clearProcess()
            self.lock.lock()
            self.runningCount -= 1
            self.lock.unlock()
            DispatchQueue.main.async {
                self.panel.hide()
                if case .success = result {
                    onSuccess()
                    if let affectedArchive {
                        NotificationCenter.default.post(name: .archivesDidChange, object: affectedArchive)
                    }
                }
                completion?(result)
            }
        }
    }

    func extract(archive: URL, entries: [String]?, destination: URL, overwrite: OverwriteMode, password: String?,
                 title: String, totalBytes: Int64, deleteArchive: Bool, openFolder: Bool,
                 completion: ((Result<Void, Error>) -> Void)? = nil) {
        run(title: title, totalBytes: totalBytes, affectedArchive: deleteArchive ? archive : nil, work: { reporter, register in
            try SevenZip.shared.extract(archive: archive, entries: entries, to: destination, password: password,
                                        overwrite: overwrite, onProgress: { reporter.report($0) }, register: register)
            // 删除原压缩包放到后台队列执行，避免大文件/网络卷场景阻塞主线程。
            if deleteArchive { try? FileManager.default.removeItem(at: archive) }
        }, onSuccess: {
            if openFolder { NSWorkspace.shared.open(destination) }
        }, completion: completion)
    }

    func compress(archive: URL, sources: [URL], options: CompressionOptions, title: String, totalBytes: Int64,
                  deleteOriginals: Bool, openFolder: Bool, completion: ((Result<Void, Error>) -> Void)? = nil) {
        run(title: title, totalBytes: totalBytes, affectedArchive: archive, work: { reporter, register in
            try SevenZip.shared.add(archive: archive, sources: sources, options: options,
                                    onProgress: { reporter.report($0) }, register: register)
            if deleteOriginals {
                // 防御性过滤：绝不删除包含刚生成压缩包的源目录，也绝不删除与压缩包同路径的源；
                // 批量删除在后台队列执行，避免主线程卡顿。
                for s in sources where !CompressionTargetCheck.sourceContainsTarget(source: s, target: archive) {
                    try? FileManager.default.removeItem(at: s)
                }
            }
        }, onSuccess: {
            if openFolder { NSWorkspace.shared.open(archive.deletingLastPathComponent()) }
        }, completion: completion)
    }
}

/// 高层业务流程（密码解析、对话框、进度面板的组合）。
enum Workflow {
    private static var sheetKey: UInt8 = 0

    static func isCancelled(_ error: Error) -> Bool {
        if case SevenZipError.cancelled = error { return true }
        return false
    }

    static func totalSize(of urls: [URL]) -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        for url in urls {
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            if values?.isDirectory == true {
                if let en = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) {
                    for case let f as URL in en {
                        if let v = try? f.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), v.isRegularFile == true {
                            total += Int64(v.fileSize ?? 0)
                        }
                    }
                }
            } else {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
    }

    // MARK: - 密码交互

    /// 反复弹窗要求输入密码，直到 `verify` 通过或用户取消。
    /// `verify` 在后台队列执行，通过 `done` 回传校验结果；成功后在主线程自动记住密码并回调。
    private static func promptValidPassword<Value>(archive: URL, title: String,
                                                   verify: @escaping (String, @escaping (Result<Value, Error>) -> Void) -> Void,
                                                   completion: @escaping (Result<(Value, String), Error>) -> Void) {
        var wrong = false
        func ask() {
            let message = wrong ? "密码错误，请重新输入。" : "「\(archive.lastPathComponent)」已加密，请输入密码。"
            guard let entered = Dialogs.promptPassword(title: title, message: message,
                                                       initial: "", showRemember: true, remember: true) else {
                completion(.failure(SevenZipError.cancelled))
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                verify(entered.password) { result in
                    DispatchQueue.main.async {
                        switch result {
                        case .success(let value):
                            if entered.remember && SettingsStore.shared.settings.autoSavePasswords {
                                SettingsStore.shared.rememberDecompressPassword(entered.password)
                            }
                            completion(.success((value, entered.password)))
                        case .failure(SevenZipError.passwordRequired):
                            wrong = true
                            ask()
                        case .failure(let error):
                            completion(.failure(error))
                        }
                    }
                }
            }
        }
        ask()
    }

    // MARK: - 打开压缩包（含密码）

    static func openArchive(at url: URL, window: NSWindow?, completion: @escaping (Result<(ArchiveInfo, String?), Error>) -> Void) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            completion(.failure(SevenZipError.failed(code: -1, message: "文件不存在：\(url.path)")))
            return
        }
        runInBackground({ try SevenZip.shared.list(archive: url) }) { result in
            switch result {
            case .success(let info):
                completion(.success((info, nil)))
            case .failure(SevenZipError.passwordRequired):
                tryPasswordBookOrPrompt(url: url, title: "请输入压缩文件的密码",
                                        verify: { password, done in
                                            do { done(.success(try SevenZip.shared.list(archive: url, password: password))) }
                                            catch { done(.failure(error)) }
                                        },
                                        completion: { result in
                                            switch result {
                                            case .success(let (info, pw)): completion(.success((info, pw)))
                                            case .failure(let error): completion(.failure(error))
                                            }
                                        })
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    /// 统一密码流程：先在后台逐个尝试密码本，全部失败再回主线程弹窗循环校验。
    private static func tryPasswordBookOrPrompt<Value>(url: URL, title: String,
                                                       verify: @escaping (String, @escaping (Result<Value, Error>) -> Void) -> Void,
                                                       completion: @escaping (Result<(Value, String), Error>) -> Void) {
        let settings = SettingsStore.shared.settings
        let candidates = settings.autoTryPasswords ? settings.decompressPasswords : []
        DispatchQueue.global(qos: .userInitiated).async {
            for pw in candidates {
                if let value = try? listWithPassword(verify, password: pw) {
                    DispatchQueue.main.async { completion(.success((value, pw))) }
                    return
                }
            }
            DispatchQueue.main.async {
                promptValidPassword(archive: url, title: title, verify: verify) { result in
                    switch result {
                    case .success(let (value, password)): completion(.success((value, password)))
                    case .failure(let error): completion(.failure(error))
                    }
                }
            }
        }
    }

    /// 在后台队列同步执行一次密码校验（把回调式 verify 包装成同步结果）。
    private static func listWithPassword<Value>(_ verify: @escaping (String, @escaping (Result<Value, Error>) -> Void) -> Void,
                                                password: String) throws -> Value {
        let semaphore = DispatchSemaphore(value: 0)
        var outcome: Result<Value, Error>!
        verify(password) { result in
            outcome = result
            semaphore.signal()
        }
        semaphore.wait()
        return try outcome.get()
    }

    // MARK: - 解压

    /// 弹出解压对话框，确认后执行解压。
    static func showExtractDialog(archive: URL, info: ArchiveInfo?, entries: [String]?, title: String,
                                  window: NSWindow?, knownPassword: String?, onPasswordFound: @escaping (String) -> Void) {
        guard let window else { return }
        let controller = ExtractSheetController(archiveURL: archive, title: title, settings: SettingsStore.shared.settings)
        objc_setAssociatedObject(window, &sheetKey, controller, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        window.beginSheet(controller.window) { response in
            objc_setAssociatedObject(window, &sheetKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            guard response == .OK, let result = controller.result else { return }
            extract(archive: archive, info: info, entries: entries, destination: result.destination,
                    overwrite: result.overwrite, knownPassword: knownPassword,
                    deleteArchive: result.deleteArchive, openFolder: result.openFolder,
                    window: window, onPasswordFound: onPasswordFound)
        }
    }

    /// 仅当所选条目本身（或所选目录的后代）包含加密内容时才需要密码。
    /// 混合加密的 zip 中提取未加密文件时不再被要求输入密码。
    static func selectionNeedsPassword(info: ArchiveInfo, entries: [String]?) -> Bool {
        guard info.hasEncryptedEntries else { return false }
        guard let entries, !entries.isEmpty else { return true }
        return info.allNodes.contains { node in
            guard node.isEncrypted else { return false }
            return entries.contains { entry in node.path == entry || node.path.hasPrefix(entry + "/") }
        }
    }

    static func extract(archive: URL, info: ArchiveInfo?, entries: [String]?, destination: URL, overwrite: OverwriteMode,
                        knownPassword: String?, deleteArchive: Bool, openFolder: Bool, window: NSWindow?,
                        onPasswordFound: ((String) -> Void)? = nil,
                        completion: ((Result<Void, Error>) -> Void)? = nil) {
        let proceed: (String?) -> Void = { password in
            if let password, password != knownPassword { onPasswordFound?(password) }
            let title: String
            if let entries, !entries.isEmpty {
                title = entries.count == 1 ? "正在提取「\((entries[0] as NSString).lastPathComponent)」" : "正在提取 \(entries.count) 个项目"
            } else {
                title = "正在解压「\(archive.lastPathComponent)」"
            }
            var total: Int64 = 0
            if let info {
                if let entries, !entries.isEmpty {
                    let set = Set(entries)
                    total = info.allNodes.filter { set.contains($0.path) && !$0.isDirectory }.reduce(0) { $0 + $1.size }
                } else {
                    total = info.totalSize
                }
            }
            OperationRunner.shared.extract(archive: archive, entries: entries, destination: destination, overwrite: overwrite,
                                           password: password, title: title, totalBytes: total, deleteArchive: deleteArchive,
                                           openFolder: openFolder) { result in
                if case .failure(let error) = result, !isCancelled(error) {
                    // 这里保持同步弹窗：completion 会驱动 Finder 队列继续处理下一个压缩包，需等用户确认错误后再继续
                    Dialogs.alert("解压失败", message: error.localizedDescription)
                }
                completion?(result)
            }
        }
        let needsPassword = info.map { selectionNeedsPassword(info: $0, entries: entries) } ?? false
        guard needsPassword else { proceed(nil); return }
        if let knownPassword, !knownPassword.isEmpty { proceed(knownPassword); return }
        tryPasswordBookOrPrompt(url: archive, title: "请输入压缩文件的密码",
                                verify: { password, done in
                                    done(SevenZip.shared.test(archive: archive, password: password)
                                         ? .success(()) : .failure(SevenZipError.passwordRequired))
                                },
                                completion: { result in
                                    switch result {
                                    case .success(let (_, password)): proceed(password)
                                    case .failure(let error): completion?(.failure(error))
                                    }
                                })
    }

    // MARK: - 压缩

    static func compress(archive: URL, sources: [URL], options: CompressionOptions, deleteOriginals: Bool,
                         openFolder: Bool, completion: ((Result<Void, Error>) -> Void)? = nil) {
        let total = totalSize(of: sources)
        let title: String
        if sources.count == 1, let first = sources.first {
            title = "正在压缩「\(first.lastPathComponent)」成「\(archive.lastPathComponent)」"
        } else {
            title = "正在压缩 \(sources.count) 个项目成「\(archive.lastPathComponent)」"
        }
        OperationRunner.shared.compress(archive: archive, sources: sources, options: options, title: title,
                                        totalBytes: total, deleteOriginals: deleteOriginals, openFolder: openFolder) { result in
            if case .failure(let error) = result, !isCancelled(error) {
                Dialogs.alert("压缩失败", message: error.localizedDescription)
            }
            completion?(result)
        }
    }

    /// 弹出「自定义压缩」对话框。
    static func showCompressDialog(sources: [URL], window: NSWindow?, suggestedName: String? = nil,
                                   suggestedDir: URL? = nil, completion: ((CompressDialogResult?) -> Void)? = nil) {
        guard let window else { return }
        let controller = CompressSheetController(sources: sources, settings: SettingsStore.shared.settings,
                                                 suggestedName: suggestedName, suggestedDir: suggestedDir)
        objc_setAssociatedObject(window, &sheetKey, controller, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        window.beginSheet(controller.window) { response in
            let result = response == .OK ? controller.result : nil
            objc_setAssociatedObject(window, &sheetKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            guard let result else {
                completion?(nil)
                return
            }
            compress(archive: result.archiveURL, sources: sources, options: result.options,
                     deleteOriginals: result.deleteOriginals, openFolder: result.openFolder) { _ in
                completion?(result)
            }
        }
    }

    /// Finder 右键 / 快速动作：压缩为 7z / zip（可加密、可单独打包）。
    static func quickCompress(paths: [URL], format: ArchiveFormat, level: Int, encrypt: Bool, separate: Bool) {
        guard !paths.isEmpty else { return }
        let settings = SettingsStore.shared.settings
        var options = settings.defaultCompressionOptions()
        options.format = format
        options.level = level
        options.solid = true
        options.volumeSize = ""
        options.encryptNames = false
        if encrypt {
            var pw = settings.encryptPassword
            if pw.isEmpty {
                guard let entered = Dialogs.promptPassword(title: "设置加密密码", message: "请输入用于加密压缩的密码。",
                                                           initial: "", showRemember: true, remember: true), !entered.password.isEmpty else { return }
                pw = entered.password
                SettingsStore.shared.update { $0.encryptPassword = pw }
                if entered.remember { SettingsStore.shared.rememberCompressPassword(pw) }
            }
            options.password = pw
        } else {
            options.password = ""
        }

        if separate {
            var queue = paths
            func next() {
                guard !queue.isEmpty else { return }
                let item = queue.removeFirst()
                let base = ArchiveNaming.baseName(for: item)
                let target = ArchiveNaming.uniqueFileURL(for: item.deletingLastPathComponent().appendingPathComponent("\(base).\(format.fileExtension)"))
                compress(archive: target, sources: [item], options: options, deleteOriginals: false,
                         openFolder: settings.openFolderAfterCompress) { _ in next() }
            }
            next()
        } else {
            let dir = paths[0].deletingLastPathComponent()
            let target = ArchiveNaming.uniqueFileURL(for: dir.appendingPathComponent("归档.\(format.fileExtension)"))
            compress(archive: target, sources: paths, options: options, deleteOriginals: false,
                     openFolder: settings.openFolderAfterCompress)
        }
    }
}
