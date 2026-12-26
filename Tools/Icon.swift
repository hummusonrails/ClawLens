// Draw the original optical mark at native App Store resolution with no alpha.
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 4096,
                    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func color(_ hex: Int) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(hex >> 16) / 255, CGFloat((hex >> 8) & 255) / 255,
                                             CGFloat(hex & 255) / 255, 1])!
}
func gradient(_ colors: [Int], _ from: CGPoint, _ to: CGPoint) {
    ctx.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors.map(color) as CFArray, locations: nil)!,
                           start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}
gradient([0x192933, 0x081316, 0x041113], CGPoint(x: 0, y: 1024), CGPoint(x: 750, y: 0))
ctx.setLineCap(.round)
let center = CGPoint(x: 512, y: 512)
func crescent(_ radius: CGFloat, _ width: CGFloat, _ angle: CGFloat, _ colors: [Int]) {
    ctx.saveGState()
    ctx.setLineWidth(width)
    ctx.addArc(center: center, radius: radius, startAngle: .pi * angle, endAngle: .pi * (2 - angle), clockwise: false)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    gradient(colors, CGPoint(x: 180, y: 800), CGPoint(x: 730, y: 190))
    ctx.restoreGState()
}
crescent(316, 124, 0.215, [0xF3FFCA,0xBEFF9D,0x67EFBE])
crescent(146, 72, 0.277, [0xD1FFA1,0x50E6C2])
ctx.setFillColor(color(0xFF845B))
ctx.fillEllipse(in: CGRect(x: 682, y: 424, width: 176, height: 176))
let url = URL(fileURLWithPath: "ClawLens/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(output, ctx.makeImage()!, nil)
precondition(CGImageDestinationFinalize(output))
