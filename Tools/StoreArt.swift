// Draw the store and repository artwork around unmodified iPhone simulator captures.
// Run with xcrun swift Tools/StoreArt.swift at the root of the project.
import AppKit
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

let space = CGColorSpace(name: CGColorSpace.sRGB)!
typealias F = CGFloat
typealias Point = CGPoint
typealias Rect = CGRect
let pine = 0x102124, dew = 0xbdff9e, paper = 0xf6f8ef, peach = 0xff8962
let folder = ".build"
let iconPath = "ClawLens/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
for sub in ["Showcase", "ShowcaseMedium", "Proofs", "Media"] {
    try FileManager.default.createDirectory(atPath: folder + "/" + sub, withIntermediateDirectories: true)
}

func color(_ n: Int, _ a: F = 1) -> CGColor {
    CGColor(colorSpace: space, components: [F(n >> 16 & 255) / 255, F(n >> 8 & 255) / 255, F(n & 255) / 255, a])!
}

func image(_ path: String) -> CGImage {
    let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil)!
    return CGImageSourceCreateImageAtIndex(source, 0, nil)!
}
func source(_ key: String, medium: Bool = false) -> CGImage {
    let capture = image(folder + (medium ? "/Medium/" : "/Screens/") + key + ".png")
    precondition(capture.width == (medium ? 1206 : 1320) && capture.height == (medium ? 2622 : 2868))
    return capture
}

func output(_ im: CGImage, _ path: String) {
    let url = URL(fileURLWithPath: folder + "/" + path + ".png")
    let png = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(png, im, nil)
    precondition(CGImageDestinationFinalize(png))
}

struct Canvas {
    let c: CGContext
    let w: F, h: F

