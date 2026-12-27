import AppKit

@MainActor
enum SnapshotTool {
    static func run(archivePath: String, outputPath: String, preferring substring: String? = nil) -> Int32 {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        if ProcessInfo.processInfo.environment["ZIP7_SNAPSHOT_LIGHT"] != "0" {
            app.appearance = NSAppearance(named: .aqua)
        }
        // 对话框预览（开发辅助）：--snapshot --compress-dialog out.png / --extract-dialog out.png / --settings out.png / --exclude-dialog out.png / --file-types out.png / --shortcuts out.png
        if archivePath == "--compress-dialog" || archivePath == "--extract-dialog" || archivePath == "--settings" || archivePath == "--exclude-dialog" || archivePath == "--file-types" || archivePath == "--shortcuts" {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            if archivePath == "--shortcuts" {
                let alert = ShortcutHelp.makeAlert()
                alert.layout()
                return render(view: alert.window.contentView!, to: outputPath)
            } else if archivePath == "--compress-dialog" {
                let c = CompressSheetController(sources: [URL(fileURLWithPath: "/tmp/示例文件.txt"), URL(fileURLWithPath: "/tmp/示例文件夹")],
                                                settings: SettingsStore.shared.settings)
                return render(view: c.window.contentView!, to: outputPath)
            } else if archivePath == "--settings" {
                let c = SettingsWindowController()
                c.window?.layoutIfNeeded()
                return render(view: c.window!.contentView!, to: outputPath)
            } else if archivePath == "--file-types" {
                let c = FileTypeWindowController()
                c.window?.layoutIfNeeded()
                return render(view: c.window!.contentView!, to: outputPath)
            } else if archivePath == "--exclude-dialog" {
                let alert = NSAlert()
                alert.messageText = "自定义排除规则"
                alert.informativeText = "每行一个模式，支持 * 和 ? 通配符；对任意层级的文件和文件夹递归生效。例如：__MACOSX、.DS_Store、._*、node_modules、*.log"
                alert.addButton(withTitle: "确定")
                alert.addButton(withTitle: "取消")
                let container = FlippedView(frame: NSRect(x: 0, y: 0, width: 380, height: 156))
                let editor = ExcludeRulesEditorView(patterns: CompressionExclusions.defaults, width: 380, height: 126)
                editor.frame = NSRect(x: 0, y: 0, width: 380, height: 126)
                container.addSubview(editor)
                let reset = FocusableButton(title: "恢复默认", target: nil, action: nil)
                reset.bezelStyle = .rounded
                reset.controlSize = .small
                reset.font = NSFont.systemFont(ofSize: 12)
                reset.frame = NSRect(x: 0, y: 132, width: 88, height: 24)
                container.addSubview(reset)
                alert.accessoryView = container
                alert.layout()
                return render(view: alert.window.contentView!, to: outputPath)
            } else {
                let c = ExtractSheetController(archiveURL: URL(fileURLWithPath: "/tmp/示例压缩包.zip"), title: "全部解压",
                                               settings: SettingsStore.shared.settings)
                return render(view: c.window.contentView!, to: outputPath)
            }
        }
        let controller = ArchiveWindowController()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        if archivePath != "-" {
            controller.loadArchive(URL(fileURLWithPath: archivePath))
            let deadline = Date().addingTimeInterval(10)
            while controller.archiveInfo == nil && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            }
            guard controller.archiveInfo != nil else {
                print("snapshot: 无法加载压缩包 \(archivePath)")
                return 1
            }
            controller.selectFirstFileForSnapshot(preferring: substring)
            RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        } else {
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        guard let window = controller.window, let view = window.contentView else { return 1 }
        window.layoutIfNeeded()
        return render(view: view, to: outputPath)
    }

    /// 把视图离屏渲染为 PNG（合成到浅色背景上，避免 NSVisualEffectView 在离屏渲染中透明）。
    private static func render(view: NSView, to outputPath: String) -> Int32 {
        view.layoutSubtreeIfNeeded()
        let bounds = view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return 1 }
        view.cacheDisplay(in: bounds, to: rep)
        let finalImage = NSImage(size: bounds.size)
        finalImage.lockFocus()
        NSColor(calibratedRed: 0.92, green: 0.93, blue: 0.95, alpha: 1).setFill()
        bounds.fill()
        let layerImage = NSImage(size: bounds.size)
        layerImage.addRepresentation(rep)
        layerImage.draw(in: bounds)
        finalImage.unlockFocus()
        guard let tiff = finalImage.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return 1 }
        do {
            try png.write(to: URL(fileURLWithPath: outputPath))
            print("snapshot saved: \(outputPath) (\(Int(bounds.width))x\(Int(bounds.height)))")
            return 0
        } catch {
            print("snapshot: 写入失败 \(error)")
            return 1
        }
    }
}
