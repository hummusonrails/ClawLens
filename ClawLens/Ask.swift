import SwiftUI

struct Ask: View {
    @Environment(\.shortPage) private var short
    @Environment(LibraryStore.self) private var library
    @State private var connect = false
    @State private var sample = false
    @State private var edit: LensTile?
    private let question = "What should I prep before my first call?"
    private let example = try! Reading(title: "Design review", text: """
    Your design review starts at 10. Bring the revised prototype and the two open questions from Friday.

    You have time for one practice run.
    """, source: .sample)
    var body: some View {
        let tile = library.workspace.original(.ask) ?? LensTile(.ask)
        Page(heading: tile.title == ToolKind.ask.template.title ? "Ask" : tile.title) {
            if library.gateway != nil {
                AgentPanel(tile: tile)
            } else {
                hero
                if !sample {
                    Button("Connect OpenClaw", systemImage: "link") { connect = true }
                        .buttonStyle(ActionStyle())
                }
                exampleCard
            }
            ForEach(library.workspace.tiles.filter { $0.kind == .secondOpinion }) { tool in
                Button { library.open(tool) } label: {
                    HStack(spacing: 14) {
                        ToolGlyph(symbol: tool.icon, tone: tool.shade, side: 42)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tool.title).font(.headline).foregroundStyle(Color.ink)
                            Text(tool.companion?.route.rawValue ?? "Set up another assistant").font(.subheadline).foregroundStyle(Color.quiet)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                    }.multilineTextAlignment(.leading).roundCard()
                }.buttonStyle(.plain)
            }
            Footnote("You choose the server. Your library is never attached to a question. Check answers before acting on them.")
            Button("Customize Ask", systemImage: "slider.horizontal.3") { edit = tile }.frame(minHeight: 44)
        }.sheet(isPresented: $connect) { ConnectionForm() }
            .sheet(item: $edit) { ToolEditor(tile: $0) }
            .onChange(of: library.resetID) { _, _ in sample = false }
            #if DEBUG && targetEnvironment(simulator)
            .task {
                if ProcessInfo.processInfo.arguments.contains("-preview-ask"), library.gateway == nil { sample = true }
            }
            #endif
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                OpenClawWordmark(onPine: true, width: 135)
                Spacer()
                Image(systemName: "waveform").foregroundStyle(Color.dew).accessibilityHidden(true)
            }
            if !sample {
                ZStack {
                    ForEach(0..<5) { i in
                        Ellipse().stroke(LinearGradient(colors: [.glow.opacity(0.12), .dew.opacity(0.72), .white.opacity(0.10)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing),
                                         lineWidth: 1)
                            .frame(width: 258-CGFloat(i*20), height: 89)
                            .rotationEffect(.degrees(Double(i-2)*14))
                    }
                    Mark().frame(width: 62, height: 62).padding(10).background(Color.pine, in: Circle())
                }.frame(maxWidth: .infinity, minHeight: 138).accessibilityHidden(true)
            }
            Text("Ask in your own words.").font(.system(.title, design: .rounded, weight: .bold)).tracking(-0.8)
            if !sample {
                Text("Bring a reply into the reader, then send a card to your glasses.")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.8))
            }
        }.padding(short ? 16 : 22).foregroundStyle(.white)
            .background {
                RadialGradient(colors: [Color(hex: 0x275243), Color.pine], center: .top, startRadius: 1, endRadius: 260)
                    .overlay(alignment: .topTrailing) {
                        if sample {
                            ZStack(alignment: .topTrailing) {
                                ForEach(0..<6) { i in
                                    let diameter = 70 + CGFloat(i * 18)
                                    Circle().stroke(Color.dew.opacity(0.15), lineWidth: 1)
                                        .frame(width: diameter, height: diameter)
                                        .offset(x: 20 + CGFloat(i * 9), y: -20 - CGFloat(i * 9))
                                }
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 30)).accessibilityHidden(true)
            }
    }

    private var exampleCard: some View {
        VStack(alignment: .leading, spacing: short ? 10 : 14) {
            HStack {
                Kicker("Offline example").foregroundStyle(Color.accentInk)
                Spacer()
                Image(systemName: "sparkles").foregroundStyle(Color.accentInk).accessibilityHidden(true)
            }
            Text(question).font(.system(.title3, design: .rounded, weight: .bold))
            if sample {
                Divider()
                Text(example.text).font(.system(.body, design: .serif)).lineSpacing(short ? 2 : 4)
                Button("Open in reader", systemImage: "book") { library.read(example) }
                    .buttonStyle(ActionStyle())
                Button { connect = true } label: {
                    Text("Connect OpenClaw").font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
            } else {
                Button { sample = true } label: {
                    Label("See example answer", systemImage: "arrow.down.circle").font(.headline)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
            }
        }.roundCard()
    }

}
