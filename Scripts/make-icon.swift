#!/usr/bin/env swift
// Draws the app icon (rainbow-striped tape on a magenta-to-cyan field), writes .github/icon-512.png and the
// Icon Composer layer Packaging/Phantasie.icon/Assets/hero.png (cassette only, transparent).
// The app icon itself is compiled from Packaging/Phantasie.icon by Xcode (actool); no .icns is written.
import AppKit

func color(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
let plum = color(0x2A0B1E), beige = color(0xEAD2A8), cream = color(0xFFF4DE)
let rainbow = [color(0xFF2D6F), color(0xFF7A1F), color(0xFFD43B), color(0x22C7D9)]

/// `background: false` leaves out the squircle gradient, giving the cassette alone on transparency.
func draw(_ pixels: Int, background: Bool = true) -> Data {
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    let small = pixels <= 32
    func box(_ rect: CGRect, _ radius: CGFloat, _ fill: CGColor) {
        context.setFillColor(fill)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
    }
    if background {
        context.saveGState()
        context.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil))
        context.clip()
        let gradient = CGGradient(colorsSpace: nil, colors: [color(0xFF2D6F), color(0x22C7D9)] as CFArray, locations: [0, 1])!
        context.drawLinearGradient(gradient, start: CGPoint(x: 300, y: 924), end: CGPoint(x: 724, y: 100), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
    }
    box(CGRect(x: 152, y: 282, width: 720, height: 460), 50, plum)
    box(CGRect(x: 180, y: 310, width: 664, height: 404), 28, beige)
    for (index, stripe) in rainbow.enumerated() { box(CGRect(x: 216, y: 616 - index * 60, width: 592, height: 60), 0, stripe) }
    box(CGRect(x: 292, y: 456, width: 440, height: 160), 80, plum)
    if !small {
        for x in [320, 600] {
            box(CGRect(x: x, y: 484, width: 104, height: 104), 52, cream)
            box(CGRect(x: x + 30, y: 514, width: 44, height: 44), 22, plum)
        }
        box(CGRect(x: 316, y: 310, width: 392, height: 92), 18, plum)
        box(CGRect(x: 336, y: 310, width: 352, height: 72), 10, cream)
        for x in [390, 490, 590] { box(CGRect(x: x, y: 332, width: 44, height: 28), 14, plum) }
        box(CGRect(x: 216, y: 684, width: 190, height: 16), 8, cream)
    }
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
try draw(512).write(to: root.appendingPathComponent(".github/icon-512.png"))
let layers = root.appendingPathComponent("Packaging/Phantasie.icon/Assets")
try FileManager.default.createDirectory(at: layers, withIntermediateDirectories: true)
try draw(1024, background: false).write(to: layers.appendingPathComponent("hero.png"))
