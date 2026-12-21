// Draws the app icon. Usage: swift make-icon.swift out.iconset
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    let card = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s), xRadius: 185 * s, yRadius: 185 * s)
    NSColor(red: 0.11, green: 0.13, blue: 0.18, alpha: 1).setFill()
    card.fill()
    let bars: [(CGFloat, NSColor, Int)] = [(630, .systemGreen, 5), (472, .systemOrange, 3), (314, .systemRed, 1)]
    for (y, color, filled) in bars {
        for i in 0..<5 {
            (i < filled ? color : NSColor(white: 1, alpha: 0.14)).setFill()
            NSBezierPath(roundedRect: NSRect(x: (222 + CGFloat(i) * 118) * s, y: y * s, width: 106 * s, height: 96 * s), xRadius: 16 * s, yRadius: 16 * s).fill()
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
