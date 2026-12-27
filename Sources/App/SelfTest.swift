import AppKit

/// 无界面自测：验证压缩、解压、列表解析、加密、修改、tar.gz 透明处理等核心能力。
enum SelfTest {
    static func run() -> Bool {
        let z = SevenZip.shared
        print("7zz binary: \(z.binaryURL.path)")
        guard FileManager.default.isExecutableFile(atPath: z.binaryURL.path) else {
            print("FAIL: 找不到 7zz（可通过 ZIP7_7ZZ_PATH 指定）")
            return false
        }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("7zipgui-selftest-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        var failures = 0
        func check(_ condition: Bool, _ name: String) {
            if condition {
                print("PASS  \(name)")
            } else {
                failures += 1
                print("FAIL  \(name)")
            }
        }

        do {
            let src = root.appendingPathComponent("src", isDirectory: true)
            try fm.createDirectory(at: src.appendingPathComponent("sub", isDirectory: true), withIntermediateDirectories: true)
            try fm.createDirectory(at: src.appendingPathComponent("__MACOSX", isDirectory: true), withIntermediateDirectories: true)
            try "hello world\n".write(to: src.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
            try "second file\n".write(to: src.appendingPathComponent("sub/b.txt"), atomically: true, encoding: .utf8)
            try "junk".write(to: src.appendingPathComponent("__MACOSX/junk.txt"), atomically: true, encoding: .utf8)
            try "ds".write(to: src.appendingPathComponent(".DS_Store"), atomically: true, encoding: .utf8)
            try makeTestPNG().write(to: src.appendingPathComponent("pic.png"))

            let sources = [
                src.appendingPathComponent("a.txt"),
                src.appendingPathComponent("sub"),
                src.appendingPathComponent("__MACOSX"),
                src.appendingPathComponent(".DS_Store"),
                src.appendingPathComponent("pic.png"),
            ]

            // 1. 创建 zip
            var options = CompressionOptions()
            options.format = .zip
            options.level = 1
            options.excludeJunk = false
            let zipURL = root.appendingPathComponent("test.zip")
            var progressSeen = false
            try z.add(archive: zipURL, sources: sources, options: options, onProgress: { u in
                if u.percent != nil { progressSeen = true }
            })
            check(progressSeen, "压缩过程产生进度回调")
            let info = try z.list(archive: zipURL)
            check(info.format == "zip", "zip 格式识别")
            check(info.fileCount == 5, "zip 文件数 = 5（实际 \(info.fileCount)）")
            check(info.folderCount == 2, "zip 文件夹数 = 2（实际 \(info.folderCount)）")
            check(info.junkCount == 2, "zip 系统隐藏文件数 = 2（实际 \(info.junkCount)）")
            check(info.roots.contains { $0.name == "sub" && $0.isDirectory && $0.children.contains { $0.name == "b.txt" } }, "zip 目录树结构")
            check(info.totalSize == Int64(12 + 12 + 4 + 2) + fileSize(src.appendingPathComponent("pic.png")), "zip 总大小计算")

            // 2. 解压
            let out = root.appendingPathComponent("out", isDirectory: true)
            try z.extract(archive: zipURL, to: out)
            check((try? String(contentsOf: out.appendingPathComponent("a.txt"), encoding: .utf8)) == "hello world\n", "解压 a.txt 内容")
            check(fm.fileExists(atPath: out.appendingPathComponent("sub/b.txt").path), "解压子目录文件")
            check(fm.fileExists(atPath: out.appendingPathComponent("__MACOSX/junk.txt").path), "解压垃圾条目")
            check(fm.fileExists(atPath: out.appendingPathComponent("pic.png").path), "解压 PNG")

            // 3. 提取单个条目
            let outOne = root.appendingPathComponent("out-one", isDirectory: true)
            try z.extract(archive: zipURL, entries: ["sub/b.txt"], to: outOne)
            check(fm.fileExists(atPath: outOne.appendingPathComponent("sub/b.txt").path), "提取单个条目")
            check(!fm.fileExists(atPath: outOne.appendingPathComponent("a.txt").path), "只提取指定条目")

            // 4. 删除与清理
            try z.deleteEntries(archive: zipURL, entries: ["__MACOSX", ".DS_Store"])
            let cleaned = try z.list(archive: zipURL)
            check(cleaned.junkCount == 0, "清理系统隐藏文件后 junkCount = 0")
            check(cleaned.fileCount == 3, "清理后文件数 = 3（实际 \(cleaned.fileCount)）")

            // 5. 重命名
            try z.renameEntry(archive: zipURL, from: "a.txt", to: "renamed.txt")
            let renamed = try z.list(archive: zipURL)
            check(renamed.allNodes.contains { $0.name == "renamed.txt" }, "重命名条目")

            // 6. 预览数据
            let previewData = try z.extractData(archive: zipURL, entry: "renamed.txt")
            check(String(data: previewData, encoding: .utf8) == "hello world\n", "extractData 预览内容")
            let pngPreview = try z.extractData(archive: zipURL, entry: "pic.png")
            check(NSImage(data: pngPreview) != nil, "extractData 预览 PNG")

            // 7. 加密 7z（加密文件名）
            var enc7zOptions = CompressionOptions()
            enc7zOptions.format = .sevenZip
            enc7zOptions.level = 1
            enc7zOptions.password = "secret123"
            enc7zOptions.encryptNames = true
            let enc7z = root.appendingPathComponent("enc.7z")
            try z.add(archive: enc7z, sources: [src.appendingPathComponent("a.txt"), src.appendingPathComponent("sub/b.txt")], options: enc7zOptions)
            var needsPassword = false
            do {
                _ = try z.list(archive: enc7z)
            } catch SevenZipError.passwordRequired {
                needsPassword = true
            } catch {
                print("      list enc.7z error: \(error)")
            }
            check(needsPassword, "加密 7z 列表需要密码")
            let enc7zInfo = try z.list(archive: enc7z, password: "secret123")
            check(enc7zInfo.hasEncryptedEntries, "加密 7z 条目标记 Encrypted")
            check(enc7zInfo.allNodes.contains { $0.path == "sub/b.txt" }, "加密 7z 加密文件名下列出条目")
            check(!z.test(archive: enc7z, password: "wrong"), "加密 7z 错误密码校验失败")
            check(z.test(archive: enc7z, password: "secret123"), "加密 7z 正确密码校验通过")
            let outEnc = root.appendingPathComponent("out-enc", isDirectory: true)
            var wrongPasswordError = false
            do {
                try z.extract(archive: enc7z, to: outEnc, password: "wrong")
            } catch SevenZipError.wrongPassword {
                wrongPasswordError = true
            } catch {
                print("      extract enc.7z wrong pw error: \(error)")
            }
            check(wrongPasswordError, "加密 7z 错误密码抛出 wrongPassword")
            try z.extract(archive: enc7z, to: outEnc, password: "secret123")
            check((try? String(contentsOf: outEnc.appendingPathComponent("a.txt"), encoding: .utf8)) == "hello world\n", "加密 7z 正确密码解压")
            let encData = try z.extractData(archive: enc7z, entry: "sub/b.txt", password: "secret123")
            check(String(data: encData, encoding: .utf8) == "second file\n", "加密 7z extractData 预览")

            // 7b. 加密 7z 的删除/重命名：缺密码报密码错误（不能误报“已取消”），带密码成功
            var noPasswordError: Error?
            do {
                try z.deleteEntries(archive: enc7z, entries: ["a.txt"])
            } catch {
                noPasswordError = error
            }
            check(noPasswordError != nil && !Workflow.isCancelled(noPasswordError!), "加密 7z 无密码删除不误报取消（实际 \(String(describing: noPasswordError))）")
            var deletePasswordMismatch = false
            if case SevenZipError.wrongPassword? = noPasswordError { deletePasswordMismatch = true }
            check(deletePasswordMismatch, "加密 7z 无密码删除报密码错误")
            try z.deleteEntries(archive: enc7z, entries: ["a.txt"], password: "secret123")
            let enc7zAfterDelete = try z.list(archive: enc7z, password: "secret123")
            check(!enc7zAfterDelete.allNodes.contains { $0.path == "a.txt" } && enc7zAfterDelete.allNodes.contains { $0.path == "sub/b.txt" }, "加密 7z 带密码删除指定条目")
            try z.renameEntry(archive: enc7z, from: "sub/b.txt", to: "sub/c.txt", password: "secret123")
            let enc7zAfterRename = try z.list(archive: enc7z, password: "secret123")
            check(enc7zAfterRename.allNodes.contains { $0.path == "sub/c.txt" }, "加密 7z 带密码重命名条目")

            // 8. 加密 zip（AES-256）
            var encZipOptions = CompressionOptions()
            encZipOptions.format = .zip
            encZipOptions.level = 1
            encZipOptions.password = "zippw"
            let encZip = root.appendingPathComponent("enc.zip")
            try z.add(archive: encZip, sources: [src.appendingPathComponent("a.txt")], options: encZipOptions)
            let encZipInfo = try z.list(archive: encZip)
            check(encZipInfo.hasEncryptedEntries, "加密 zip 条目标记 Encrypted")
            check(!z.test(archive: encZip, password: "bad"), "加密 zip 错误密码校验失败")
            check(z.test(archive: encZip, password: "zippw"), "加密 zip 正确密码校验通过")
            let outZip = root.appendingPathComponent("out-zip", isDirectory: true)
            try z.extract(archive: encZip, to: outZip, password: "zippw")
            check((try? String(contentsOf: outZip.appendingPathComponent("a.txt"), encoding: .utf8)) == "hello world\n", "加密 zip 正确密码解压")
            let zipPreview = try z.extractData(archive: encZip, entry: "a.txt", password: "zippw")
            check(String(data: zipPreview, encoding: .utf8) == "hello world\n", "加密 zip extractData 预览")

            // 9. 排除忽略文件
            var excludeOptions = CompressionOptions()
            excludeOptions.format = .sevenZip
            excludeOptions.level = 1
            excludeOptions.excludeJunk = true
            let clean7z = root.appendingPathComponent("clean.7z")
            try z.add(archive: clean7z, sources: sources, options: excludeOptions)
            let cleanInfo = try z.list(archive: clean7z)
            check(cleanInfo.junkCount == 0, "排除忽略文件后 junkCount = 0")
            check(cleanInfo.fileCount == 3, "排除忽略文件后文件数 = 3（实际 \(cleanInfo.fileCount)）")

            // 9b. 自定义排除规则 + 多级目录递归排除
            let deep = root.appendingPathComponent("deep", isDirectory: true)
            try fm.createDirectory(at: deep.appendingPathComponent("top/a/b/c/__MACOSX", isDirectory: true), withIntermediateDirectories: true)
            try fm.createDirectory(at: deep.appendingPathComponent("top/node_modules/pkg", isDirectory: true), withIntermediateDirectories: true)
            try "keep".write(to: deep.appendingPathComponent("top/a/b/c/keep.txt"), atomically: true, encoding: .utf8)
            try "ds".write(to: deep.appendingPathComponent("top/a/b/c/.DS_Store"), atomically: true, encoding: .utf8)
            try "ap".write(to: deep.appendingPathComponent("top/a/b/c/._keep.txt"), atomically: true, encoding: .utf8)
            try "junk".write(to: deep.appendingPathComponent("top/a/b/c/__MACOSX/j.txt"), atomically: true, encoding: .utf8)
            try "log".write(to: deep.appendingPathComponent("top/a/b/debug.log"), atomically: true, encoding: .utf8)
            try "nm".write(to: deep.appendingPathComponent("top/node_modules/pkg/index.js"), atomically: true, encoding: .utf8)
            let parsedRules = CompressionExclusions.parse("-xr!node_modules\n\n  *.log  \n.DS_Store\n.DS_Store\nnode_modules")
            check(parsedRules == ["node_modules", "*.log", ".DS_Store"], "排除规则解析：去空行、去重、剥离 -xr! 前缀（实际 \(parsedRules)）")
            check(CompressionExclusions.sevenZipArguments(for: parsedRules) == ["-xr!node_modules", "-xr!*.log", "-xr!.DS_Store"], "排除规则生成 7zz 递归参数")
            var customOptions = CompressionOptions()
            customOptions.format = .sevenZip
            customOptions.level = 1
            customOptions.excludeJunk = true
            customOptions.excludePatterns = ["__MACOSX", ".DS_Store", "._*", "node_modules", "*.log"]
            let custom7z = root.appendingPathComponent("custom.7z")
            try z.add(archive: custom7z, sources: [deep.appendingPathComponent("top")], options: customOptions)
            let customInfo = try z.list(archive: custom7z)
            let customFiles = customInfo.allNodes.filter { !$0.isDirectory }.map(\.name).sorted()
            check(customInfo.junkCount == 0, "多级目录递归排除忽略文件后 junkCount = 0")
            check(customFiles == ["keep.txt"], "自定义规则递归排除多级目录（实际 \(customFiles)）")
            check(!customInfo.allNodes.contains { $0.name == "node_modules" || $0.name == "debug.log" }, "自定义规则排除 node_modules 与 *.log")

            // 9c. tar.gz 同样应用递归排除
            var tgzExcludeOptions = CompressionOptions()
            tgzExcludeOptions.format = .tarGz
            tgzExcludeOptions.level = 1
            tgzExcludeOptions.excludeJunk = true
            let cleanTgz = root.appendingPathComponent("clean.tar.gz")
            try z.add(archive: cleanTgz, sources: [deep.appendingPathComponent("top")], options: tgzExcludeOptions)
            let cleanTgzInfo = try z.list(archive: cleanTgz)
            let cleanTgzFiles = Set(cleanTgzInfo.allNodes.filter { !$0.isDirectory }.map(\.name))
            check(cleanTgzInfo.junkCount == 0, "tar.gz 递归排除忽略文件后 junkCount = 0")
            check(cleanTgzFiles == ["keep.txt", "debug.log", "index.js"], "tar.gz 多级目录保留非忽略文件（实际 \(cleanTgzFiles.sorted())）")
            check(!cleanTgzInfo.allNodes.contains { $0.name == "__MACOSX" || $0.name == ".DS_Store" || $0.name == "._keep.txt" }, "tar.gz 排除深层忽略文件与目录")

            // 9d. 旧版设置 JSON 兼容（缺少 excludePatterns / compressExcludePatterns）
            let legacyOptions = #"{"format":"7z","level":5,"threads":0,"password":"","encryptNames":false,"volumeSize":"","solid":true,"excludeJunk":true}"#.data(using: .utf8)!
            let decodedOptions = try JSONDecoder().decode(CompressionOptions.self, from: legacyOptions)
            check(decodedOptions.excludePatterns == CompressionExclusions.defaults, "旧版压缩参数 JSON 补默认排除规则")
            let legacySettings = #"{"excludeJunkWhenCompressing":true,"compressionThreads":0}"#.data(using: .utf8)!
            let decodedSettings = try JSONDecoder().decode(AppSettings.self, from: legacySettings)
            check(decodedSettings.compressExcludePatterns == CompressionExclusions.defaults, "旧版 settings.json 补默认排除规则")

            // 10. tar.gz 透明处理
            var tgzOptions = CompressionOptions()
            tgzOptions.format = .tarGz
            tgzOptions.level = 1
            let tgzURL = root.appendingPathComponent("test.tar.gz")
            try z.add(archive: tgzURL, sources: [src.appendingPathComponent("a.txt"), src.appendingPathComponent("sub")], options: tgzOptions)
            let tgzInfo = try z.list(archive: tgzURL)
            check(tgzInfo.format == "tar.gz", "tar.gz 格式识别（实际 \(tgzInfo.format)）")
            check(tgzInfo.allNodes.contains { $0.name == "b.txt" }, "tar.gz 透明列出内部文件")
            let outTgz = root.appendingPathComponent("out-tgz", isDirectory: true)
            try z.extract(archive: tgzURL, to: outTgz)
            check((try? String(contentsOf: outTgz.appendingPathComponent("sub/b.txt"), encoding: .utf8)) == "second file\n", "tar.gz 透明解压内部文件")
            let tgzPreview = try z.extractData(archive: tgzURL, entry: "a.txt")
            check(String(data: tgzPreview, encoding: .utf8) == "hello world\n", "tar.gz extractData 预览")

            // 10b. tar.bz2 / tar.xz 透明处理（单流压缩无内部文件名，7zz 的 -slt 列表没有 Path 字段）
            for (fmt, name) in [(ArchiveFormat.tarBz2, "test.tar.bz2"), (ArchiveFormat.tarXz, "test.tar.xz")] {
                var opt = CompressionOptions()
                opt.format = fmt
                opt.level = 1
                let url = root.appendingPathComponent(name)
                try z.add(archive: url, sources: [src.appendingPathComponent("a.txt"), src.appendingPathComponent("sub")], options: opt)
                let info = try z.list(archive: url)
                check(info.format == fmt.fileExtension, "\(name) 格式识别（实际 \(info.format)）")
                check(info.fileCount == 2 && info.allNodes.contains { $0.name == "b.txt" }, "\(name) 透明列出内部文件（实际 \(info.fileCount) 个文件）")
                let out = root.appendingPathComponent("out-\(fmt.rawValue)", isDirectory: true)
                try z.extract(archive: url, to: out)
                check((try? String(contentsOf: out.appendingPathComponent("sub/b.txt"), encoding: .utf8)) == "second file\n", "\(name) 透明解压内部文件")
            }
            let singleListing = """
            --
            Path = single.txt.xz
            Type = xz
            Physical Size = 200

            ----------
            Size = 4096
            Packed Size = 200

            """
            let singleInfo = try z.parseList(singleListing, archive: URL(fileURLWithPath: "/tmp/single.txt.xz"), fallbackName: "single.txt")
            check(singleInfo.fileCount == 1 && singleInfo.allNodes.first?.name == "single.txt", "单文件流式压缩无 Path 时派生条目名")
            let singleXz = root.appendingPathComponent("note.txt.xz")
            let singleAdd = try z.run(["a", "-txz", "-y", singleXz.path, src.appendingPathComponent("a.txt").path])
            check(singleAdd.exitCode == 0, "创建单文件 .xz 测试样本")
            let singleXzInfo = try z.list(archive: singleXz)
            check(singleXzInfo.fileCount == 1 && singleXzInfo.allNodes.first?.name == "note.txt", "单文件 .xz 列表派生条目名（实际 \(singleXzInfo.allNodes.map(\.name))）")

            // 10c. 以 "-" 开头的条目 / 源文件名不能被 7zz 当成开关
            let dashParent = root.appendingPathComponent("dashsrc", isDirectory: true)
            let dashP = dashParent.appendingPathComponent("-p", isDirectory: true)
            let dashO = dashParent.appendingPathComponent("-o", isDirectory: true)
            try fm.createDirectory(at: dashP, withIntermediateDirectories: true)
            try fm.createDirectory(at: dashO, withIntermediateDirectories: true)
            try "secret-p".write(to: dashP.appendingPathComponent("out.txt"), atomically: true, encoding: .utf8)
            try "secret-o".write(to: dashO.appendingPathComponent("out.txt"), atomically: true, encoding: .utf8)
            try "normal".write(to: dashParent.appendingPathComponent("normal.txt"), atomically: true, encoding: .utf8)
            let dashZip = root.appendingPathComponent("dash.zip")
            var dashOptions = CompressionOptions()
            dashOptions.format = .zip
            dashOptions.level = 1
            dashOptions.excludeJunk = false
            try z.add(archive: dashZip, sources: [dashP, dashO, dashParent.appendingPathComponent("normal.txt")], options: dashOptions)
            let dashInfo = try z.list(archive: dashZip)
            check(dashInfo.allNodes.contains { $0.path == "-p/out.txt" } && dashInfo.allNodes.contains { $0.path == "-o/out.txt" } && dashInfo.allNodes.contains { $0.path == "normal.txt" }, "可压缩以 - 开头的文件/目录（实际 \(dashInfo.allNodes.map(\.path))）")
            let dashData = try z.extractData(archive: dashZip, entry: "-p/out.txt")
            check(String(data: dashData, encoding: .utf8) == "secret-p", "extractData 正确读取 -p/ 开头条目")
            let outDash = root.appendingPathComponent("out-dash", isDirectory: true)
            try z.extract(archive: dashZip, entries: ["-p/out.txt"], to: outDash)
            check(fm.fileExists(atPath: outDash.appendingPathComponent("-p/out.txt").path) && !fm.fileExists(atPath: outDash.appendingPathComponent("normal.txt").path), "提取 -p/ 开头条目不会提取整包")
            try z.deleteEntries(archive: dashZip, entries: ["-p/out.txt"])
            let dashAfterDelete = try z.list(archive: dashZip)
            check(!dashAfterDelete.allNodes.contains { $0.path == "-p/out.txt" } && dashAfterDelete.allNodes.contains { $0.path == "normal.txt" }, "删除 -p/ 开头条目不会清空压缩包")
            try z.renameEntry(archive: dashZip, from: "normal.txt", to: "-renamed.txt")
            let dashAfterRename = try z.list(archive: dashZip)
            check(dashAfterRename.allNodes.contains { $0.path == "-renamed.txt" }, "重命名为 - 开头名称")
            let dashTop = root.appendingPathComponent("dashtop", isDirectory: true)
            try fm.createDirectory(at: dashTop, withIntermediateDirectories: true)
            try "mx".write(to: dashTop.appendingPathComponent("-mx=0"), atomically: true, encoding: .utf8)
            try "xr".write(to: dashTop.appendingPathComponent("-xr!*"), atomically: true, encoding: .utf8)
            let dashTopZip = root.appendingPathComponent("dash-top.zip")
            try z.add(archive: dashTopZip, sources: [dashTop.appendingPathComponent("-mx=0"), dashTop.appendingPathComponent("-xr!*")], options: dashOptions)
            let dashTopInfo = try z.list(archive: dashTopZip)
            check(Set(dashTopInfo.allNodes.filter { !$0.isDirectory }.map(\.name)) == ["-mx=0", "-xr!*"], "以 - 开头的顶层源文件名不被当开关（实际 \(dashTopInfo.allNodes.map(\.name))）")

            // 10d. 压缩目标与源路径冲突检查（防止删除原文件时删掉新压缩包）
            let targetDir = root.appendingPathComponent("target-check-docs", isDirectory: true)
            let insideArchive = targetDir.appendingPathComponent("out.7z")
            check(CompressionTargetCheck.validate(archive: insideArchive, sources: [targetDir], deleteOriginals: true) != nil, "目标在源文件夹内且删除原文件：拒绝")
            check(CompressionTargetCheck.validate(archive: insideArchive, sources: [targetDir], deleteOriginals: false) == nil, "目标在源文件夹内但不删除原文件：允许")
            check(CompressionTargetCheck.validate(archive: targetDir.appendingPathComponent("note.7z"), sources: [targetDir.appendingPathComponent("note.7z")], deleteOriginals: false) != nil, "目标与源文件相同：拒绝")
            check(CompressionTargetCheck.validate(archive: root.appendingPathComponent("outside.7z"), sources: [targetDir], deleteOriginals: true) == nil, "目标在源文件夹外：允许")
            check(!CompressionTargetCheck.sourceContainsTarget(source: URL(fileURLWithPath: "/tmp/docs"), target: URL(fileURLWithPath: "/tmp/docs2/out.7z")), "前缀相似的兄弟目录不误判")

            // 10e. 进度解析（文件名中的百分号不污染进度）
            let parser = ProgressParser()
            let update1 = parser.feed("  0%\u{08}\u{08}\u{08}\u{08}    \u{08}\u{08}\u{08}\u{08} 21% + report 50% final.bin\u{08}\u{08}\u{08}\u{08}".data(using: .utf8)!)
            check(update1?.percent == 21 && update1?.currentFile == "report 50% final.bin", "进度解析：文件名中的 % 不污染百分比（实际 \(String(describing: update1))）")
            let update2 = parser.feed("              \u{08}\u{08}\u{08}\u{08} 44% U second.dat\u{08}".data(using: .utf8)!)
            check(update2?.percent == 44 && update2?.currentFile == "second.dat", "进度解析：U 操作符与文件名")
            let update3 = parser.feed(" 50% done but not progress".data(using: .utf8)!)
            check(update3 == nil, "进度解析：非进度文本不更新百分比（实际 \(String(describing: update3))）")

            // 11. 分卷压缩
            var volumeOptions = CompressionOptions()
            volumeOptions.format = .sevenZip
            volumeOptions.level = 0
            volumeOptions.volumeSize = "1m"
            let volURL = root.appendingPathComponent("vol.7z")
            let bigFile = root.appendingPathComponent("big.bin")
            var bigData = Data(count: 2_500_000)
            bigData.withUnsafeMutableBytes { ptr in
                if let base = ptr.bindMemory(to: UInt8.self).baseAddress {
                    for i in 0..<ptr.count { base[i] = UInt8((i &* 31) & 0xff) }
                }
            }
            try bigData.write(to: bigFile)
            try z.add(archive: volURL, sources: [bigFile], options: volumeOptions)
            check(fm.fileExists(atPath: root.appendingPathComponent("vol.7z.001").path), "分卷压缩生成 .001")
            check(fm.fileExists(atPath: root.appendingPathComponent("vol.7z.002").path), "分卷压缩生成 .002")
            let volInfo = try z.list(archive: root.appendingPathComponent("vol.7z.001"))
            check(volInfo.fileCount == 1, "分卷压缩包可列出")

            // 12. 合成目录（压缩包内没有显式目录条目）
            let synthetic = try z.parseList("""

            --
            Path = x.zip
            Type = zip
            Physical Size = 100

            ----------
            Path = dir/sub/file.txt
            Size = 10
            Modified = 2026-01-02 03:04:05.1234567
            Attributes = A -rw-r--r--

            """, archive: URL(fileURLWithPath: "/tmp/x.zip"))
            check(synthetic.roots.first?.name == "dir" && synthetic.roots.first?.isSynthetic == true, "补出缺失父目录")
            check(synthetic.allNodes.first { $0.path == "dir/sub/file.txt" }?.size == 10, "解析条目大小")
            check(synthetic.folderCount == 0, "合成目录不计入文件夹数")

            // 13. 共享命名规则（ArchiveNaming）
            check(ArchiveNaming.baseName(forFileName: "a.tar.gz") == "a", "基名：复合后缀 tar.gz")
            check(ArchiveNaming.baseName(forFileName: "a.tgz") == "a", "基名：tgz")
            check(ArchiveNaming.baseName(forFileName: "a.zip") == "a", "基名：普通后缀")
            check(ArchiveNaming.isArchiveFile(URL(fileURLWithPath: "/tmp/x.tar.zst")), "识别 tar.zst 归档")
            check(ArchiveNaming.isArchiveFile(URL(fileURLWithPath: "/tmp/x.TZST")), "识别大写 TZST 归档")
            check(!ArchiveNaming.isArchiveFile(URL(fileURLWithPath: "/tmp/x.txt")), "普通文本不算归档")
            check(ArchiveNaming.wrappedTarFormat(forFileName: "a.tbz2") == "tar.bz2", "包裹 tar 格式名")
            check(ArchiveNaming.replacingArchiveExtension(in: "a.tar.gz", with: "zip") == "a.zip", "替换复合归档后缀")
            check(ArchiveNaming.replacingArchiveExtension(in: "note.txt", with: "7z") == "note.txt.7z", "非归档名追加扩展名")
            check(ArchiveNaming.normalizedComponents("./dir\\sub//a.txt") == ["dir", "sub", "a.txt"], "路径规范化")
            try "x".write(to: root.appendingPathComponent("dup.zip"), atomically: true, encoding: .utf8)
            try "x".write(to: root.appendingPathComponent("dup.tar.gz"), atomically: true, encoding: .utf8)
            check(ArchiveNaming.uniqueFileURL(for: root.appendingPathComponent("dup.zip")).lastPathComponent == "dup 2.zip", "唯一文件名：普通后缀")
            check(ArchiveNaming.uniqueFileURL(for: root.appendingPathComponent("dup.tar.gz")).lastPathComponent == "dup 2.tar.gz", "唯一文件名：复合后缀")

            // 14. 预览类型判定与清理根路径
            check(previewKind(forName: "pic.png", size: 10) == .image, "预览类型：图片")
            check(previewKind(forName: "readme.md", size: 10) == .text, "预览类型：文本")
            check(previewKind(forName: "data.bin", size: 10) == .info, "预览类型：其他")
            check(previewKind(forName: "NOEXT", size: 1024) == .text && previewKind(forName: "BIG", size: 1024 * 1024) == .info, "无扩展名按大小判定文本")
            let junkInfo = try z.parseList("""

            --
            Path = x.zip
            Type = zip

            ----------
            Path = __MACOSX
            Folder = +
            Attributes = D drwxr-xr-x

            Path = __MACOSX/junk.txt
            Size = 1
            Attributes = A

            Path = __MACOSX/sub/more.txt
            Size = 1
            Attributes = A

            Path = docs/.DS_Store
            Size = 1
            Attributes = A

            Path = docs/keep.txt
            Size = 1
            Attributes = A

            """, archive: URL(fileURLWithPath: "/tmp/junk.zip"))
            check(Set(junkInfo.junkRootPaths) == ["__MACOSX", "docs/.DS_Store"], "清理根路径只保留顶层垃圾条目（实际 \(junkInfo.junkRootPaths)）")

            // 15. 展示树构建（过滤 / 排序 / 网格）
            let tree = try z.parseList("""

            --
            Path = t.zip
            Type = zip

            ----------
            Path = docs/a.txt
            Size = 30
            Attributes = A

            Path = docs/b.png
            Size = 10
            Attributes = A

            Path = docs/sub/c.png
            Size = 20
            Attributes = A

            Path = root.zip
            Size = 5
            Attributes = A

            """, archive: URL(fileURLWithPath: "/tmp/t.zip"))
            let imageTree = ArchiveTreeBuilder(filter: .images).build(tree.roots)
            check(imageTree.map(\.node.name) == ["docs"], "图片过滤保留祖先目录")
            let imageGrid = ArchiveTreeBuilder(filter: .images).gridItems(from: imageTree).map(\.name).sorted()
            check(imageGrid == ["b.png", "c.png"], "图片过滤网格只包含命中文件（实际 \(imageGrid)）")
            let sizeSorted = ArchiveTreeBuilder(sortColumn: "size", sortAscending: false).sorted(tree.roots.first?.children ?? [])
            check(sizeSorted.map(\.name) == ["sub", "a.txt", "b.png"], "按大小降序且目录优先（实际 \(sizeSorted.map(\.name))）")
            check(ArchiveFilter.archives.matches(tree.allNodes.first { $0.name == "root.zip" }!), "压缩包过滤器命中 zip")
            check(ArchiveFilter.documents.matches(tree.allNodes.first { $0.name == "a.txt" }!), "文档过滤器命中 txt")

            // 16. Finder 回调协议编解码
            let paths = ["/tmp/中文 目录/a.zip", "/tmp/b.7z"]
            let encoded = FinderProtocol.encodePaths(paths)
            check(!encoded.contains("=") && !encoded.contains("+") && !encoded.contains("/"), "Finder 路径编码为 base64url")
            check(FinderProtocol.decodePaths(encoded) == paths, "Finder 路径编码往返")
            let callbackURL = FinderProtocol.url(for: .quickZipSeparate, paths: paths)
            check(callbackURL?.absoluteString.hasPrefix("sevenzip://action/quickZipSeparate?paths=") == true, "Finder 回调 URL 格式")
            check(FinderProtocol.decodePaths("!!!not-base64!!!") == [], "非法路径载荷返回空数组")

            // 17. 文件类型关联配置（FileTypeCatalog）
            check(FileTypeCatalog.normalizeExtension("cbz") == "cbz", "后缀规范化：小写")
            check(FileTypeCatalog.normalizeExtension("  .CBZ ") == "cbz", "后缀规范化：去空白与前导点")
            check(FileTypeCatalog.normalizeExtension("*.7Z") == "7z", "后缀规范化：去 *.")
            check(FileTypeCatalog.normalizeExtension("001") == "001", "后缀规范化：纯数字后缀")
            check(FileTypeCatalog.normalizeExtension("tar.gz") == nil, "后缀规范化：拒绝复合后缀")
            check(FileTypeCatalog.normalizeExtension("t z") == nil && FileTypeCatalog.normalizeExtension("") == nil && FileTypeCatalog.normalizeExtension("-x") == nil, "后缀规范化：拒绝非法输入")
            check(Set(ArchiveNaming.archiveExtensions).isSubset(of: FileTypeCatalog.builtinSet), "内置类型表覆盖全部归档后缀")
            check(FileTypeCatalog.title(for: "7z") == "7-Zip 归档" && FileTypeCatalog.title(for: "cbz") == "自定义类型", "内置/自定义类型说明")
            check(FileTypeCatalog.contentType(for: "zip")?.identifier == "public.zip-archive", "后缀映射到系统 UTI")
            check(FileTypeCatalog.contentType(for: "cbz") != nil, "自定义后缀生成动态 UTI")
            let known = FileTypeCatalog.allKnownExtensions(custom: ["CBZ", ".foo", "bad ext"])
            check(known.contains("cbz") && known.contains("foo") && !known.contains("bad ext"), "自定义后缀并入已知压缩包后缀")
            ArchiveNaming.extraArchiveExtensions = ["cbz"]
            check(ArchiveNaming.isArchiveFile(URL(fileURLWithPath: "/tmp/comic.cbz")), "主应用识别自定义压缩包后缀")
            check(!ArchiveNaming.isArchiveFile(URL(fileURLWithPath: "/tmp/note.txt")), "自定义后缀不影响普通文件")
            ArchiveNaming.extraArchiveExtensions = []
            check(!ArchiveNaming.isArchiveFile(URL(fileURLWithPath: "/tmp/comic.cbz")), "清空自定义后缀后恢复内置判定")
            let assocRoundTrip = try JSONDecoder().decode([FileTypeAssociation].self, from: JSONEncoder().encode([
                FileTypeAssociation(ext: "7z", enabled: true), FileTypeAssociation(ext: "cbz", enabled: false),
            ]))
            check(assocRoundTrip == [FileTypeAssociation(ext: "7z", enabled: true), FileTypeAssociation(ext: "cbz", enabled: false)], "文件类型关联配置 JSON 往返")
            let legacyFT = #"{"excludeJunkWhenCompressing":true,"compressionThreads":0}"#.data(using: .utf8)!
            let decodedFT = try JSONDecoder().decode(AppSettings.self, from: legacyFT)
            check(decodedFT.fileTypeAssociations.isEmpty && decodedFT.previousFileTypeHandlers.isEmpty, "旧版 settings.json 兼容文件类型关联字段")
            check(FileTypeCatalog.isKnownNonArchiveType("png") && !FileTypeCatalog.isKnownNonArchiveType("zzzcustom9"), "系统已注册非归档类型提醒判定")
            ArchiveNaming.extraArchiveExtensions = ["cbz"]
            let cbzNode = ArchiveNode(path: "comic.cbz", name: "comic.cbz", size: 1, packedSize: 1, modified: nil, isDirectory: false,
                                      isEncrypted: false, method: "", crc: "", attributes: "", isSynthetic: false)
            check(ArchiveFilter.archives.matches(cbzNode), "压缩包过滤器识别自定义压缩包后缀")
            ArchiveNaming.extraArchiveExtensions = []
            let mixedEnc = ArchiveNode(path: "a.txt", name: "a.txt", size: 1, packedSize: 1, modified: nil, isDirectory: false,
                                       isEncrypted: true, method: "", crc: "", attributes: "", isSynthetic: false)
            let mixedPlain = ArchiveNode(path: "b.txt", name: "b.txt", size: 1, packedSize: 1, modified: nil, isDirectory: false,
                                         isEncrypted: false, method: "", crc: "", attributes: "", isSynthetic: false)
            let mixedInfo = assembleArchiveInfo(url: URL(fileURLWithPath: "/tmp/mix.zip"), format: "zip", physicalSize: 0,
                                                entries: [("a.txt", mixedEnc), ("b.txt", mixedPlain)],
                                                headerEncrypted: false, solid: false, method: "")
            check(!Workflow.selectionNeedsPassword(info: mixedInfo, entries: ["b.txt"]), "混合加密 zip 提取明文条目无需密码")
            check(Workflow.selectionNeedsPassword(info: mixedInfo, entries: ["a.txt"]), "混合加密 zip 提取加密条目需要密码")
            check(Workflow.selectionNeedsPassword(info: mixedInfo, entries: nil), "混合加密 zip 全部解压需要密码")
            let legacyPw = #"{"excludeJunkWhenCompressing":true,"compressionThreads":0,"lastCompressionOptions":{"format":"7z","level":5,"threads":0,"password":"leaked","encryptNames":false,"volumeSize":"","solid":true,"excludeJunk":true}}"#.data(using: .utf8)!
            let decodedPw = try JSONDecoder().decode(AppSettings.self, from: legacyPw)
            check(decodedPw.lastCompressionOptions?.password == "", "加载设置时清除 lastCompressionOptions 中旧版明文密码")

            // 18. 快捷键与全键盘操作
            check(Shortcuts.openArchive.display == "⌘O" && Shortcuts.delete.display == "⌘⌫"
                  && Shortcuts.rename.display == "⌥⌘R" && Shortcuts.toggleSortDirection.display == "⌥⌘D",
                  "快捷键符号显示（⌘O / ⌘⌫ / ⌥⌘R / ⌥⌘D）")
            check(Shortcuts.filter(0).display == "⌃⌘1" && Shortcuts.filter(ArchiveFilter.allCases.count - 1).display == "⌃⌘7"
                  && Shortcuts.recent(1).display == "⌥⌘1" && Shortcuts.recent(9).display == "⌥⌘9",
                  "过滤器与最近打开快捷键显示（⌃⌘1…7 / ⌥⌘1…9）")
            let menuDuplicates = Shortcuts.duplicateCombos(in: Shortcuts.menuCombos)
            check(menuDuplicates.isEmpty, "主菜单快捷键无冲突（\(menuDuplicates.joined(separator: "；"))）")
            let windowDuplicates = Shortcuts.duplicateCombos(in: Shortcuts.windowCombos.map { ($0.window, $0.combo) })
            check(windowDuplicates.isEmpty, "窗口内按钮快捷键无冲突（\(windowDuplicates.joined(separator: "；"))）")
            check(Shortcuts.menuCombos.count >= 45, "快捷键表覆盖全部主菜单操作（实际 \(Shortcuts.menuCombos.count) 项）")

            // 菜单构建与快捷键一致性（需要 NSApplication.shared；不运行事件循环）
            _ = NSApplication.shared
            let delegate = AppDelegate()
            delegate.buildMenu()
            var menuItems: [String: NSMenuItem] = [:]
            var submenuTitles: [String: NSMenu] = [:]
            var duplicateMenuCombos: [String] = []
            var seenMenuCombos: [String: String] = [:]
            func walkMenu(_ menu: NSMenu) {
                for item in menu.items where !item.isSeparatorItem {
                    if let sub = item.submenu {
                        submenuTitles[item.title] = sub
                        // 「打开最近」是动态菜单，快捷键由 Shortcuts.recent 唯一性覆盖
                        if item.title != "打开最近" { walkMenu(sub) }
                        continue
                    }
                    menuItems[item.title] = item
                    if !item.keyEquivalent.isEmpty {
                        let combo = KeyCombo(item.keyEquivalent, item.keyEquivalentModifierMask)
                        if let existing = seenMenuCombos[combo.identity] {
                            duplicateMenuCombos.append("\(existing) / \(item.title)")
                        } else {
                            seenMenuCombos[combo.identity] = item.title
                        }
                    }
                }
            }
            if let main = NSApp.mainMenu { walkMenu(main) }
            check(duplicateMenuCombos.isEmpty, "实际菜单快捷键无重复（\(duplicateMenuCombos.joined(separator: "；"))）")
            let expectedMenu: [(String, KeyCombo)] = [
                ("打开压缩包…", Shortcuts.openArchive), ("压缩文件或文件夹…", Shortcuts.newArchive),
                ("设置…", Shortcuts.settings), ("显示/隐藏预览", Shortcuts.togglePreview),
                ("列表视图", Shortcuts.listView), ("网格视图", Shortcuts.gridView), ("刷新", Shortcuts.refresh),
                ("预览所选文件", Shortcuts.preview), ("提取…", Shortcuts.extract), ("全部解压…", Shortcuts.extractAll),
                ("添加文件…", Shortcuts.addFiles), ("删除", Shortcuts.delete), ("清理", Shortcuts.clean),
                ("重命名…", Shortcuts.rename), ("在访达中显示压缩包", Shortcuts.reveal),
                ("取消当前操作", Shortcuts.cancelOperation), ("快捷键速查…", Shortcuts.shortcutHelp),
                ("按名称排序", Shortcuts.sortByName), ("按大小排序", Shortcuts.sortBySize),
                ("按修改日期排序", Shortcuts.sortByDate), ("按种类排序", Shortcuts.sortByKind),
                ("切换排序方向", Shortcuts.toggleSortDirection),
            ]
            let mismatched = expectedMenu.filter { title, combo in
                guard let item = menuItems[title] else { return true }
                return item.keyEquivalent != combo.key
                    || item.keyEquivalentModifierMask.intersection([.command, .option, .control, .shift]) != combo.modifiers
            }.map(\.0)
            check(mismatched.isEmpty, "关键菜单项快捷键与快捷键表一致（\(mismatched.joined(separator: "、"))）")
            check(submenuTitles["过滤器"]?.items.count == ArchiveFilter.allCases.count
                  && submenuTitles["排序方式"]?.items.filter { !$0.isSeparatorItem }.count == 5,
                  "过滤器子菜单 7 项、排序子菜单 4 项 + 切换方向")
            check(submenuTitles["过滤器"]?.items.first?.keyEquivalent == Shortcuts.filter(0).key
                  && submenuTitles["过滤器"]?.items.first?.keyEquivalentModifierMask.intersection([.command, .option, .control, .shift]) == Shortcuts.filter(0).modifiers,
                  "过滤器子菜单快捷键为 ⌃⌘1…")
            let helpText = ShortcutHelp.attributedText().string
            check(helpText.contains("⌘E") && helpText.contains("⌥⌘R") && helpText.contains("⌃⌘1") && helpText.contains("⌥⌘1")
                  && ShortcutHelp.sections.count >= 8,
                  "快捷键速查面板包含全部快捷键分组")
            let helpAlert = ShortcutHelp.makeAlert()
            check(helpAlert.buttons.count == 2 && helpAlert.buttons[0].keyEquivalent == "\r"
                  && helpAlert.buttons[1].keyEquivalent == "\u{1b}",
                  "快捷键速查面板：回车「好」/ Esc「关闭」")
            check(helpAlert.window.initialFirstResponder is HelpScrollView
                  && (helpAlert.accessoryView as? HelpScrollView)?.acceptsFirstResponder == true,
                  "快捷键速查面板：滚动区域可聚焦并键盘滚动")

            // 可聚焦控件与 Tab 循环
            let fb = FocusableButton(checkboxWithTitle: "测试", target: nil, action: nil)
            fb.isEnabled = true
            check(fb.acceptsFirstResponder && fb.canBecomeKeyView, "FocusableButton 启用时可被 Tab 聚焦")
            fb.isEnabled = false
            check(!fb.acceptsFirstResponder && !fb.canBecomeKeyView, "FocusableButton 禁用时跳过 Tab 焦点")
            let keyWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
            let first = FocusableButton(title: "一", target: nil, action: nil)
            let second = FocusableButton(title: "二", target: nil, action: nil)
            let third = FocusableButton(title: "三", target: nil, action: nil)
            let hostView = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
            keyWindow.contentView = hostView
            hostView.addSubview(first)
            hostView.addSubview(second)
            hostView.addSubview(third)
            KeyLoop.connect([first, second, third], in: keyWindow, initial: second)
            check(first.nextKeyView === second && second.nextKeyView === third && third.nextKeyView === first,
                  "KeyLoop 按顺序把控件串成 Tab 循环")
            check(keyWindow.initialFirstResponder === second && !keyWindow.autorecalculatesKeyViewLoop,
                  "KeyLoop 设置初始焦点并关闭自动重算")
            let becameFirst = keyWindow.makeFirstResponder(first)
            check(becameFirst && keyWindow.firstResponder === first,
                  "FocusableButton 可成为窗口第一响应者（实际 \(String(describing: keyWindow.firstResponder))）")
            keyWindow.selectNextKeyView(nil)
            check(keyWindow.firstResponder === second, "Tab 焦点从第一个按钮移动到第二个")
            keyWindow.selectPreviousKeyView(nil)
            check(keyWindow.firstResponder === first, "⇧Tab 焦点回到上一个按钮")
            second.isEnabled = false
            keyWindow.makeFirstResponder(first)
            keyWindow.selectNextKeyView(nil)
            check(keyWindow.firstResponder === third, "Tab 跳过禁用的按钮（实际 \(String(describing: keyWindow.firstResponder))）")
            second.isEnabled = true
            // 隐藏的输入框（如压缩对话框「自定义分卷」未展开时）也应被 Tab 跳过
            let hiddenField = NSTextField(frame: NSRect(x: 0, y: 0, width: 80, height: 24))
            hiddenField.isHidden = true
            hostView.addSubview(hiddenField)
            first.nextKeyView = hiddenField
            hiddenField.nextKeyView = second
            keyWindow.makeFirstResponder(first)
            keyWindow.selectNextKeyView(nil)
            check(keyWindow.firstResponder === second, "Tab 跳过隐藏的输入框（实际 \(String(describing: keyWindow.firstResponder))）")
            first.nextKeyView = second

            // 空格触发按钮动作
            let target = ShortcutTestTarget()
            var clicks = 0
            target.onAction = { clicks += 1 }
            let clickable = FocusableButton(title: "测试", target: target, action: #selector(ShortcutTestTarget.fire))
            hostView.addSubview(clickable)
            if let space = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                            windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ",
                                            isARepeat: false, keyCode: 49) {
                clickable.keyDown(with: space)
            }
            check(clicks == 1, "FocusableButton 空格键触发点击（实际 \(clicks) 次）")

            // 表格空格 / Delete / ⌘A 回调
            var spaceHits = 0, deleteHits = 0, selectAllHits = 0
            let table = KeyTableView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
            table.onSpaceKey = { spaceHits += 1 }
            table.onDeleteKey = { deleteHits += 1 }
            table.onSelectAllKey = { selectAllHits += 1 }
            hostView.addSubview(table)
            if let space = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                            windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ",
                                            isARepeat: false, keyCode: 49) {
                table.keyDown(with: space)
            }
            if let del = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: 0, context: nil, characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}",
                                          isARepeat: false, keyCode: 51) {
                table.keyDown(with: del)
            }
            if let cmdA = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0,
                                           windowNumber: 0, context: nil, characters: "a", charactersIgnoringModifiers: "a",
                                           isARepeat: false, keyCode: 0) {
                table.keyDown(with: cmdA)
            }
            table.selectAll(nil)
            check(spaceHits == 1 && deleteHits == 1 && selectAllHits == 2,
                  "KeyTableView 空格 / Delete / ⌘A 回调（\(spaceHits)/\(deleteHits)/\(selectAllHits)）")

