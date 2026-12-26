import SwiftUI

/// A night landscape drawn at display resolution. Fixed sampling keeps the cover still while scrolling.
struct Nightfall: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 400, y: size.height / 300)
            let frame = Path(CGRect(x: 0, y: 0, width: 400, height: 300))
            func shade(_ colors: [UInt], _ a: CGFloat, _ b: CGFloat) -> GraphicsContext.Shading {
                .linearGradient(Gradient(colors: colors.map { Color(hex: $0) }),
                                startPoint: CGPoint(x: 100, y: a), endPoint: CGPoint(x: 100, y: b))
            }
            context.fill(frame, with: shade([0x082048,0x3053a5,0x7d92d2,0xeebab5,0xffac86], -3, 167))
            let sun = CGPoint(x: 275, y: 114)
            context.fill(frame, with: .radialGradient(.init(colors: [.apricot.opacity(0.9), .clear]),
                                                       center: sun, startRadius: 24, endRadius: 158))
            var seed: UInt64 = 1459
            func number() -> CGFloat {
                seed = seed &* 6364136223846793005 &+ 1
                return CGFloat((seed >> 33) % 10000) / 10000
            }
            let aspect = (size.height / 300) / max(0.001, size.width / 400)
            func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: x-r*aspect, y: y-r, width: 2*r*aspect, height: 2*r))
            }
            for _ in 0..<110 {
                let x = number()*400, y = number()*97
                context.fill(circle(x, y, number()*0.97 + 0.22), with: .color(.white.opacity(0.81 - y/125)))
            }
            var orbit = Path()
            orbit.addArc(center: sun, radius: 94, startAngle: .degrees(180), endAngle: .degrees(355), clockwise: false)
            context.stroke(orbit, with: .color(.white.opacity(0.38)), style: StrokeStyle(lineWidth: 0.6, dash: [3,5]))
            context.fill(circle(209, 47, 2.6), with: .color(.white))
            context.fill(circle(sun.x, sun.y, 37), with: shade([0xfff6c6,0xffbc6d,0xff744c], 78, 151))
            for index in 0...6 {
                let y = CGFloat(116+index*5)
                let span = aspect * sqrt(max(0, 37*37 - pow(y-sun.y,2)))
                context.fill(Path(CGRect(x: sun.x-span, y: y, width: 2*span, height: CGFloat(index+1)*0.35)),
                             with: .color(Color(hex: 0xe78e8a)))
            }
            func ridge(_ values: [CGFloat], _ color: UInt, noise: CGFloat = 3, trees: Bool = false) {
                var shape = Path()
                shape.move(to: CGPoint(x: 0, y: 300))
                for x in 0...400 {
                    let t = CGFloat(x) / 400 * CGFloat(values.count-1)
                    let idx = min(Int(t), values.count-2)
                    let depth = (values[idx+1]-values[idx])*(t-CGFloat(idx))
                    let y = values[idx] + depth - number()*noise
                    shape.addLine(to: CGPoint(x: CGFloat(x), y: y))
                    if trees, x % 3 == 0 {
                        let ht = number() * 19 + 4
                        shape.addLine(to: CGPoint(x: CGFloat(x+2), y: y-ht))
                        shape.addLine(to: CGPoint(x: CGFloat(x+4), y: y))
                    }
                }
                shape.addLine(to: CGPoint(x: 400, y: 300))
                shape.closeSubpath()
                context.fill(shape, with: .color(Color(hex: color)))
            }
            ridge([98,117,101,116,132,121,136,146,142,138,121,137,114], 0x797bb8)
            ridge([98,86,107,112,131,138,141,160,151,149,137,125,110], 0x395595)
            ridge([101,115,119,130,137,142,155,162,161,152,141,138,128,108], 0x1d3a6e)
            context.fill(Path(CGRect(x: 0, y: 163, width: 400, height: 137)), with: shade([0xec9a8a,0x46679b,0x163251,0x0c192a],163,236))
            for _ in 0..<360 {
                let y = number()*66 + 163
                let x = number()*400
                let color: Color = abs(x-275) < (number()*85+4) ? Color(hex: 0xffd29c) : Color(hex: 0x162e64)
                context.fill(Path(CGRect(x: x, y: y, width: number()*24+2, height: number()+0.25)), with: .color(color.opacity(0.52)))
            }
            ridge([108,119,148,157,167,178,222,238,208,189,173,154,142], 0x0f2950, noise: 1)
            ridge([138,148,163,190,232,271,274,256,219,185,159], 0x0d2136, trees: true)
            context.fill(frame, with: .linearGradient(.init(colors: [.clear, Color(hex: 0x071729).opacity(0.98)]),
                                                       startPoint: CGPoint(x: 180, y: 162), endPoint: CGPoint(x: 180, y: 300)))
        }.accessibilityHidden(true)
    }
}

