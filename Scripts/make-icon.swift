#!/usr/bin/env swift
//
// Draws the app icon: a small e-reader with a paper screen, a few lines of text
// and a dithered illustration. Writes Resources/AppIcon.icns.
//
// Usage: swift Scripts/make-icon.swift
//
import AppKit
import CoreGraphics

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let paper = CGColor(srgbRed: 0.94, green: 0.92, blue: 0.87, alpha: 1)
let ink = CGColor(srgbRed: 0.15, green: 0.15, blue: 0.16, alpha: 1)
let body = CGColor(srgbRed: 0.20, green: 0.20, blue: 0.22, alpha: 1)

/// 4×4 Bayer matrix: an ordered dither reads as "e-ink" even at small sizes.
let bayer: [[CGFloat]] = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]

func draw(size: Int) -> CGImage {
    let s = CGFloat(size)
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

    // The device, inset to the macOS icon grid, standing upright.
    let device = CGRect(x: s * 0.20, y: s * 0.09, width: s * 0.60, height: s * 0.82)
    context.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: CGColor(gray: 0, alpha: 0.35))
    context.setFillColor(body)
    context.addPath(CGPath(roundedRect: device, cornerWidth: s * 0.07, cornerHeight: s * 0.07, transform: nil))
    context.fillPath()
    context.setShadow(offset: .zero, blur: 0)

    let screen = device.insetBy(dx: s * 0.045, dy: s * 0.045).offsetBy(dx: 0, dy: s * 0.015)
    let screenRect = CGRect(x: screen.minX, y: screen.minY + s * 0.02, width: screen.width, height: screen.height - s * 0.02)
    context.setFillColor(paper)
    context.fill(screenRect)

    // Dithered illustration in the upper half: a gradient through the Bayer
    // matrix, one dot per cell.
    let picture = CGRect(x: screenRect.minX + s * 0.04, y: screenRect.midY + s * 0.01, width: screenRect.width - s * 0.08, height: screenRect.height * 0.40)
    let cell = max(1, (s / 128).rounded())
    context.setFillColor(ink)
    var y = picture.minY
    var row = 0
    while y < picture.maxY {
        var x = picture.minX
        var column = 0
        while x < picture.maxX {
            let tone = 1 - (y - picture.minY) / picture.height * 0.85 - (x - picture.minX) / picture.width * 0.15
            if tone > (bayer[row % 4][column % 4] + 0.5) / 16 {
                context.fill(CGRect(x: x, y: y, width: cell, height: cell))
            }
            x += cell
            column += 1
        }
        y += cell
        row += 1
    }

    // Lines of "text" below.
    let lineHeight = s * 0.045
    for line in 0..<5 {
        let width = (line == 4 ? 0.55 : 1.0) * (screenRect.width - s * 0.08)
        let rect = CGRect(x: screenRect.minX + s * 0.04, y: picture.minY - s * 0.06 - CGFloat(line) * lineHeight, width: width, height: max(1, s * 0.014))
        context.setFillColor(CGColor(gray: 0.3, alpha: 1))
        context.fill(rect)
    }
    return context.makeImage()!
}

for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let image = draw(size: points * scale)
    let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
    let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
    try png.write(to: iconset.appendingPathComponent(name))
}

let output = root.appendingPathComponent("Resources/AppIcon.icns")
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try process.run()
process.waitUntilExit()
guard process.terminationStatus == 0 else { fatalError("iconutil failed") }
print("Wrote \(output.path)")
