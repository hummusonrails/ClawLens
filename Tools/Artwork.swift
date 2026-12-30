// The blue hour, seen through a pair of reading glasses.
// Run with xcrun swift Tools/Artwork.swift on macOS. The web version uses the kit credited in Docs/Artwork.md.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

typealias F = CGFloat
typealias P = CGPoint
typealias R = CGRect
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func paint(_ n: Int, _ a: F = 1) -> CGColor {
    CGColor(colorSpace: space, components: [F(n >> 16 & 255) / 255, F(n >> 8 & 255) / 255, F(n & 255) / 255, a])!
}

struct Random {
    var seed: UInt64
    mutating func next() -> F {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return F((seed >> 32) % 100000) / 100000
    }
}

final class Poster {
    let context: CGContext
    let header: Bool
    let social: Bool
    let mascot: CGImage?
    let size: CGSize
    let sea = 0x081c2a
    let moon = 0xe3ffc5
    let foam = 0xc7fbe3
    let orange = 0xff8857
    var random = Random(seed: 210)

    init(header: Bool, mascot: CGImage? = nil, social: Bool = false) {
        self.mascot = mascot
        self.social = social
        self.header = header
        let width = 3840, height = social ? 1920 : header ? 1646 : 2560
        size = CGSize(width: width, height: height)
        context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: 4 * width, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.translateBy(x: size.width/2, y: size.height/2)
        context.scaleBy(x: 1, y: -1)
        context.setLineCap(.round)
        context.setLineJoin(.round)
    }

    func hold(_ block: () -> Void) {
        context.saveGState()
        block()
        context.restoreGState()
    }

    func shade(_ from: P, _ to: P, _ colors: [Int]) {
        let gradient = CGGradient(colorsSpace: space, colors: colors.map { paint($0) } as CFArray, locations: nil)!
        context.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    func vertical(_ start: F, _ end: F, _ colors: [Int]) {
        shade(P(x: 0, y: start), P(x: 0, y: end), colors)
    }
    func glow(_ x: F, _ y: F, _ r: F, _ c: Int, _ a: F) {
        let g = CGGradient(colorsSpace: space, colors: [paint(c,a),paint(c,0)] as CFArray, locations: nil)!
        let center = P(x: x, y: y)
        context.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: r, options: [])
    }
    func dot(_ x: F, _ y: F, _ r: F, _ c: Int, _ a: F = 1) {
        context.setFillColor(paint(c,a))
        context.fillEllipse(in: R(x: x-r, y: y-r, width: r*2, height: r*2))
    }
    func line(_ a: P, _ b: P, _ w: F, _ color: Int, _ alpha: F = 1) {
        context.setStrokeColor(paint(color,alpha))
        context.setLineWidth(w)
        context.move(to: a)
        context.addLine(to: b)
        context.strokePath()
    }
    func trace(_ path: CGPath, _ thickness: F, _ color: Int, _ alpha: F = 1) {
        context.addPath(path)
        context.setLineWidth(thickness)
        context.setStrokeColor(paint(color, alpha))
        context.strokePath()
    }
    func star(_ x: F, _ y: F, _ s: F, _ c: Int) {
        glow(x, y, 6*s, c, 0.25)
        hold {
            context.translateBy(x: x, y: y)
            context.scaleBy(x: s, y: s * 1.33)
            context.move(to: P(x: 0, y: -1))
            for i in 0..<4 {
                let t = F(i) * F.pi / 2
                context.addCurve(to: P(x: cos(t), y: sin(t)),
                                 control1: P(x: sin(t)*0.16, y: -cos(t)*0.16),
                                 control2: P(x: cos(t)*0.16, y: sin(t)*0.16))
            }
            context.setFillColor(paint(c))
            context.fillPath()
        }
    }

