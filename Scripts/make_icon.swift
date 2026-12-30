import AppKit
import CoreGraphics

let sizes = [16, 32, 64, 128, 256, 512, 1024]
let outDir = CommandLine.arguments[1]
for size in sizes {
    let s = CGFloat(size)
    let img = NSImage(size: NSSize(width: s, height: s))
    img.lockFocus()
    let rect = NSRect(x: s*0.06, y: s*0.06, width: s*0.88, height: s*0.88)
    let path = NSBezierPath(roundedRect: rect, xRadius: s*0.21, yRadius: s*0.21)
    if let grad = NSGradient(colors: [NSColor(calibratedRed: 0.48, green: 0.23, blue: 0.93, alpha: 1), NSColor(calibratedRed: 0.92, green: 0.28, blue: 0.60, alpha: 1), NSColor(calibratedRed: 0.04, green: 0.71, blue: 0.83, alpha: 1)]) {
        grad.draw(in: path, angle: -45)
    }
    // 柔和高光圆
    NSColor.white.withAlphaComponent(0.12).setFill()
    NSBezierPath(ovalIn: NSRect(x: s*0.45, y: s*0.55, width: s*0.55, height: s*0.55)).fill()

    // 白色小人：头、躯干、举起的双臂、分开站立的双腿
    NSColor.white.setStroke()
    NSColor.white.setFill()
    let lw = s * 0.085
    let body = NSBezierPath()
    body.lineWidth = lw
    body.lineCapStyle = .round
    body.lineJoinStyle = .round
    // 躯干
    body.move(to: NSPoint(x: s*0.50, y: s*0.60))
    body.line(to: NSPoint(x: s*0.50, y: s*0.40))
    // 高举双臂 V 字
    body.move(to: NSPoint(x: s*0.50, y: s*0.57))
    body.line(to: NSPoint(x: s*0.34, y: s*0.72))
    body.move(to: NSPoint(x: s*0.50, y: s*0.57))
    body.line(to: NSPoint(x: s*0.66, y: s*0.72))
    // 双腿
    body.move(to: NSPoint(x: s*0.50, y: s*0.40))
    body.line(to: NSPoint(x: s*0.37, y: s*0.22))
    body.move(to: NSPoint(x: s*0.50, y: s*0.40))
    body.line(to: NSPoint(x: s*0.63, y: s*0.22))
    body.stroke()
    NSBezierPath(ovalIn: NSRect(x: s*0.43, y: s*0.66, width: s*0.14, height: s*0.14)).fill()

    // 彩色纸屑点
    let dots: [(CGFloat, CGFloat, CGFloat, NSColor)] = [
        (0.22, 0.82, 0.045, NSColor(calibratedRed: 1, green: 0.85, blue: 0.2, alpha: 1)),
        (0.78, 0.84, 0.04, NSColor(calibratedRed: 0.2, green: 0.95, blue: 0.75, alpha: 1)),
        (0.20, 0.45, 0.035, NSColor(calibratedRed: 0.3, green: 0.85, blue: 1, alpha: 1)),
        (0.80, 0.45, 0.038, NSColor(calibratedRed: 1, green: 0.85, blue: 0.2, alpha: 1)),
        (0.50, 0.84, 0.028, NSColor.white)
    ]
    for (x, y, r, c) in dots {
        c.setFill()
        NSBezierPath(ovalIn: NSRect(x: s*x, y: s*y, width: s*r, height: s*r)).fill()
    }
    img.unlockFocus()
    let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
    let data = rep.representation(using: .png, properties: [:])!
    try! data.write(to: URL(fileURLWithPath: "\(outDir)/icon_\(size)x\(size).png"))
}