/// Two gently angled rims, a keyhole bridge and glints of reflected light.
struct Optics: View {
    var body: some View {
        Canvas { context, size in
            let s = min(size.width/368, size.height/172)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: s, y: s)
            context.rotate(by: .degrees(-8))
            let ink = Color(hex: 0x132629)
            func line(_ a: CGPoint, _ b: CGPoint, _ color: Color, _ width: CGFloat) {
                var path = Path()
                path.move(to: a); path.addLine(to: b)
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            for j: CGFloat in [-1,1] {
                line(CGPoint(x: j*148, y: -8), CGPoint(x: j*72, y: -59), ink, 11)
                line(CGPoint(x: j*119, y: -28), CGPoint(x: j*74, y: -58), Color(hex: 0x476666), 2)
                line(CGPoint(x: j*73, y: -59), CGPoint(x: j*34, y: -46), ink, 9)
                var lens = Path()
                lens.move(to: CGPoint(x: j*17, y: -7))
                lens.addCurve(to: CGPoint(x: j*138, y: -13), control1: CGPoint(x: j*19, y: -34),
                              control2: CGPoint(x: j*133, y: -38))
                lens.addCurve(to: CGPoint(x: j*97, y: 65), control1: CGPoint(x: j*142, y: 8),
                              control2: CGPoint(x: j*136, y: 60))
                lens.addCurve(to: CGPoint(x: j*17, y: -7), control1: CGPoint(x: j*37, y: 75),
                              control2: CGPoint(x: j*17, y: 36))
                context.fill(lens, with: .linearGradient(.init(colors: [Color(hex: 0x9edec3), Color(hex: 0xe8ffdf), .white.opacity(0.24)]),
                                                            startPoint: .init(x: 0, y: -26), endPoint: .init(x: 4, y: 67)))
                context.stroke(lens, with: .color(ink), style: StrokeStyle(lineWidth: 8, lineJoin: .round))
                context.drawLayer { layer in
                    layer.clip(to: lens)
                    for (x, w) in [(72.0, 18.0), (90.0, 6.0)] {
                        var path = Path()
                        path.move(to: .init(x: x*j, y: -20))
                        path.addLine(to: .init(x: x*j-37, y: 72))
                        layer.stroke(path, with: .color(.white.opacity(0.35)), lineWidth: w)
                    }
                }
                line(CGPoint(x: j*134, y: -13), CGPoint(x: j*149, y: -12), ink, 13)
                line(CGPoint(x: j*139, y: -13), CGPoint(x: j*143, y: -13), .dew, 2)
                line(CGPoint(x: j*19, y: 11), CGPoint(x: j*11, y: 29), ink.opacity(0.65), 5)
            }
            var bridge = Path()
            bridge.move(to: .init(x: -17, y: -3))
            bridge.addQuadCurve(to: .init(x: 17, y: -3), control: .init(x: 0, y: -21))
            context.stroke(bridge, with: .color(ink), lineWidth: 8)
        }.accessibilityHidden(true)
    }
}
