import SwiftUI

extension Color {
    init(hex: UInt) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255, opacity: 1)
    }
    static func adaptive(_ day: UInt, _ night: UInt) -> Color {
        Color(uiColor: UIColor { traits in UIColor(Color(hex: traits.userInterfaceStyle == .dark ? night : day)) })
    }
    static let canvas = adaptive(0xf5f6f2, 0x091416)
    static let card = adaptive(0xffffff, 0x132427)
    static let ink = adaptive(0x102124, 0xf3f6ed)
    static let quiet = adaptive(0x43565a, 0xb5c3c6)
    static let pine = Color(hex: 0x102124)
    static let accentInk = adaptive(0x17644f, 0xb7f896)
    static let dew = Color(hex: 0xbaff9b)
    static let glow = Color(hex: 0x59efbe)
    static let apricot = Color(hex: 0xff8157)
    static let line = adaptive(0xdde5df, 0x304346)
}

struct Mark: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 100, y: size.height / 100)
            let glow = GraphicsContext.Shading.linearGradient(Gradient(colors: [Color(hex: 0xedffc6), .dew, .glow]),
                                                                startPoint: .zero, endPoint: CGPoint(x: 74, y: 95))
            for (r, w, a) in [(38.0, 13.0, 38.0), (17.0, 8.0, 50.0)] {
                var stroke = Path()
                stroke.addArc(center: CGPoint(x: 50, y: 50), radius: r, startAngle: .degrees(a),
                              endAngle: .degrees(360 - a), clockwise: false)
                context.stroke(stroke, with: glow, style: StrokeStyle(lineWidth: w, lineCap: .round))
            }
            context.fill(Path(ellipseIn: CGRect(x: 70, y: 40, width: 20, height: 20)), with: .color(.apricot))
        }.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
}

private enum ShortPage: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var shortPage: Bool {
        get { self[ShortPage.self] }
        set { self[ShortPage.self] = newValue }
    }
}

struct AppHeader: View {
    @Environment(\.shortPage) private var short
    @Environment(\.dynamicTypeSize) private var size
    let title: String
    @State private var settings = false
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if !size.isAccessibilitySize {
                Mark().frame(width: 30, height: 30).padding(5).background(Color.pine, in: RoundedRectangle(cornerRadius: 13))
            }
            Text(title).font(.system(.largeTitle, design: .rounded, weight: .bold)).tracking(-1.2)
                .lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
            Spacer()
            Button { settings = true } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 18, weight: .medium))
                    .frame(width: 46, height: 46).background(Color.card, in: Circle())
            }.accessibilityLabel("Settings")
        }.foregroundStyle(Color.ink).padding(.vertical, short ? 5 : 9)
            .sheet(isPresented: $settings) { Preferences() }
    }
}

struct Kicker: View {
    let title: String
    @ScaledMetric(relativeTo: .body) private var points: CGFloat = 11
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title.uppercased()).font(.system(size: points, weight: .bold, design: .monospaced)).tracking(1.5)
    }
}

struct AdaptiveLabel: LabelStyle {
    @Environment(\.dynamicTypeSize) private var size
    func makeBody(configuration: Configuration) -> some View {
        if size.isAccessibilitySize { configuration.title }
        else { Label(configuration).labelStyle(.automatic) }
    }
}

struct ActionStyle: ButtonStyle {
    @Environment(\.dynamicTypeSize) private var size
    var lit = false
    var subtle = false
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: size.isAccessibilitySize ? 24 : 100, style: .circular)
        configuration.label
            .labelStyle(AdaptiveLabel())
            .font(.system(.headline, design: .rounded, weight: .semibold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(lit ? Color.pine : subtle ? Color.ink : Color.canvas)
            .padding(.horizontal, 18).padding(.vertical, 15)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(lit ? Color.dew : subtle ? Color.card : Color.ink, in: shape)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.84 : 1)
            .contentShape(shape)
    }
}

struct RowLink: View {
    @Environment(\.dynamicTypeSize) private var size
    let title: String
    let detail: String
    let symbol: String
    var tone: Color = .dew
    var tail = "chevron.right"
    var body: some View {
        HStack(spacing: 14) {
            if !size.isAccessibilitySize {
                Image(systemName: symbol).font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Color.pine).frame(width: 48, height: 48)
                    .background(tone, in: RoundedRectangle(cornerRadius: 16))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline).foregroundStyle(Color.ink)
                Text(detail).font(.subheadline).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if !tail.isEmpty {
                Image(systemName: tail).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.quiet)
                    .accessibilityHidden(true)
            }
        }.multilineTextAlignment(.leading)
            .padding(16).background(Color.card, in: RoundedRectangle(cornerRadius: 24))
            .contentShape(Rectangle())
    }
}

struct Footnote: View {
    let text: String
    var symbol = "lock"
    init(_ text: String, symbol: String = "lock") { self.text = text; self.symbol = symbol }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }.font(.footnote).foregroundStyle(Color.quiet)
    }
}

struct Page<Body: View>: View {
    @Environment(\.shortPage) private var short
    let heading: String
    @ViewBuilder let bodyContent: () -> Body
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: short ? 16 : 20) {
                AppHeader(title: heading)
                bodyContent()
            }.padding(.horizontal, 20).padding(.vertical, short ? 8 : 12).padding(.bottom, 24)
        }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            .background(Color.canvas.ignoresSafeArea())
    }
}

extension View {
    func problem(_ message: Binding<String?>, title: String = "ClawLens") -> some View {
        alert(title, isPresented: .init(get: { message.wrappedValue != nil }, set: {
            if !$0 { message.wrappedValue = nil }
        })) {
            Button("OK") { message.wrappedValue = nil }
        } message: { Text(message.wrappedValue ?? "") }
    }
    func roundCard(_ radius: CGFloat = 24) -> some View {
        padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: radius))
    }
}

struct Steps: View {
    @ScaledMetric(relativeTo: .subheadline) private var diameter = 28.0
    let items: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(items.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(index + 1)").font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(Color.pine).frame(width: diameter, height: diameter)
                        .background(Color.dew, in: Circle())
                    Text(items[index]).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                }.accessibilityElement(children: .combine)
            }
        }
    }
}
