import SwiftUI

struct BoardRemote: View {
    let server: Gateway
    let session: BoardSession
    var takePlace: ((Int) -> Void)?
    @Environment(\.scenePhase) private var phase
    @State private var message: String?
    @State private var copied: String?
    @State private var confirming: Gateway.DisplayAction?
    @State private var confirmedView: BoardState.View?
    @State private var attempt = UUID()

    var body: some View {
        if let state = session.state, let display = state.view {
            VStack(alignment: .leading, spacing: 16) {
                live(display)
                if let warning = session.warning {
                    Footnote(warning, symbol: "exclamationmark.triangle")
                }
                controls(display)
                HStack {
                    Button("Refresh", systemImage: "arrow.clockwise") { refresh() }
                    Spacer()
                    Button("End board", role: .destructive) { confirm(.end, display) }
                }.frame(minHeight: 44).disabled(session.busy)
                if let takePlace {
                    Button("Resume at this card on iPhone", systemImage: "bookmark") { takePlace(display.at) }
                        .disabled(!["text", "cues"].contains(display.kind) || session.busy || session.warning != nil)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Kicker("Private display").foregroundStyle(Color.accentInk)
                    link(audience: false, connected: state.connected, code: state.displayCode, display: display)
                    if state.audience {
                        Divider()
                        Kicker("Slide titles only").foregroundStyle(Color.accentInk)
                        link(audience: true, connected: state.presenting, code: state.audienceCode, display: display)
                    }
                    Footnote("Codes work once for up to five minutes. Share the private code only with your own display. New codes disconnect the corresponding screen.")
                    if let copied { Text(copied).font(.footnote.bold()) }
                }.roundCard()
                if state.voice {
                    Footnote("In Even AI, say “open board”, “next tool”, “open”, “next”, “tap” or “leave board”. Ending the board also closes voice access to these cards.", symbol: "waveform")
                }
                NavigationLink("How to connect a display") { BoardGuide() }.frame(minHeight: 44)
            }
            .task(id: attempt) { if phase == .active { await session.monitor(server) } }
            .onChange(of: phase) { _, _ in attempt = UUID() }
            .confirmationDialog(confirming == .end ? "End this board and disconnect its screens?" : "Disconnect this screen and issue a new code?",
                                isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                                titleVisibility: .visible) {
                if let action = confirming, let saved = confirmedView {
                    Button(action == .end ? "End board" : "Issue new code", role: .destructive) { perform(action, saved) }
                }
            }.problem($message)
        }
    }

