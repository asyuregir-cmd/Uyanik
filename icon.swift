import AppKit

let outDir = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(calibratedRed: r, green: g, blue: b, alpha: a)
}

func render(_ size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // macOS simge ızgarası: 1024'te 824'lük kare, altta gölge payı
    let side = s * 0.805
    let rect = NSRect(x: (s - side) / 2, y: (s - side) / 2 + s * 0.012, width: side, height: side)
    let shape = NSBezierPath(roundedRect: rect, xRadius: side * 0.225, yRadius: side * 0.225)

    NSGraphicsContext.saveGraphicsState()
    let drop = NSShadow()
    drop.shadowColor = color(0, 0, 0, 0.32)
    drop.shadowBlurRadius = s * 0.022
    drop.shadowOffset = NSSize(width: 0, height: -s * 0.010)
    drop.set()
    color(0.1, 0.08, 0.3).setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    shape.addClip()

    // Geceden şafağa gökyüzü
    NSGradient(colors: [color(0.07, 0.07, 0.26), color(0.25, 0.17, 0.52), color(0.86, 0.33, 0.36), color(0.99, 0.62, 0.27)],
               atLocations: [0, 0.42, 0.74, 1], colorSpace: .deviceRGB)?.draw(in: rect, angle: -90)

    let ufuk = rect.minY + side * 0.27
    let gunesMerkez = NSPoint(x: s / 2, y: ufuk)
    let gunesR = side * 0.215

    // Güneşin ışıması
    NSGradient(starting: color(1, 0.86, 0.52, 0.65), ending: color(1, 0.75, 0.4, 0))?
        .draw(fromCenter: gunesMerkez, radius: gunesR * 0.8, toCenter: gunesMerkez, radius: gunesR * 2.2, options: [])

    // Yükselen güneş
    let gunes = NSBezierPath(ovalIn: NSRect(x: gunesMerkez.x - gunesR, y: gunesMerkez.y - gunesR, width: gunesR * 2, height: gunesR * 2))
    NSGradient(starting: color(1, 0.96, 0.74), ending: color(1, 0.78, 0.32))?.draw(in: gunes, angle: -90)

    // Ufuk: tepe
    let tepe = NSBezierPath()
    tepe.move(to: NSPoint(x: rect.minX - 2, y: ufuk + side * 0.012))
    tepe.curve(to: NSPoint(x: rect.maxX + 2, y: ufuk + side * 0.012),
               controlPoint1: NSPoint(x: rect.minX + side * 0.34, y: ufuk - side * 0.05),
               controlPoint2: NSPoint(x: rect.minX + side * 0.66, y: ufuk - side * 0.05))
    tepe.line(to: NSPoint(x: rect.maxX + 2, y: rect.minY - 2))
    tepe.line(to: NSPoint(x: rect.minX - 2, y: rect.minY - 2))
    tepe.close()
    NSGradient(starting: color(0.24, 0.1, 0.34), ending: color(0.09, 0.05, 0.2))?.draw(in: tepe, angle: -90)

    // Hilal
    let ayR = side * 0.135
    let ay = NSPoint(x: rect.minX + side * 0.69, y: rect.minY + side * 0.73)
    NSGraphicsContext.saveGraphicsState()
    let delik = NSBezierPath(rect: rect.insetBy(dx: -4, dy: -4))
    delik.appendOval(in: NSRect(x: ay.x - ayR * 0.48 - ayR * 0.88, y: ay.y + ayR * 0.3 - ayR * 0.88, width: ayR * 1.76, height: ayR * 1.76))
    delik.windingRule = .evenOdd
    delik.addClip()
    color(1, 0.97, 0.86).setFill()
    NSBezierPath(ovalIn: NSRect(x: ay.x - ayR, y: ay.y - ayR, width: ayR * 2, height: ayR * 2)).fill()
    NSGraphicsContext.restoreGraphicsState()

    // Yıldızlar küçük boyutta seçilmez
    if size >= 64 {
        for (x, y, r) in [(0.24, 0.80, 0.013), (0.38, 0.66, 0.009), (0.16, 0.62, 0.008), (0.44, 0.86, 0.010), (0.86, 0.56, 0.008)] as [(CGFloat, CGFloat, CGFloat)] {
            color(1, 1, 1, 0.9).setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.minX + side * x - side * r, y: rect.minY + side * y - side * r, width: side * r * 2, height: side * r * 2)).fill()
        }
    }
    NSGraphicsContext.restoreGraphicsState()

    // İnce iç kenar
    let edge = NSBezierPath(roundedRect: rect.insetBy(dx: s * 0.002, dy: s * 0.002), xRadius: side * 0.222, yRadius: side * 0.222)
    edge.lineWidth = max(s * 0.004, 0.5)
    color(1, 1, 1, 0.18).setStroke()
    edge.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try render(size).write(to: URL(fileURLWithPath: "\(outDir)/icon_\(size)x\(size).png"))
    try render(size * 2).write(to: URL(fileURLWithPath: "\(outDir)/icon_\(size)x\(size)@2x.png"))
}