    // The horizon is a continuous panorama across both lenses. The night sky runs beyond the crops.
    func sky() {
        vertical(-1250, 440, [0x060d22,0x0b1b32,0x0e3842,0x186c65,0x8deeb9,0xffefbe])
        glow(-1150, -310, 1240, 0x4074b8, 0.51)
        glow(930, -450, 1280, 0x0ed8b7, 0.35)
        glow(-170, 270, 1240, 0xe1ffb5, 0.88)
        for i in 0..<1500 {
            let x = random.next()*3900 - 1950
            let y = random.next()*1620 - 1300
            let r = random.next()
            let a = random.next() * (i%6 == 0 ? 1 : 0.68)
            dot(x, y, r*r*2.9 + 0.72, moon, a)
        }
        for i in 0..<12 {
            let t = F(i)
            hold {
                context.rotate(by: (-14 + t*1.3) * .pi / 180)
                let x = 1990 + t*91, y = 550 + t*44
                context.setLineWidth(i == 4 ? 2.5 : 1.65)
                context.setStrokeColor(paint(foam, i == 4 ? 0.49 : 0.14))
                if i == 6 { context.setLineDash(phase: 0, lengths: [6,12]) }
                context.strokeEllipse(in: R(x: -x, y: 350-y, width: x*2, height: y*2))
            }
        }
        for (x,y,r) in [(-910,-282,28),(-633,-572,17),(-1440,-154,16),(-1060,48,17),
                        (976,-125,24),(1371,-461,14),(513,-653,23),(109, -392,24),(-330,-867,20)] {
            star(F(x),F(y),F(r),0xfffee2)
        }
        if let mascot {
            satellite(mascot)
        } else if !social {
            glow(1230,-290,218,orange,0.43)
            dot(1230,-290,42,orange)
            glow(1218,-305,36,0xfff2af,0.72)
        }
    }

    // Keep the kit graphic intact. Light, orbit and glints are all behind it.
    func satellite(_ mark: CGImage) {
        hold {
            context.translateBy(x: 1200, y: -325)
            glow(0, 8, 315, 0xff9777, 0.46)
            glow(0, 0, 207, 0xffcf91, 0.86)
            hold {
                context.rotate(by: -22 * .pi / 180)
                let orbit = CGPath(ellipseIn: R(x: -230, y: -56, width: 460, height: 112), transform: nil)
                trace(orbit, 10, 0xffbf76, 0.08)
                trace(orbit, 3.4, 0xffe19f, 0.82)
                star(224, -13, 14, 0xfff3bf)
                star(-226, 10, 7, 0xffd589)
                dot(186, 33, 3.7, 0xffefc8)
            }
            context.interpolationQuality = .high
            context.scaleBy(x: 1, y: -1)
            context.draw(mark, in: R(x: -136, y: -136, width: 272, height: 272))
        }
    }

    func ridge(_ heights: [F], span: F, noise: F, start: F, end: F, colors: [Int], forest: F = 0) {
        let path = CGMutablePath()
        path.move(to: P(x: -span, y: 1450))
        var bump: F = 0
        for j in 0...1800 {
            let u = F(j) / 1800
            let t = u * F(heights.count - 1), i = min(Int(t), heights.count-2)
            let x = (u*2 - 1) * span
            bump = bump * 0.89 + (random.next()-0.5)*noise
            let y = heights[i] + (heights[i+1]-heights[i])*(t-F(i)) + bump
            if forest > 0 && j % 4 == 0 {
                let tree = forest * (0.14 + random.next()) * (0.18 + abs(2*u-1))
                for b in 0...4 {
                    let h = F(b) / 5
                    path.addLine(to: P(x: x-(1-h)*tree*0.15, y: y-tree*h))
                    path.addLine(to: P(x: x-(1-h)*tree*0.076, y: y-tree*h))
                }
                path.addLine(to: P(x: x, y: y-tree))
                for b in (0...4).reversed() {
                    let h = F(b) / 5
                    path.addLine(to: P(x: x+(1-h)*tree*0.15, y: y-tree*h))
                    path.addLine(to: P(x: x+(1-h)*tree*0.076, y: y-tree*h))
                }
            }
            path.addLine(to: P(x: x, y: y))
        }
        path.addLine(to: P(x: span, y: 1450))
        path.closeSubpath()
        hold {
            context.addPath(path)
            context.clip()
            vertical(start, end, colors)
        }
    }

