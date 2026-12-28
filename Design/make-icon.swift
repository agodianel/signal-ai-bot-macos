// Draws the app icon at every size macOS needs. Run: swift Design/make-icon.swift
import AppKit

let folder = URL(fileURLWithPath: "SignalBot/Assets.xcassets/AppIcon.appiconset")
func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
}

func draw(_ size: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)

    // Tile
    let tile = rounded(100, 100, 824, 824, 186)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -CGFloat(size) * 0.01), blur: CGFloat(size) * 0.022, color: color(0x000000, 0.3))
    c.addPath(tile); c.setFillColor(color(0x0E4A43)); c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(tile); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [color(0x1F8A78), color(0x0B3B3A)] as CFArray, locations: [0, 1])!,
                         start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    c.restoreGState()

    // Antenna
    c.setFillColor(color(0xFFF6E6)); c.addPath(rounded(494, 690, 36, 84, 18)); c.fillPath()
    c.setFillColor(color(0xFFB347)); c.fillEllipse(in: CGRect(x: 462, y: 752, width: 100, height: 100))

    // Speech bubble as the bot's head
    let head = CGMutablePath()
    head.addPath(rounded(232, 318, 560, 390, 150))
    let tail = CGMutablePath()
    tail.move(to: CGPoint(x: 330, y: 400)); tail.addLine(to: CGPoint(x: 312, y: 222))
    tail.addLine(to: CGPoint(x: 500, y: 340)); tail.closeSubpath()
    c.setFillColor(color(0xFFF6E6)); c.setStrokeColor(color(0xFFF6E6)); c.setLineJoin(.round); c.setLineWidth(28)
    c.addPath(head); c.fillPath()
    c.addPath(tail); c.drawPath(using: .fillStroke)

    // Eyes and smile
    c.setFillColor(color(0x0B3B3A))
    c.addPath(rounded(366, 500, 80, 112, 40)); c.fillPath()
    c.addPath(rounded(578, 500, 80, 112, 40)); c.fillPath()
    c.setStrokeColor(color(0x0B3B3A)); c.setLineCap(.round); c.setLineWidth(30)
    c.addArc(center: CGPoint(x: 512, y: 482), radius: 74, startAngle: .pi * 1.2, endAngle: .pi * 1.8, clockwise: false); c.strokePath()

    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon-\(points)@\(scale)x.png"
        try draw(points * scale).write(to: folder.appending(path: name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let info: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys]).write(to: folder.appending(path: "Contents.json"))