            // 排除规则编辑器 Tab 离开文本框
            let tv = TabNavigatingTextView()
            check(tv.isKind(of: NSTextView.self), "排除规则编辑器使用可 Tab 离开的文本视图")
            let tabTarget = FocusableButton(title: "下一个", target: nil, action: nil)
            hostView.addSubview(tv)
            hostView.addSubview(tabTarget)
            tv.nextKeyView = tabTarget
            keyWindow.makeFirstResponder(tv)
            tv.insertTab(nil)
            check(keyWindow.firstResponder === tabTarget, "TabNavigatingTextView 的 Tab 把焦点移到下一个控件")

            // 对话框 / 设置 / 文件类型窗口的初始焦点与按钮快捷键
            let sheetHost = FlippedView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
            let sheetButtons = SheetBuilder.addActionButtons(to: sheetHost, width: 300, y: 40, okTitle: "确定",
                                                             target: target, cancelAction: #selector(ShortcutTestTarget.fire),
                                                             okAction: #selector(ShortcutTestTarget.fire))
            check(sheetButtons.cancel.keyEquivalent == "\u{1b}" && sheetButtons.ok.keyEquivalent == "\r"
                  && sheetButtons.cancel is FocusableButton && sheetButtons.ok is FocusableButton,
                  "对话框取消 / 确定按钮：Esc / 回车且可聚焦")
            let extractSheet = ExtractSheetController(archiveURL: URL(fileURLWithPath: "/tmp/demo.zip"), title: "全部解压",
                                                      settings: SettingsStore.shared.settings)
            let compressSheet = CompressSheetController(sources: [URL(fileURLWithPath: "/tmp/demo.txt")],
                                                        settings: SettingsStore.shared.settings)
            check(extractSheet.window.initialFirstResponder.map { $0 is FocusableButton } ?? false,
                  "解压对话框初始焦点在解压目标选项")
            check(compressSheet.window.initialFirstResponder.map { $0 is NSTextField } ?? false,
                  "压缩对话框初始焦点在压缩包名称输入框")
            let settingsWindow = SettingsWindowController()
            let fileTypesWindow = FileTypeWindowController()
            check(settingsWindow.window?.initialFirstResponder.map { $0 is FocusableButton } ?? false,
                  "设置窗口初始焦点在第一个开关")
            check(fileTypesWindow.window?.initialFirstResponder is KeyTableView,
                  "文件类型关联窗口初始焦点在类型表格")
            check(delegate.validateMenuItem(menuItems["提取…"]!) == false
                  && delegate.validateMenuItem(menuItems["打开压缩包…"]!) == true
                  && delegate.validateMenuItem(menuItems["取消当前操作"]!) == false,
                  "无主窗口时主窗口操作菜单禁用、打开菜单可用、取消操作禁用")
            check(!OperationRunner.shared.isRunning, "OperationRunner 初始未运行")
        } catch {
            failures += 1
            print("FAIL  异常：\(error.localizedDescription)")
        }

        print(failures == 0 ? "SELFTEST PASSED" : "SELFTEST FAILED (\(failures) 项)")
        return failures == 0
    }

    private static func fileSize(_ url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    private static func makeTestPNG() -> Data {
        let size = NSSize(width: 64, height: 64)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.systemTeal.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: 16, y: 16, width: 32, height: 32)).fill()
        image.unlockFocus()
        let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
        return rep.representation(using: .png, properties: [:])!
    }
}

private final class ShortcutTestTarget: NSObject {
    var onAction: (() -> Void)?
    @objc func fire() { onAction?() }
}

/// 无屏幕录制权限时，把主窗口内容渲染成 PNG 以便目检。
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