    func valley() {
        ridge([-214,-110,-271,-230,-90,-36,75,162,130,222,247,188,77,-89,-16,-129,-106,-226,-134],
              span: 1940, noise: 7, start: -300, end: 434, colors: [0x204467,0x31888a,0xa4e5ae])
        ridge([-218,-53,-112,25,60,139,160,202,298,261,300,233,169,112,-6,84,-2,-96,-167],
              span: 1940, noise: 4, start: -225, end: 436, colors: [0x0f3551,0x196065,0x6db991], forest: 31)
        ridge([-56,12,148,165,271,311,340,335,294,213,66,12,-40],
              span: 1940, noise: 6, start: -90, end: 415, colors: [0x0c243b,0x134652,0x25796e], forest: 48)
        hold {
            context.clip(to: R(x: -2000, y: 344, width: 4000, height: 1200))
            vertical(344, 950, [0xd0ffc4,0x5ed5bd,0x14847f,0x104653,0x091b28])
            glow(30,350,434,0xfff7b6,0.95)
            for i in 0..<1900 {
                let y = random.next()*810 + 344
                let x = random.next()*3600 - 1800
                let w = random.next()*115*(y-320)/500 + 6
                line(P(x: x-w/2, y: y),P(x: x+w/2, y: y),1.1+random.next()*3,
                     i%2 == 0 ? 0x06384c : 0xffffbe, random.next()*0.56)
            }
        }
        ridge([62,130,266,272,345,471,621,774,886,690,620,468,381,266,155,85,10],
              span: 1930, noise: 5, start: 44, end: 775, colors: [0x0b1c32,0x0f3541,0x0e5858], forest: 99)
        ridge([190,352,410,526,686,868,917,1027,971,804,604,427,384,145],
              span: 1930, noise: 8, start: 189, end: 1050, colors: [0x081329,0x0a2332,0x071b2b], forest: 169)
    }

    func lens(_ sign: F) -> CGPath {
        func p(_ x: F, _ y: F) -> P { P(x: x*sign, y: y) }
        let path = CGMutablePath()
        path.move(to: p(67,-62))
        path.addCurve(to: p(655,-100), control1: p(83,-207), control2: p(630,-226))
        path.addCurve(to: p(475,253), control1: p(676,56), control2: p(644,222))
        path.addCurve(to: p(67,-62), control1: p(161,312), control2: p(88,149))
        path.closeSubpath()
        return path
    }

    func daylight() {
        vertical(-216, 210, [0x27489c,0x828edd,0xffaf94,0xffd796,0x4b6199])
        let sun = P(x: 399, y: -3)
        glow(sun.x,sun.y,345,0xff7955,0.94)
        glow(sun.x,sun.y,197,0xffcc70,0.88)
        hold {
            context.addEllipse(in: R(x: sun.x-93, y: sun.y-93, width: 186, height: 186))
            context.clip()
            vertical(-96,64,[0xffffe7,0xffeca0,0xff9252])
            for i in 0...6 {
                let y = 13 + F(i)*9.5
                line(P(x: 290,y: y),P(x: 494,y: y),F(i)*0.55+1,0xf78867)
            }
        }
        for _ in 0..<147 {
            let x = random.next()*1400 - 700, y = random.next()*142 - 180
            dot(x,y,0.6+random.next()*1.7,0xfff7cf,0.72)
        }
        star(-436,-81,17,0xfff6ce)
        star(235,-71,11,0xfff6ce)
        ridge([-10,-37,32,9,-63,6,43,18,40,56,41,21,55,73,86,55,41,3,-32],
              span: 696, noise: 3.7, start: -57, end: 98, colors: [0x465eb7,0x8a77b4,0xf6a98b])
        ridge([-22,9,6,45,77,44,67,91,80,93,99,95,85,80,52,0,12],
              span: 696, noise: 3, start: -28, end: 128, colors: [0x1f468a,0x465293,0xa3748b], forest: 16)
        hold {
            context.clip(to: R(x: -700, y: 104, width: 1400, height: 228))
            vertical(104, 231, [0xffb68a,0x8289bd,0x28497e])
            glow(396,106,141,0xffd686,0.97)
            for _ in 0..<390 {
                let x = random.next()*1200 - 600, y = random.next()*156 + 104
                line(P(x: x, y: y),P(x: x+random.next()*35+2, y: y),
                     random.next()*2.9+0.7,0xfffaba,random.next()*0.63)
            }
        }
        ridge([-23,70,85,123,194,236,190,127,95,52,88,139,180,201,129,84,31],
              span: 696, noise: 2.7, start: -20, end: 234, colors: [0x112753,0x243b68,0x153960], forest: 35)
        ridge([68,121,208,265,297,258,242,225,196,228,264,317,267,215,162,61],
              span: 696, noise: 2.9, start: 91, end: 275, colors: [0x051739,0x102b45], forest: 69)
        hold {
            context.rotate(by: -.pi/7)
            for x: F in [-532, -221, 383] {
                line(P(x:x, y:-510), P(x:x, y:590), 62, 0xf7ffea, 0.115)
                line(P(x:x+51, y:-510), P(x:x+51, y:590), 14, 0xf7ffea, 0.17)
            }
        }
    }

