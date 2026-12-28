// Draws Tempo's app icon and writes Scripts/Tempo.icns. After changing the drawing: swift Scripts/make-icon.swift
import AppKit
import SwiftUI

func color(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
// The same colours as Theme.swift.
let ink = color(0x2B2A28), working = color(0xBDE3F2), collapse = color(0xFFCF4A), needsYou = color(0xFFAE57), panel = color(0xFFFFFF)

/// A metronome in mid-swing on a tile with the rail's hard edge below. On a 1024 square, measured from the top left.
func draw(in g: CGContext) {
    func outline(_ path: CGPath, fill: CGColor, line: CGFloat) {
        g.addPath(path); g.setFillColor(fill); g.fillPath()
        g.addPath(path); g.setStrokeColor(ink); g.setLineWidth(line); g.setLineJoin(.round); g.setLineCap(.round); g.strokePath()
    }
    func tile(_ y: CGFloat) -> CGPath { RoundedRectangle(cornerRadius: 180, style: .continuous).path(in: CGRect(x: 113, y: y, width: 798, height: 762)).cgPath }
    outline(tile(149), fill: ink, line: 26)
    outline(tile(113), fill: working, line: 26)

    // Its swing, as two short strokes.
    let pivot = CGPoint(x: 512, y: 668)
    for (radius, from, to) in [(452.0, 8.0, 21.0), (392.0, 13.0, 23.0)] {
        let arc = CGMutablePath()
        arc.addArc(center: pivot, radius: radius, startAngle: (-90 - from) * .pi / 180, endAngle: (-90 - to) * .pi / 180, clockwise: true)
        g.addPath(arc); g.setStrokeColor(ink); g.setLineWidth(22); g.setLineCap(.round); g.strokePath()
    }

    let corners = [CGPoint(x: 436, y: 318), CGPoint(x: 588, y: 318), CGPoint(x: 706, y: 772), CGPoint(x: 318, y: 772)]
    let body = CGMutablePath()
    body.move(to: CGPoint(x: 512, y: 318))
    for index in 1...4 { body.addArc(tangent1End: corners[index % 4], tangent2End: corners[(index + 1) % 4], radius: 46) }
    body.closeSubpath()
    g.saveGState()
    g.addPath(body); g.clip()
    g.setFillColor(collapse); g.fill(CGRect(x: 0, y: 0, width: 1024, height: 668))
    g.setFillColor(needsYou); g.fill(CGRect(x: 0, y: 668, width: 1024, height: 356))
    g.setStrokeColor(ink); g.setLineWidth(26); g.move(to: CGPoint(x: 0, y: 668)); g.addLine(to: CGPoint(x: 1024, y: 668)); g.strokePath()
    g.restoreGState()
    g.addPath(body); g.setStrokeColor(ink); g.setLineWidth(30); g.setLineJoin(.round); g.strokePath()

    // The arm leans right, with its weight high up, as for a slow beat.
    g.translateBy(x: pivot.x, y: pivot.y)
    g.rotate(by: 20 * .pi / 180)
    g.setStrokeColor(ink); g.setLineWidth(30); g.setLineCap(.round)
    g.move(to: .zero); g.addLine(to: CGPoint(x: 0, y: -530)); g.strokePath()
    outline(CGPath(roundedRect: CGRect(x: -62, y: -474, width: 124, height: 84), cornerWidth: 24, cornerHeight: 24, transform: nil), fill: panel, line: 26)
}

func png(_ pixels: Int) -> Data {
    let g = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.translateBy(x: 0, y: CGFloat(pixels))
    g.scaleBy(x: CGFloat(pixels) / 1024, y: -CGFloat(pixels) / 1024)
    draw(in: g)
    return NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!
}

let scripts = URL(filePath: #filePath).deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appending(path: "Tempo.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try png(points).write(to: set.appending(path: "icon_\(points)x\(points).png"))
    try png(points * 2).write(to: set.appending(path: "icon_\(points)x\(points)@2x.png"))
}
let make = try Process.run(URL(filePath: "/usr/bin/iconutil"), arguments: ["-c", "icns", set.path, "-o", scripts.appending(path: "Tempo.icns").path])
make.waitUntilExit()
exit(make.terminationStatus)
