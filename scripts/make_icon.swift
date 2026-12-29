// Draws the app icon and writes an .iconset folder.
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)
    let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: NSColor(red: 0.16, green: 0.22, blue: 0.47, alpha: 1), ending: NSColor(red: 0.30, green: 0.44, blue: 0.86, alpha: 1))!.draw(in: plate, angle: 90)
    NSColor.white.set()
    // The note
    NSBezierPath(rect: NSRect(x: 540, y: 470, width: 44, height: 300)).fill()
    let head = NSBezierPath(ovalIn: NSRect(x: -88, y: -64, width: 176, height: 128))
    var turn = AffineTransform(translationByX: 502, byY: 470)
    turn.rotate(byDegrees: 18)
    head.transform(using: turn)
    head.fill()
    let flag = NSBezierPath()
    flag.move(to: NSPoint(x: 540, y: 770))
    flag.curve(to: NSPoint(x: 696, y: 590), controlPoint1: NSPoint(x: 600, y: 700), controlPoint2: NSPoint(x: 700, y: 690))
    flag.curve(to: NSPoint(x: 584, y: 660), controlPoint1: NSPoint(x: 668, y: 640), controlPoint2: NSPoint(x: 630, y: 656))
    flag.close()
    flag.fill()
    // The tray it drops into
    let tray = NSBezierPath()
    tray.move(to: NSPoint(x: 300, y: 390))
    tray.line(to: NSPoint(x: 300, y: 270))
    tray.line(to: NSPoint(x: 724, y: 270))
    tray.line(to: NSPoint(x: 724, y: 390))
    tray.lineWidth = 48
    tray.lineCapStyle = .round
    tray.lineJoinStyle = .round
    tray.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