    func glasses() {
        // StoreArt.swift writes the display on these lenses. Keep the two placements the same.
        if social { context.translateBy(x: 840, y: -105) }
        let scale: F = social ? 1.15 : header ? 0.90 : 1.31
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: 0, y: -13)
        context.rotate(by: -6.5 * .pi / 180)
        // The folded temples sit behind the front frame.
        for side: F in [-1,1] {
            func p(_ x: F, _ y: F) -> P { P(x: x*side, y: y) }
            let temple = CGMutablePath()
            temple.move(to: p(679,-90))
            temple.addLine(to: p(406,-244))
            temple.addQuadCurve(to: p(341,-251), control: p(374,-261))
            temple.addLine(to: p(165,-199))
            trace(temple,41,sea)
            trace(temple,24,0x123a47)
            hold {
                context.translateBy(x: 0, y: -16)
                trace(temple,5,0xe5ffdc,0.87)
            }
            line(p(524,-173),p(411,-237),5,0x509393,0.8)
        }
        let both = CGMutablePath()
        both.addPath(lens(1))
        both.addPath(lens(-1))
        hold {
            context.setShadow(offset: CGSize(width: 12, height: -45), blur: 63, color: paint(0x042f3c,0.59))
            context.addPath(both)
            context.setFillColor(paint(sea))
            context.fillPath()
        }
        hold {
            context.addPath(both)
            context.clip()
            daylight()
            if social {
                context.setFillColor(paint(0x04191f, 0.60))
                context.fill(R(x: -700, y: -270, width: 1400, height: 600))
            }
        }
        let bridge = CGMutablePath()
        bridge.move(to: P(x: -68, y: -32))
        bridge.addQuadCurve(to: P(x: 68, y: -32), control: P(x: 0, y: -107))
        trace(bridge,42,sea)
        hold {
            context.translateBy(x: 0, y: -16)
            trace(bridge,6,moon)
        }
        trace(both,53,0x123749)
        hold {
            context.translateBy(x: 0, y: -2)
            trace(both,46,0xa2e7c8)
        }
        trace(both,39,0x082128)
        hold {
            context.translateBy(x: 0, y: -12)
            trace(both,5,0x2a696d,0.77)
        }
        for side: F in [-1,1] {
            func p(_ x: F, _ y: F) -> P { P(x:x*side, y:y) }
            line(p(631,-94),p(691,-91),68,0x092632)
            line(p(638,-118),p(695,-115),6,0x9eeacf)
            line(p(661,-95),p(679,-94),10,moon)
            line(p(80,21),p(43,89),22,0x164553,0.78)
            line(p(69,34),p(44,79),7,0x91c9ac,0.86)
        }
        star(592,-149,42,0xffffeb)
        star(-562,222,20,moon)
    }

    func finish() throws {
        sky()
        valley()
        hold { glasses() }
        let directory = URL(fileURLWithPath: mascot == nil && !social ? ".build/Creative" : ".build/Brand", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = social ? "social" : mascot == nil ? (header ? "header" : "search") : "ClawLens-OpenClaw"
        func save(_ image: CGImage, _ path: URL) {
            let target = CGImageDestinationCreateWithURL(path as CFURL, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(target, image, nil)
            precondition(CGImageDestinationFinalize(target))
        }
        let image = context.makeImage()!
        save(image,directory.appendingPathComponent(name + ".png"))
        let proof = URL(fileURLWithPath: ".build/Proofs", isDirectory: true)
        try FileManager.default.createDirectory(at: proof, withIntermediateDirectories: true)
        if social { return }
        let safe = header ? R(x:1097,y:493,width:1646,height:661) : R(x:836,y:765,width:2168,height:1030)
        var crops = [(name,R(origin:.zero,size:size),960),(name+"-crop",safe,503)]
        if mascot != nil { crops.append(("panorama", R(x:0,y:95,width:3840,height:1456),1800)) }
        for (label,crop,w) in crops {
            let h = Int(F(w)*crop.height/crop.width)
            let scaled = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:space,
                                   bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
            scaled.interpolationQuality = .high
            scaled.draw(image.cropping(to:crop)!,in:R(x:0,y:0,width:w,height:h))
            save(scaled.makeImage()!,proof.appendingPathComponent(label+".png"))
        }
    }
}

for header in [true,false] {
    try autoreleasepool { try Poster(header:header).finish() }
}
let kit = URL(fileURLWithPath: ".github/OpenClawMascot.png")
guard let source = CGImageSourceCreateWithURL(kit as CFURL, nil),
      let mark = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    fatalError("Missing OpenClaw kit file")
}
try Poster(header: true, mascot: mark).finish()
try Poster(header: true, social: true).finish()
