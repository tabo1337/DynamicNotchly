// Uygulama simgesini çizer: Resources/AppIcon.icns ve docs/logo.png
// Kullanım: xcrun swift scripts/make-icon.swift
import AppKit
import SwiftUI

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255, alpha])!
}
func gradient(_ stops: [(CGColor, CGFloat)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map(\.0) as CFArray, locations: stops.map(\.1))!
}

/// macOS simge şablonundaki sürekli köşeli kare.
func squircle(_ r: CGRect) -> CGPath {
    Path(roundedRect: r, cornerRadius: 185.4, style: .continuous).cgPath
}

/// Uygulamadaki adayla aynı biçim: üstte içbükey, altta yuvarlak köşeler (y yukarı doğru).
func island(center: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat, flare: CGFloat, radius: CGFloat) -> CGPath {
    let p = CGMutablePath(), l = center - width / 2, r = center + width / 2, b = top - height, k: CGFloat = 0.62
    p.move(to: .init(x: l - flare, y: top + 40))
    p.addLine(to: .init(x: l - flare, y: top))
    p.addCurve(to: .init(x: l, y: top - flare), control1: .init(x: l - flare * (1 - k), y: top), control2: .init(x: l, y: top - flare * (1 - k)))
    p.addLine(to: .init(x: l, y: b + radius))
    p.addCurve(to: .init(x: l + radius, y: b), control1: .init(x: l, y: b + radius * (1 - k)), control2: .init(x: l + radius * (1 - k), y: b))
    p.addLine(to: .init(x: r - radius, y: b))
    p.addCurve(to: .init(x: r, y: b + radius), control1: .init(x: r - radius * (1 - k), y: b), control2: .init(x: r, y: b + radius * (1 - k)))
    p.addLine(to: .init(x: r, y: top - flare))
    p.addCurve(to: .init(x: r + flare, y: top), control1: .init(x: r, y: top - flare * (1 - k)), control2: .init(x: r + flare * (1 - k), y: top))
    p.addLine(to: .init(x: r + flare, y: top + 40))
    p.closeSubpath()
    return p
}

/// DynamicNotchly simgesi: açık zemin üzerinde tek parça siyah çentik ve içinde üç beyaz ses çubuğu.
func render(_ pixels: Int) -> CGImage {
    let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    c.interpolationQuality = .high
    let body = CGRect(x: 100, y: 100, width: 824, height: 824), shape = squircle(body)

    // Zemin ve simge gölgesi
    c.saveGState()
    c.setShadow(offset: .init(width: 0, height: -10 * CGFloat(pixels) / 1024), blur: 24 * CGFloat(pixels) / 1024, color: rgb(0x000000, 0.32))
    c.addPath(shape); c.setFillColor(rgb(0xF2F2F4)); c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(shape); c.clip()
    c.drawLinearGradient(gradient([(rgb(0xFFFFFF), 0), (rgb(0xEDEDF0), 0.55), (rgb(0xDFDFE3), 1)]),
                         start: .init(x: 512, y: 924), end: .init(x: 512, y: 100), options: [])

    // Çentik / ada: üst kenardan sarkan tek parça siyah oyuk
    let notch = island(center: 512, top: 924, width: 470, height: 420, flare: 62, radius: 156)
    c.saveGState()
    c.setShadow(offset: .init(width: 0, height: -18 * CGFloat(pixels) / 1024), blur: 48 * CGFloat(pixels) / 1024, color: rgb(0x000000, 0.28))
    c.addPath(notch); c.setFillColor(rgb(0x0A0A0C)); c.fillPath()
    c.restoreGState()
    // Siyah gövdeye hafif derinlik: üstte koyu, altta saf siyah
    c.saveGState()
    c.addPath(notch); c.clip()
    c.drawLinearGradient(gradient([(rgb(0x1A1A1E), 0), (rgb(0x050506), 1)]),
                         start: .init(x: 512, y: 924), end: .init(x: 512, y: 504), options: [])
    c.restoreGState()

    // Üç beyaz ses çubuğu: minimal, küçük boyutta da okunur
    let heights: [CGFloat] = [126, 232, 154], width: CGFloat = 54, gap: CGFloat = 42
    let bars = CGMutablePath(), left = 512 - (width * 3 + gap * 2) / 2, midY: CGFloat = 690
    for (i, h) in heights.enumerated() {
        bars.addRoundedRect(in: CGRect(x: left + CGFloat(i) * (width + gap), y: midY - h / 2, width: width, height: h),
                            cornerWidth: width / 2, cornerHeight: width / 2)
    }
    c.addPath(bars); c.setFillColor(rgb(0xFFFFFF)); c.fillPath()

    // Üst kenarda ince cam parlaması
    c.addPath(shape); c.setLineWidth(5); c.replacePathWithStrokedPath(); c.clip()
    c.drawLinearGradient(gradient([(rgb(0xFFFFFF, 0.9), 0), (rgb(0xFFFFFF, 0.0), 1)]),
                         start: .init(x: 512, y: 924), end: .init(x: 512, y: 100), options: [])
    c.restoreGState()
    return c.makeImage()!
}

func write(_ image: CGImage, to path: String) {
    try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(filePath: path))
}

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().path
    .removingPercentEncoding!
let iconset = FileManager.default.temporaryDirectory.path() + "DynamicNotchly.iconset"
try? FileManager.default.removeItem(atPath: iconset)
try! FileManager.default.createDirectory(atPath: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    write(render(size), to: "\(iconset)/icon_\(size)x\(size).png")
    write(render(size * 2), to: "\(iconset)/icon_\(size)x\(size)@2x.png")
}
write(render(512), to: root + "/docs/logo.png")
let tool = Process()
tool.executableURL = URL(filePath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", iconset, "-o", root + "/Resources/AppIcon.icns"]
try! tool.run()
tool.waitUntilExit()
print(tool.terminationStatus == 0 ? "Simge hazır" : "iconutil başarısız")