    init(_ width: Int, _ height: Int, designWidth: F? = nil) {
        w = designWidth ?? F(width)
        let scale = F(width) / w
        h = F(height) / scale
        c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.interpolationQuality = .high
        c.translateBy(x: 0, y: F(height))
        c.scaleBy(x: scale, y: -scale)
    }
    func local(_ draw: () -> Void) {
        c.saveGState()
        draw()
        c.restoreGState()
    }
    func rounded(_ r: Rect, _ radius: F) -> CGPath {
        CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
    func linear(_ colors: [Int], _ from: Point, _ to: Point) {
        let g = CGGradient(colorsSpace: space, colors: colors.map { color($0) } as CFArray, locations: nil)!
        c.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    func glow(_ x: F, _ y: F, _ r: F, _ col: Int, _ alpha: F) {
        let g = CGGradient(colorsSpace: space, colors: [color(col, alpha), color(col, 0)] as CFArray, locations: nil)!
        let center = Point(x: x, y: y)
        c.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: r, options: [])
    }
    func disc(_ x: F, _ y: F, _ r: F, _ col: Int, _ a: F = 1) {
        c.setFillColor(color(col, a))
        c.fillEllipse(in: Rect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }
    func picture(_ im: CGImage, _ rect: Rect, _ radius: F = 0) {
        local {
            if radius > 0 { c.addPath(rounded(rect, radius)); c.clip() }
            c.translateBy(x: rect.minX, y: rect.maxY)
            c.scaleBy(x: 1, y: -1)
            c.draw(im, in: Rect(origin: .zero, size: rect.size))
        }
    }
    func write(_ s: String, _ x: F, _ y: F, _ size: F, _ maxWidth: F,
               _ ink: Int, kind: String = "bold", track: F = -0.023, left: Bool = false) {
        let font: NSFont
        switch kind {
        case "italic":
            font = NSFont(name: "Georgia-Italic", size: size)!
        case "body":
            font = NSFont.systemFont(ofSize: size, weight: .medium)
        case "mono":
            font = NSFont.monospacedSystemFont(ofSize: size, weight: .semibold)
        default:
            font = NSFont.systemFont(ofSize: size, weight: .bold)
        }
        let string = NSAttributedString(string: s, attributes: [
            .font: font, .foregroundColor: NSColor(cgColor: color(ink))!, .kern: size * track
        ])
        let line = CTLineCreateWithAttributedString(string)
        let box = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
        let scale = min(maxWidth / box.width, 1)
        local {
            c.translateBy(x: x, y: y)
            c.scaleBy(x: scale, y: -scale)
            c.textMatrix = .identity
            c.textPosition = Point(x: -(left ? box.minX : box.midX), y: 0)
            CTLineDraw(line, c)
        }
    }
    func finish(_ path: String, proofWidth: Int? = nil) {
        let bitmap = c.makeImage()!
        output(bitmap, path)
        if let width = proofWidth {
            let preview = Canvas(width, Int(F(width) * h / w))
            preview.picture(bitmap, Rect(x: 0, y: 0, width: preview.w, height: preview.h))
            let prefix = path.hasPrefix("ShowcaseMedium/") ? "medium-" : ""
            output(preview.c.makeImage()!, "Proofs/" + prefix + path.split(separator: "/").last!)
        }
    }
    func phone(_ key: String, _ x: F, _ y: F, _ width: F, tilt: F = 0, medium: Bool = false) {
        local {
            let capture = source(key, medium: medium)
            let halfHeight = 660 * F(capture.height) / F(capture.width)
            let s = width / 1320
            c.translateBy(x: x, y: y + halfHeight * s)
            c.rotate(by: tilt * .pi / 180)
            c.scaleBy(x: s, y: s)
            let face = Rect(x: -660, y: -halfHeight, width: 1320, height: 2 * halfHeight)
            let outer = rounded(face.insetBy(dx: -42, dy: -42), 228)
            local {
                c.setShadow(offset: CGSize(width: 0, height: -44 * s), blur: 100 * s, color: color(0x092026, 0.43))
                c.addPath(outer)
                c.setFillColor(color(0x14191b)); c.fillPath()
            }
            local {
                c.addPath(outer); c.clip()
                linear([0x292f2f,0xafb6b4,0x727575,0x282e2d,0xfaf8ed,0x555656,0x9aaba7,0x484948,0x20221f],
                       Point(x: -690, y: -1400), Point(x: 430, y: 1470))
            }
            c.addPath(rounded(face.insetBy(dx: -33, dy: -33), 219))
            c.setFillColor(color(0x070808)); c.fillPath()
            c.addPath(outer); c.setStrokeColor(color(0x121916, 0.62)); c.setLineWidth(2.7); c.strokePath()
            picture(capture, face, 186)
            c.translateBy(x: 0, y: -halfHeight)
            let islandScale = 1320 / F(capture.width)
            c.scaleBy(x: islandScale, y: islandScale)
            c.translateBy(x: 0, y: 1434)
            c.addPath(rounded(Rect(x: -187, y: -1400, width: 374, height: 109), 55))
            c.setFillColor(color(0)); c.fillPath()
            disc(133, -1346, 21, 0x0b0b0c)
            disc(133, -1346, 14, 0x101424)
            disc(129, -1352, 5, 0x262c3e)
        }
    }
    func orbit(_ x: F, _ y: F, _ rx: F, _ ry: F, _ angle: F, _ colorCode: Int, _ weight: F = 2, _ a: F = 0.32, dot: F? = nil) {
        local {
            c.translateBy(x: x, y: y)
            c.rotate(by: angle * .pi / 180)
            let bounds = Rect(x: -rx, y: -ry, width: 2*rx, height: 2*ry)
            c.setStrokeColor(color(colorCode, a)); c.setLineWidth(weight)
            c.strokeEllipse(in: bounds)
            if let p = dot {
                let u = rx * cos(p), v = ry * sin(p)
                glow(u, v, 82, peach, 0.29)
                disc(u, v, 17, peach)
                disc(u - 3, v - 5, 5.6, 0xffffda, 0.65)
            }
        }
    }

    func sky(_ col: Int, density: Int, opacity: F, seed: UInt64) {
        var state = seed
        func rand() -> F {
            state = state &* 6364136223846793005 &+ 1
            return F((state >> 31) % 10000) / 10000
        }
        for _ in 0..<density {
            let x = rand()*w, y = rand()*h, r = rand()
            disc(x, y, r*r*2.5 + 0.5, col, opacity*(rand()+0.25))
        }
    }

    func flare(_ x: F, _ y: F, _ size: F, _ col: Int) {
        local {
            c.translateBy(x: x, y: y)
            c.scaleBy(x: size, y: size)
            c.move(to: Point(x: 0, y: -1.3))
            c.addCurve(to: Point(x: 1, y: 0), control1: Point(x: 0.1, y: -0.20), control2: Point(x: 0.1, y: -0.1))
            c.addCurve(to: Point(x: 0, y: 1.3), control1: Point(x: 0.1, y: 0.1), control2: Point(x: 0.1, y: 0.20))
            c.addCurve(to: Point(x: -1, y: 0), control1: Point(x: -0.1, y: 0.20), control2: Point(x: -0.1, y: 0.1))
            c.addCurve(to: Point(x: 0, y: -1.3), control1: Point(x: -0.1, y: -0.1), control2: Point(x: -0.1, y: -0.20))
            c.closePath(); c.setFillColor(color(col)); c.fillPath()
        }
    }
    // Each plate contains an actual Even Hub simulator frame over an
    // illustrative setting. Keep the label outside the display content.
    func throughG2(_ key: String, top: F) {
        let plate = image("Docs/Images/g2-" + key + ".png")
        let r = Rect(x: 45, y: top, width: 1230, height: 615)
        let edge = rounded(r, 85)
        local {
            c.setShadow(offset: CGSize(width: 0, height: -14), blur: 48, color: color(0x08222b, 0.34))
            c.addPath(edge); c.setFillColor(color(pine)); c.fillPath()
        }
        picture(plate, r, 85)
        c.addPath(edge); c.setStrokeColor(color(0xffffff, 0.48)); c.setLineWidth(3); c.strokePath()
        let label = Rect(x: 408, y: top + 27, width: 504, height: 69)
        c.addPath(rounded(label, 35)); c.setFillColor(color(0x071719, 0.85)); c.fillPath()
        c.addPath(rounded(label, 35)); c.setStrokeColor(color(paper, 0.34)); c.setLineWidth(2); c.strokePath()
        write("G2 SIMULATOR", 714, top + 75, 37, 350, paper, kind: "mono", track: 0.074)
        local {
            c.translateBy(x: 488, y: top + 64)
            c.setStrokeColor(color(dew)); c.setLineWidth(4.5); c.setLineCap(.round)
            for side in [-1.0, 1.0] {
                let lens = Rect(x: side * 21 - 15, y: -9, width: 30, height: 21)
                c.addPath(rounded(lens, 10)); c.strokePath()
                c.move(to: Point(x: side * 36, y: -3)); c.addLine(to: Point(x: side * 28, y: -18)); c.strokePath()
            }
            c.move(to: Point(x: -6, y: -3)); c.addQuadCurve(to: Point(x: 6, y: -3), control: Point(x: 0,y: -9))
            c.strokePath()
        }
    }
    func field(_ key: String) {
        let night = ["glasses", "ask", "home", "stage", "meeting"].contains(key)
        let ink = night ? dew : pine
        let canvas: [Int]
        let light: Int
        switch key {
        case "home", "glasses":
            canvas = [0x06191e,0x123b3a,0x15675a,0x081721]
            light = 0x6ef8b6
        case "library", "mail":
            canvas = [0xfff4e7,0xffd3bf,0xf6906d,0x425a91]
            light = 0xffffbb
        case "ask", "stage":
            canvas = [0x081d37,0x283d79,0x6468a7,0xe9957a]
            light = 0x879cfd
        case "scout", "studio":
            canvas = [0xf0ffcf,0xb7f598,0x84e1b1,0x438e7d]
            light = 0xf6ffb2
        case "focus":
            canvas = [0xfff8ed,0xffe3ac,0xf3906f,0x984220]
            light = 0xfffbdf
        default:
            canvas = [0x0b2028,0x113754,0x3b72a1,0x9fbde7]
            light = 0x9fe9ff
        }
        linear(canvas, .zero, Point(x: w * 0.3, y: h))
        glow(w * 0.13, h * 0.35, w * 0.68, light, night ? 0.4 : 0.64)
        glow(w * 0.87, h * 0.78, w * 0.68, key == "glasses" ? dew : light, 0.68)
        if night {
            sky(0xebfff9, density: 540, opacity: 0.50, seed: UInt64(key.count))
        }
        for i in 0...10 {
            let step = F(i)
            let dir: F = key == "library" || key == "ask" || key == "scan" ? -1 : 1
            let line = night ? ink : 0xffffff
            orbit(w/2, h*0.6, w*(1.18 - step * 0.04), w*(0.39+step*0.018), dir * (step*5-32),
                  line, 2.4, (night ? 0.12 : 0.38) + (i % 3 == 1 ? 0.17 : 0))
        }
        if night && h > w {
            flare(92, 620, 24, 0xe8ffe4)
            flare(1220, 475, 14, 0xe8ffe4)
            disc(1233, 690, 23, key == "ask" ? 0xfcdca2 : peach)
            glow(1233, 690, 99, peach, 0.52)
            flare(82, 2273, 18, 0xe8ffe4)
        }
    }
}

struct Story {
    let key: String
    let headline, phrase, detail: String
    let ink, accent: Int
    let tilt: F
    init(_ key: String, _ headline: String, _ phrase: String, _ detail: String, _ ink: Int, _ accent: Int, _ tilt: F = 0) {
        self.key = key; self.headline = headline; self.phrase = phrase; self.detail = detail
        self.ink = ink; self.accent = accent; self.tilt = tilt
    }
    func render(_ index: Int, medium: Bool = false) {
        let art = medium ? Canvas(1206, 2622, designWidth: 1320) : Canvas(1320, 2868)
        art.field(key)
        let paired = ["home", "mail", "focus", "stage", "library"].contains(key)
        art.write(headline, 660, paired ? 225 : 254, 163, 1130, ink)
        art.write(phrase, 655, paired ? 406 : 440, 181, 1140, accent, kind: "italic", track: -0.034)
        art.write(detail, 660, paired ? 526 : 572, 50, 1094, ink, kind: "body", track: -0.012)
        if paired { art.throughG2(key, top: 602) }
        let companion = ["scout": "desk", "library": "practice", "meeting": "notes", "focus": "steps",
                         "ask": "second"][key]
        if let companion {
            art.phone(key, paired ? 344 : 403, paired ? 1320 : 773, paired ? 588 : 665, tilt: paired ? -1.5 : -2, medium: medium)
            art.phone(companion, paired ? 976 : 926, paired ? 1478 : 1328, paired ? 588 : 640, tilt: paired ? 1.5 : 2, medium: medium)
        } else {
            art.phone(key, 660, paired ? 1333 : 726, paired ? 946 : 1070, tilt: tilt, medium: medium)
        }
        let target = medium ? "ShowcaseMedium" : "Showcase"
        art.finish("\(target)/\(String(format: "%02d", index+1))-\(key)", proofWidth: 384)
    }
}

let series = [
    Story("home", "OpenClaw on", "your G2.", "Build a dashboard for your day.", paper, dew),
    Story("studio", "Make it", "yours.", "Customize 36 tools and create your own.", pine, 0x0b584b, -2),
    Story("glasses", "Look up.", "Stay in touch.", "Open ClawLens from the G2 menu.", paper, dew),
    Story("ask", "Get a second", "opinion.", "Ask OpenClaw or a second assistant.", paper, 0xffcfac),
    Story("mail", "Catch up", "in a glance.", "Browse mail and news from your sources.", pine, 0x934324, 2),
    Story("meeting", "Walk in", "ready.", "Get a brief and capture decisions.", paper, 0xb3e9ff),
    Story("focus", "One thing", "at a time.", "Set a timer. Check off the next step.", pine, 0x984825),
    Story("stage", "Find your", "rhythm.", "Practice a pitch or pace a full script.", paper, 0xffcfac),
    Story("scout", "Step away", "from the desk.", "Log field notes and check on remote work.", pine, 0x0b584b),
    Story("library", "Read and", "learn.", "Scan pages, open EPUBs or flip flashcards.", pine, 0x934324)
]
let hasMedium = FileManager.default.fileExists(atPath: folder + "/Medium/home.png")
for (index, story) in series.enumerated() {
    autoreleasepool { story.render(index) }
    if hasMedium { autoreleasepool { story.render(index, medium: true) } }
}

let social = Canvas(1280, 640)
// Tools/Artwork.swift draws the landscape and the glasses. Run it first.
social.picture(image(folder + "/Brand/social.png"), Rect(x: 0, y: 0, width: 1280, height: 640))
social.glow(150, 300, 660, 0x03151d, 0.90)
social.glow(330, 640, 560, 0x03151d, 0.88)
social.local {
    social.c.translateBy(x: 920, y: 285)
    social.c.scaleBy(x: 1.15 / 3, y: 1.15 / 3)
    social.c.translateBy(x: 0, y: -13)
    social.c.rotate(by: -6.5 * .pi / 180)
    let green = 0x5cff7d
    for left: F in [-578, 158] {
        social.c.setShadow(offset: .zero, blur: 14, color: color(green, 0.75))
        social.disc(left + 17, -50, 17, green)
        social.write("MY DAY", left + 54, -27, 66, 330, green, kind: "mono", track: 0.02, left: true)
        social.c.setFillColor(color(green, 0.45))
        social.c.fill(Rect(x: left, y: 8, width: 420, height: 5))
        social.c.setFillColor(color(green))
        social.c.fill(Rect(x: left, y: 5, width: 130, height: 11))
        social.write("Day brief", left, 88, 66, 420, green, kind: "mono", track: -0.01, left: true)
    }
}
social.picture(image(iconPath), Rect(x: 72, y: 84, width: 112, height: 112), 26)
social.write("ClawLens", 72, 322, 124, 540, paper, left: true)
social.write("OpenClaw on your G2.", 73, 398, 54, 520, dew, kind: "italic", track: -0.03, left: true)
social.picture(image("ClawLens/Assets.xcassets/ClawLight.imageset/OpenClawLight.png"),
               Rect(x: 62, y: 503, width: 324, height: 324 * 234 / 1024))
social.c.setFillColor(color(paper, 0.42))
social.c.fill(Rect(x: 412, y: 514, width: 2, height: 52))
social.write("Even Realities G2", 440, 552, 35, 330, paper, left: true)
social.finish("Media/clawlens", proofWidth: 640)
for key in ["home", "studio", "library", "reader", "ask", "second", "glasses", "stage", "practice", "focus", "desk", "meeting", "tools", "mail", "scout"] {
    let preview = Canvas(440, 956)
    preview.picture(source(key), Rect(x: 0, y: 0, width: 440, height: 956))
    preview.finish("Media/" + key)
}
