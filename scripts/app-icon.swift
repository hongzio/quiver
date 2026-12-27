import AppKit

// Quiver 앱 아이콘을 그려 Resources/AppIcon.icns 로 만든다. 사용: scripts/app-icon.sh
// 그림은 메뉴바 아이콘과 같은 Lucide "bow-arrow" (ISC License, Copyright (c) Lucide Contributors)
let out = CommandLine.arguments[1]  // .iconset 폴더
let S: CGFloat = 1024

func superellipse(_ r: CGRect, n: CGFloat = 5) -> CGPath {
    let p = CGMutablePath()
    let a = r.width / 2, b = r.height / 2, cx = r.midX, cy = r.midY
    for i in 0...720 {
        let t = CGFloat(i) / 720 * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = cx + a * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n)
        let y = cy + b * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n)
        i == 0 ? p.move(to: .init(x: x, y: y)) : p.addLine(to: .init(x: x, y: y))
    }
    p.closeSubpath()
    return p
}

func hex(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}

struct Design { let name: String; let top: UInt32; let bottom: UInt32; let svg: String; let glyph: CGFloat; let dark: Bool }

let lucide = "M17 3h4v4m-2.425 4.082a13 13 0 0 1 1.048 9.027a1.17 1.17 0 0 1-1.914.597L14 17m-7-7L3.29 6.29a1.17 1.17 0 0 1 .6-1.91a13 13 0 0 1 9.03 1.05M7 14a1.7 1.7 0 0 0-1.207.5l-2.646 2.646A.5.5 0 0 0 3.5 18H5a1 1 0 0 1 1 1v1.5a.5.5 0 0 0 .854.354L9.5 18.207A1.7 1.7 0 0 0 10 17v-2a1 1 0 0 0-1-1zm2.707.293L21 3"
func bow(_ color: String) -> String {
    "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'><path fill='none' stroke='\(color)' stroke-linecap='round' stroke-linejoin='round' stroke-width='2' d='\(lucide)'/></svg>"
}

let design = Design(name: "graphite-bow", top: 0x3A3F47, bottom: 0x16181C, svg: bow("#5EF0B5"), glyph: 520, dark: true)

func render(_ d: Design, size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    let c = g.cgContext
    c.scaleBy(x: size / S, y: size / S)
    // macOS 아이콘 격자: 1024 캔버스에 824 크기의 둥근 사각형
    let box = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = superellipse(box)
    c.saveGState()
    c.setShadow(offset: .init(width: 0, height: -14), blur: 30, color: hex(0, 0.35))
    c.addPath(shape); c.setFillColor(hex(d.bottom)); c.fillPath()
    c.restoreGState()
    c.saveGState(); c.addPath(shape); c.clip()
    let grad = CGGradient(colorsSpace: nil, colors: [hex(d.top), hex(d.bottom)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(grad, start: .init(x: 0, y: box.maxY), end: .init(x: 0, y: box.minY), options: [])
    // 위쪽 유리 반사
    let gloss = CGGradient(colorsSpace: nil, colors: [hex(0xFFFFFF, d.dark ? 0.10 : 0.22), hex(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
    c.drawRadialGradient(gloss, startCenter: .init(x: box.midX, y: box.maxY + 120), startRadius: 0, endCenter: .init(x: box.midX, y: box.maxY + 120), endRadius: 640, options: [])
    c.restoreGState()
    // 가장자리 얇은 빛
    c.saveGState(); c.addPath(shape); c.clip()
    c.addPath(shape); c.setStrokeColor(hex(0xFFFFFF, d.dark ? 0.16 : 0.30)); c.setLineWidth(5); c.strokePath()
    c.restoreGState()
    // 그림
    let img = NSImage(data: Data(d.svg.utf8))!
    let r = CGRect(x: (S - d.glyph) / 2, y: (S - d.glyph) / 2, width: d.glyph, height: d.glyph)
    c.saveGState()
    c.setShadow(offset: .init(width: 0, height: -10), blur: 22, color: hex(0, d.dark ? 0.5 : 0.22))
    img.draw(in: r)
    c.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func save(_ rep: NSBitmapImageRep, _ path: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

// iconutil 이 요구하는 크기들
for pt in [16, 32, 128, 256, 512] {
    save(render(design, size: CGFloat(pt)), "\(out)/icon_\(pt)x\(pt).png")
    save(render(design, size: CGFloat(pt * 2)), "\(out)/icon_\(pt)x\(pt)@2x.png")
}
