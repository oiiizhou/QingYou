import AppKit

// 浅色瓷面和蓝色指针。所有尺寸由同一套矢量轮廓独立绘制。
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: a)
}
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        let ctx = NSGraphicsContext.current!.cgContext
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        func tile(_ inset: CGFloat) -> NSBezierPath {
            let path = NSBezierPath()
            path.move(to: p(512, 96))
            for i in 0..<4 {
                let rotation = CGAffineTransform(translationX: 512, y: 512)
                    .rotated(by: CGFloat(i) * .pi / 2).translatedBy(x: -512, y: -512)
                func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { p(x,y).applying(rotation) }
                path.line(to: q(618,96))
                path.curve(to: q(856,168), controlPoint1: q(752,96), controlPoint2: q(803,115))
                path.curve(to: q(928,406), controlPoint1: q(909,221), controlPoint2: q(928,272))
                path.line(to: q(928,512))
            }
            path.close()
            let factor = 1 - inset / 416
            path.transform(using: AffineTransform(m11: factor, m12: 0, m21: 0, m22: factor,
                                                 tX: 512*(1-factor), tY: 512*(1-factor)))
            return path
        }
        func gradient(_ path: NSBezierPath, _ colors: [NSColor], _ angle: CGFloat = -90) {
            NSGradient(colors: colors)!.draw(in: path, angle: angle)
        }
        func shadow(_ path: NSBezierPath, _ ink: NSColor, _ blur: CGFloat, _ dy: CGFloat) {
            let s = CGFloat(pixels) / 1024
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: dy*s), blur: blur*s, color: ink.cgColor)
            ink.setFill(); path.fill()
            ctx.restoreGState()
        }
        let base = tile(0)
        shadow(base, color(0.05,0.12,0.24,0.28), 19, -12)
        gradient(base, [.white, color(0.86,0.89,0.94), color(0.65,0.71,0.8)])
        gradient(tile(6), [.white, color(0.98,0.99,1), color(0.9,0.93,0.98), color(0.83,0.87,0.94)], -69)
        let rim = tile(10)
        rim.lineWidth = 5
        color(1,1,1,0.66).setStroke(); rim.stroke()

        // 圆角指针的内凹处保留足够的负空间，缩小后仍能看清方向。
        let arrow = NSBezierPath()
        arrow.move(to: p(340,692))
        arrow.curve(to: p(380,725), controlPoint1: p(333,723), controlPoint2: p(351,740))
        arrow.line(to: p(779,522))
        arrow.curve(to: p(775,470), controlPoint1: p(810,506), controlPoint2: p(808,480))
        arrow.line(to: p(626,432))
        arrow.curve(to: p(618,409), controlPoint1: p(613,429), controlPoint2: p(610,420))
        arrow.line(to: p(725,270))
        arrow.curve(to: p(720,229), controlPoint1: p(737,254), controlPoint2: p(735,240))
        arrow.line(to: p(656,181))
        arrow.curve(to: p(615,187), controlPoint1: p(641,170), controlPoint2: p(626,172))
        arrow.line(to: p(510,328))
        arrow.curve(to: p(486,328), controlPoint1: p(503,338), controlPoint2: p(494,338))
        arrow.line(to: p(405,207))
        arrow.curve(to: p(352,223), controlPoint1: p(387,181), controlPoint2: p(355,190))
        arrow.close()
        arrow.transform(using: AffineTransform(m11: 0.94, m12: 0, m21: -0.085, m22: 0.94, tX: 92, tY: 61))
        shadow(arrow, color(0.05,0.23,0.64,0.4), 38, -22)
        let edge = arrow.copy() as! NSBezierPath
        edge.transform(using: AffineTransform(translationByX: 0, byY: -10))
        gradient(edge, [color(0.04,0.5,0.96),color(0.06,0.17,0.68)])
        gradient(arrow, [color(0.12,0.84,1),color(0.02,0.52,1),color(0.14,0.28,0.93)], -61)
        ctx.saveGState()
        arrow.addClip()
        let shine = NSBezierPath(ovalIn: NSRect(x: -80,y: 465,width: 1024,height: 680))
        gradient(shine, [color(1,1,1,0.04),color(1,1,1,0.2)], -82)
        arrow.lineWidth = 12
        color(1,1,1,0.33).setStroke(); arrow.stroke()
        ctx.restoreGState()
        // 三道点击刻线在小尺寸下略加粗。
        for (start, end) in [(p(245,796),p(288,754)), (p(397,842),p(392,799)), (p(212,650),p(259,655))] {
            let ray = NSBezierPath()
            ray.move(to: start); ray.line(to: end)
            ray.lineWidth = pixels <= 32 ? 46 : 31
            ray.lineCapStyle = .round
            color(0.05,0.49,0.96).setStroke(); ray.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        let filename = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(filename))
    }
}