    private func live(_ display: BoardState.View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Kicker(display.title)
                Spacer()
                Text("\(display.at + 1) / \(display.count)").font(.caption.monospacedDigit())
            }.foregroundStyle(Color.dew)
            if display.kind == "timer" || display.seconds > 0 {
                Label(FocusClock.label(display.seconds), systemImage: display.running ? "play.fill" : "pause.fill")
                    .font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
            }
            Text((display.done ? "✓ " : "") + display.text)
                .font(.system(.title3, design: .rounded, weight: .semibold)).lineSpacing(4)
            let expiry = Date(timeIntervalSince1970: Double(display.expires))
            Text("Ends at " + expiry.formatted(date: .omitted, time: .shortened))
                .font(.footnote).foregroundStyle(Color.dew)
        }.foregroundStyle(.white).padding(22).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.pine, in: RoundedRectangle(cornerRadius: 26))
    }

    private func controls(_ display: BoardState.View) -> some View {
        VStack(spacing: 14) {
            HStack {
                Button("Previous", systemImage: "chevron.left") { perform(.previous, display) }
                    .labelStyle(.iconOnly).frame(width: 54, height: 48)
                    .disabled(display.at == 0 && display.kind != "menu")
                Button(display.tap) { perform(.tap, display) }.buttonStyle(ActionStyle())
                Button("Next", systemImage: "chevron.right") { perform(.next, display) }
                    .labelStyle(.iconOnly).frame(width: 54, height: 48)
                    .disabled(display.at + 1 == display.count && display.kind != "menu")
            }
            if display.kind == "timer" {
                HStack {
                    Button("Add 5 minutes") { perform(.extend, display) }
                    Spacer()
                    Button("Finish") { perform(.finish, display) }
                }.frame(minHeight: 44)
            }
            if display.kind != "menu" {
                Button("All tools", systemImage: "square.grid.2x2") { perform(.home, display) }
                    .buttonStyle(ActionStyle(subtle: true))
            }
        }.disabled(session.busy || session.warning != nil)
    }

    @ViewBuilder private func link(audience: Bool, connected: Bool, code: String?, display: BoardState.View) -> some View {
        let address = audience ? server.audienceURL : server.displayURL
        if connected {
            Label("Paired", systemImage: "checkmark.circle.fill").foregroundStyle(Color.accentInk)
        } else {
            Text(address.absoluteString).font(.subheadline).textSelection(.enabled)
            Button("Copy " + (audience ? "audience" : "display") + " URL", systemImage: "doc.on.doc") {
                copyLocally(address.absoluteString)
                copied = "URL copied on this iPhone for 10 minutes."
            }.frame(minHeight: 44)
            if let code, session.warning == nil {
                Text(code).font(.system(.title, design: .monospaced, weight: .bold))
                    .minimumScaleFactor(0.6).lineLimit(1).tracking(2)
                    .accessibilityLabel(code.map(String.init).joined(separator: " ")).privacySensitive()
            }
        }
        Button(connected ? "Disconnect and relink" : "Get new code") {
            confirm(audience ? .audience : .display, display)
        }.frame(minHeight: 44).disabled(session.busy)
    }

    private func confirm(_ action: Gateway.DisplayAction, _ display: BoardState.View) {
        confirmedView = display
        confirming = action
    }

    private func perform(_ action: Gateway.DisplayAction, _ display: BoardState.View) {
        Task {
            do { try await session.perform(action, server: server, shown: display) }
            catch { message = error.localizedDescription }
            attempt = UUID()
        }
    }

    private func refresh() {
        Task {
            do { try await session.check(server) }
            catch { message = error.localizedDescription }
            attempt = UUID()
        }
    }
}

struct BoardGuide: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Connect a display").font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("This shows cards you share from this iPhone. To open ClawLens on G2 by itself, set it up in the G2 menu instead.")
                NavigationLink("ClawLens in the G2 menu") { MenuGuide() }.frame(minHeight: 44)
                Steps(items: [
                    "Pair G2 in the Even app. Set up the optional ClawLens bridge on a trusted server. Include the Even Hub SDK for temple or ring controls.",
                    "Connect ClawLens with the phone token. Choose cards, review them and start your board. Use the private display URL in your browser to test without glasses.",
                    "For G2, enable Developer Mode in the Even app with your Even Hub account. Generate a development QR for the private display URL on your computer following the Even Hub guide. Open it in Even.",
                    "Enter the one-time private code in the display page on your phone. Keep the page open. Swipe to move, tap to select and double tap for the tool list. You can also control it from this iPhone."
                ]).roundCard()
                Footnote("The display uses Even Hub developer preview. Availability and gestures depend on your Even app, device and firmware. Boards last an hour. End the board after use.", symbol: "info.circle")
                Steps(items: [
                    "To present, add slides and enable the audience screen before starting.",
                    "Open the audience URL on a trusted screen and enter only the audience code. The current slide title appears there while the private display shows your cue."
                ]).roundCard()
                Link("ClawLens bridge setup ↗", destination: Links.bridge)
                Link("Even Hub quickstart ↗", destination: URL(string: "https://hub.evenrealities.com/docs/get-started/quickstart")!)
                NavigationLink("Control a board using Even AI") { AgentGuide() }
            }.padding(20)
        }.background(Color.canvas.ignoresSafeArea()).navigationBarTitleDisplayMode(.inline)
    }
}
