import Cocoa

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: make_icon.swift <output.icns>\n", stderr)
    exit(1)
}
let outIcns = args[1]
let fm = FileManager.default
let tmpDir = NSTemporaryDirectory() + "TabletDriver.iconset"
try? fm.removeItem(atPath: tmpDir)
try fm.createDirectory(atPath: tmpDir, withIntermediateDirectories: true)

func renderIcon(px: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: px, height: px)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let s = CGFloat(px)
    let rect = NSRect(x: s * 0.08, y: s * 0.08, width: s * 0.84, height: s * 0.84)
    let bgPath = NSBezierPath(roundedRect: rect, xRadius: s * 0.20, yRadius: s * 0.20)
    let grad = NSGradient(starting: NSColor(calibratedRed: 0.14, green: 0.16, blue: 0.20, alpha: 1.0),
                          ending: NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.09, alpha: 1.0))!
    grad.draw(in: bgPath, angle: -90)

    NSColor(calibratedWhite: 1.0, alpha: 0.14).setStroke()
    bgPath.lineWidth = max(1.0, s * 0.015)
    bgPath.stroke()

    /* Subtle drawing surface outline */
    let padRect = NSRect(x: s * 0.19, y: s * 0.24, width: s * 0.56, height: s * 0.44)
    let padPath = NSBezierPath(roundedRect: padRect, xRadius: s * 0.05, yRadius: s * 0.05)
    NSColor(calibratedRed: 0.22, green: 0.26, blue: 0.33, alpha: 0.55).setFill()
    padPath.fill()
    NSColor(calibratedRed: 0.82, green: 0.87, blue: 0.94, alpha: 0.92).setStroke()
    padPath.lineWidth = max(1.2, s * 0.032)
    padPath.stroke()

    /* Expressive smooth stroke inside tablet surface */
    let stroke = NSBezierPath()
    stroke.lineWidth = max(1.0, s * 0.026)
    stroke.lineCapStyle = .round
    stroke.move(to: NSPoint(x: s * 0.28, y: s * 0.38))
    stroke.curve(to: NSPoint(x: s * 0.50, y: s * 0.48),
                 controlPoint1: NSPoint(x: s * 0.33, y: s * 0.54),
                 controlPoint2: NSPoint(x: s * 0.42, y: s * 0.34))
    NSColor(calibratedRed: 0.36, green: 0.68, blue: 1.0, alpha: 0.95).setStroke()
    stroke.stroke()

    /* Minimalist stylus pen */
    let pen = NSBezierPath()
    pen.lineWidth = max(1.5, s * 0.062)
    pen.lineCapStyle = .round
    pen.move(to: NSPoint(x: s * 0.52, y: s * 0.50))
    pen.line(to: NSPoint(x: s * 0.82, y: s * 0.80))
    NSColor.white.setStroke()
    pen.stroke()

    /* Pen tip */
    let tipRect = NSRect(x: s * 0.46, y: s * 0.44, width: s * 0.07, height: s * 0.07)
    let tip = NSBezierPath(ovalIn: tipRect)
    NSColor(calibratedRed: 0.36, green: 0.68, blue: 1.0, alpha: 1.0).setFill()
    tip.fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (name, px) in sizes {
    guard let png = renderIcon(px: px) else {
        fputs("Failed to render \(name)\n", stderr)
        exit(1)
    }
    try png.write(to: URL(fileURLWithPath: tmpDir + "/" + name))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tmpDir, "-o", outIcns]
try proc.run()
proc.waitUntilExit()
try? fm.removeItem(atPath: tmpDir)
guard proc.terminationStatus == 0 else {
    fputs("iconutil failed\n", stderr)
    exit(1)
}
print("Generated \(outIcns)")
