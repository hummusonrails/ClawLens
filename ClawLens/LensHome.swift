import SwiftUI

extension Shade {
    var color: Color {
        switch self {
        case .lime: .dew
        case .melon: Color(hex: 0xffb697)
        case .sky: Color(hex: 0xbad9ff)
        case .lilac: Color(hex: 0xd1c4fc)
        case .butter: Color(hex: 0xffe99b)
        case .sea: Color(hex: 0x90e8cf)
        case .rose: Color(hex: 0xffc6d9)
        case .pearl: Color(hex: 0xe8ebe2)
        }
    }
}

struct ToolGlyph: View {
    let symbol: String
    let tone: Shade
    var side: CGFloat = 48
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.46, weight: .medium))
            .frame(width: side, height: side).foregroundStyle(Color.pine)
            .background(tone.color, in: RoundedRectangle(cornerRadius: side * 0.34))
            .accessibilityHidden(true)
    }
}

struct Skyline: View {
    let style: Backdrop
    var body: some View {
        ZStack {
            switch style {
            case .summit:
                Nightfall()
            case .plain:
                Color.pine
            case .ocean, .dusk:
                let tide = style == .ocean
                LinearGradient(colors: tide ? [Color(hex: 0x0d3548), Color(hex: 0x3ca595), Color(hex: 0xd1e9ad)]
                                            : [Color(hex: 0x21193e), Color(hex: 0x795fad), Color(hex: 0xffad88)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Canvas { context, size in
                    let c = CGPoint(x: size.width * 0.74, y: size.height * 0.38)
                    let radius = min(size.width * 0.12, size.height * 0.26)
                    if !tide {
                        for index in 1...4 {
                            let r = radius * (1 + Double(index) * 0.65)
                            context.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r*2, height: r*2)),
                                           with: .color(.white.opacity(0.24)), style: StrokeStyle(dash: [1, 5]))
                        }
                    }
                    let body = Path(ellipseIn: CGRect(x: c.x-radius, y: c.y-radius, width: radius*2, height: radius*2))
                    context.fill(body, with: .linearGradient(Gradient(colors: [.white, tide ? .dew : .apricot]),
                                                              startPoint: CGPoint(x: c.x, y: c.y-radius),
                                                              endPoint: CGPoint(x: c.x, y: c.y+radius)))
                    for index in 0..<6 {
                        let n = Double(index)
                        var line = Path()
                        for x in stride(from: 0.0, through: size.width + 5, by: 4) {
                            let y = 0.49 + n * 0.075 + sin(n * 2 + 9 * x / size.width) * 0.065
                            let p = CGPoint(x: x, y: y * size.height)
                            if x == 0 { line.move(to: p) } else { line.addLine(to: p) }
                        }
                        line.addLine(to: CGPoint(x: size.width + 5, y: size.height))
                        line.addLine(to: CGPoint(x: 0, y: size.height))
                        line.closeSubpath()
                        context.fill(line, with: .color(Color(hex: tide ? 0x0e3446 : 0x231737).opacity(0.24+n*0.11)))
                    }
                }
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.16), location: 0),
                                   .init(color: .clear, location: 0.34),
                                   .init(color: .black.opacity(0.48), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }.accessibilityHidden(true)
    }
}

