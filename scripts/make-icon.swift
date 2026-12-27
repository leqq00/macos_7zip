#!/usr/bin/swift
// 生成 7ZipGUI 应用图标：以 Resources/AppIcon.svg 的彩色压缩包图案为源，
// 套上 macOS 风格的圆角方块（透明留白 + 阴影 + 白色底）后输出 .icns。
// 用法：swift scripts/make-icon.swift Resources/AppIcon.icns
import AppKit

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns"
// 以脚本所在位置定位项目内的矢量源文件，不依赖当前工作目录
let scriptDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let sourceSVG = scriptDir.deletingLastPathComponent().appendingPathComponent("Resources/AppIcon.svg")
guard let pattern = NSImage(contentsOf: sourceSVG) else {
    fputs("无法读取图标源文件：\(sourceSVG.path)\n", stderr)
    exit(1)
}

let side = 1024
let image = NSImage(size: NSSize(width: side, height: side))
image.lockFocus()

let canvas = NSRect(x: 0, y: 0, width: side, height: side)
NSColor.clear.setFill()
canvas.fill()

// 圆角方块（macOS 风格留白）
let inset: CGFloat = 100
let rect = NSRect(x: inset, y: inset, width: 824, height: 824)
let radius: CGFloat = 186
let body = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

// 阴影
let shadow = NSShadow()
shadow.shadowOffset = NSSize(width: 0, height: -14)
shadow.shadowBlurRadius = 30
shadow.shadowColor = NSColor.black.withAlphaComponent(0.30)
NSGraphicsContext.saveGraphicsState()
shadow.set()
NSColor.white.setFill()
body.fill()
NSGraphicsContext.restoreGraphicsState()

// 白色底 + 圆角裁剪内绘制彩色图案（SVG 的间隔透明，透出白底形成白色分隔线）
NSGraphicsContext.saveGraphicsState()
body.addClip()
NSColor.white.setFill()
body.fill()
pattern.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
NSGraphicsContext.restoreGraphicsState()

// 极细描边，让圆角边缘更干净
NSColor.black.withAlphaComponent(0.08).setStroke()
body.lineWidth = 2
body.stroke()

image.unlockFocus()

guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fputs("无法生成图标 PNG\n", stderr)
    exit(1)
}

let fm = FileManager.default
let tmpDir = fm.temporaryDirectory.appendingPathComponent("7zipgui-icon-\(UUID().uuidString)")
let iconset = tmpDir.appendingPathComponent("AppIcon.iconset")
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
let basePNG = tmpDir.appendingPathComponent("icon_1024.png")
try png.write(to: basePNG)

let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png"),
]
for (px, name) in sizes {
    let target = iconset.appendingPathComponent(name)
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
    task.arguments = ["-z", "\(px)", "\(px)", basePNG.path, "--out", target.path]
    task.standardOutput = FileHandle.nullDevice
    task.standardError = FileHandle.nullDevice
    try task.run()
    task.waitUntilExit()
}

let outURL = URL(fileURLWithPath: outPath)
try? fm.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", outURL.path]
try iconutil.run()
iconutil.waitUntilExit()
try? fm.removeItem(at: tmpDir)
if iconutil.terminationStatus == 0 {
    print("已生成图标：\(outPath)")
} else {
    fputs("iconutil 失败\n", stderr)
    exit(1)
}