struct LensHome: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.shortPage) private var short
    @Environment(\.dynamicTypeSize) private var type
    @State private var editing: LensBoard?
    @State private var editingTool: LensTile?
    @State private var adding = false
    @State private var newBoard = false
    private var board: LensBoard { library.board }
    private var highlight: LensTile? {
        guard board.showBanner, let id = board.hero else { return nil }
        return library.workspace.tile(id)
    }
    var body: some View {
        @Bindable var library = library
        NavigationStack(path: $library.path) {
            Page(heading: "ClawLens") {
                let switching = type.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 8))
                switching {
                    Menu {
                        ForEach(library.workspace.boards) { b in
                            Button {
                                library.selectBoard(b.id)
                            } label: { Label(b.title, systemImage: b.id == board.id ? "checkmark" : b.icon) }
                        }
                        Divider()
                        Button("New board", systemImage: "plus") { newBoard = true }
                    } label: {
                        HStack(spacing: 8) {
                            if !type.isAccessibilitySize { Image(systemName: board.icon) }
                            Text(board.title).font(.system(.title2, design: .rounded, weight: .semibold))
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            Image(systemName: "chevron.down").font(.footnote.bold())
                        }.foregroundStyle(Color.ink).frame(minHeight: 44)
                    }.accessibilityHint("Choose another board")
                    if !type.isAccessibilitySize { Spacer() }
                    Button("Edit", systemImage: "square.and.pencil") { editing = board }
                        .font(.subheadline.bold()).frame(minHeight: 44)
                }.padding(.vertical, type.isAccessibilitySize ? 0 : -7)
                if let featured = highlight {
                    Button { library.open(featured) } label: {
                        FeaturedTool(tile: featured, style: board.backdrop)
                    }.buttonStyle(.plain)
                        .contextMenu { menu(for: featured) }
                        .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { value in
                            let delta = value.translation
                            if abs(delta.width) > abs(delta.height) * 1.5 { step(delta.width < 0 ? 1 : -1) }
                        })
                        .accessibilityAction(named: "Next board") { step(1) }
                        .accessibilityAction(named: "Previous board") { step(-1) }
                }
                let visible = library.workspace.visible(on: board).filter { $0.id != highlight?.id }
                let count = type.isAccessibilitySize || board.layout == .rows ? 1 : (board.layout == .compact ? 3 : 2)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: count), spacing: 12) {
                    ForEach(visible) { tile in
                        Button { library.open(tile) } label: {
                            if count == 1 {
                                RowLink(title: tile.title, detail: board.showLabels && tile.showHints ? tile.hint : "",
                                        symbol: tile.icon, tone: tile.shade.color)
                            } else {
                                TileFace(tile: tile, compact: count == 3, labels: board.showLabels && tile.showHints)
                            }
                        }.buttonStyle(.plain).contextMenu { menu(for: tile) }
                    }
                }
                Button("Add tools", systemImage: "plus.circle") { adding = true }
                    .buttonStyle(ActionStyle(subtle: true))
                Footnote("Hold a tool to customize it. Swipe the featured card to switch boards.", symbol: "hand.tap")
            }
            .navigationDestination(for: Destination.self) { route in
                switch route {
                case .books: Bookshelf().navigationBarTitleDisplayMode(.inline)
                case .tool(let id): ToolDetail(id: id)
                }
            }
            .sheet(item: $editing) { BoardEditor(board: $0) }
            .sheet(item: $editingTool) { ToolEditor(tile: $0) }
            .sheet(isPresented: $adding) { PinTools() }
            .sheet(isPresented: $newBoard) { NewBoard() }
        }
    }

    @ViewBuilder private func menu(for tile: LensTile) -> some View {
        Button("Customize tool", systemImage: "slider.horizontal.3") { editingTool = tile }
        Button("Feature on top", systemImage: "star") {
            var copy = board
            copy.featured = tile.id
            copy.showBanner = true
            library.apply { $0.replace(copy) }
        }
        Button("Hide on this board", systemImage: "eye.slash") {
            var copy = board
            copy.hidden.insert(tile.id)
            library.apply { $0.replace(copy) }
        }
    }
    private func step(_ direction: Int) {
        let pages = library.workspace.boards
        guard let i = pages.firstIndex(where: { $0.id == board.id }) else { return }
        library.selectBoard(pages[(i + direction + pages.count) % pages.count].id)
    }
}

struct FeaturedTool: View {
    let tile: LensTile
    let style: Backdrop
    @Environment(\.shortPage) private var short
    @Environment(\.dynamicTypeSize) private var font
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: tile.icon).font(.subheadline)
                Kicker(tile.isAgentFirst && tile.kind != .secondOpinion ? "OpenClaw" : tile.group.rawValue)
            }.padding(.horizontal, 13).padding(.vertical, 9)
                .background(.black.opacity(0.5), in: Capsule())
            Spacer(minLength: 28)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(tile.title).font(.system(.largeTitle, design: .rounded, weight: .bold)).tracking(-0.8)
                        .fixedSize(horizontal: false, vertical: true)
                    if tile.showHints && !tile.hint.isEmpty {
                        Text(tile.hint).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                if !font.isAccessibilitySize {
                    Image(systemName: "arrow.up.right").font(.title3.bold()).frame(width: 48, height: 48)
                        .foregroundStyle(Color.pine).background(Color.dew, in: Circle()).accessibilityHidden(true)
                }
            }
        }.foregroundStyle(.white).multilineTextAlignment(.leading)
            .padding(20).frame(maxWidth: .infinity, minHeight: short ? 173 : 198, alignment: .leading)
            .background {
                Skyline(style: style)
                if font.isAccessibilitySize {
                    LinearGradient(colors: [.clear, .black.opacity(0.58), .black.opacity(0.6)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 30))
            .accessibilityElement(children: .combine)
    }
}

private struct TileFace: View {
    let tile: LensTile
    let compact: Bool
    let labels: Bool
    @Environment(\.shortPage) private var short
    var body: some View {
        VStack(alignment: compact ? .center : .leading, spacing: compact ? 9 : 13) {
            HStack {
                ToolGlyph(symbol: tile.icon, tone: tile.shade, side: compact ? 39 : 44)
                if !compact {
                    Spacer()
                    Image(systemName: tile.isAgentFirst ? "waveform" : "arrow.up.right")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.quiet).accessibilityHidden(true)
                }
            }
            VStack(alignment: compact ? .center : .leading, spacing: 3) {
                Text(tile.title).font(.system(compact ? .subheadline : .headline, design: .rounded, weight: .bold))
                    .foregroundStyle(Color.ink).lineLimit(2).minimumScaleFactor(0.82)
                if !compact && labels {
                    if let clock = tile.focus {
                        TimelineView(.periodic(from: .now, by: 1)) { tick in
                            Text(FocusClock.label(clock.remaining(at: tick.date))).monospacedDigit().font(.subheadline.bold())
                        }
                    } else {
                        Text(tile.hint).font(.footnote).foregroundStyle(Color.quiet).lineLimit(2, reservesSpace: true)
                    }
                }
            }
        }.multilineTextAlignment(compact ? .center : .leading)
            .padding(.horizontal, compact ? 6 : 16).padding(.vertical, short ? 13 : 16)
            .frame(maxWidth: .infinity, minHeight: compact ? 108 : labels ? 145 : 110, alignment: compact ? .center : .topLeading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 24))
            .contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}
