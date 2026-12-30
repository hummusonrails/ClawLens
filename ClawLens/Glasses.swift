import SwiftUI

struct Glasses: View {
    @Environment(\.shortPage) private var short
    @Environment(LibraryStore.self) private var library
    @State private var board = false
    var body: some View {
        NavigationStack {
            Page(heading: "Glasses") {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Kicker("Even Realities  /  G2")
                        Spacer()
                        Image(systemName: "circle.dotted").font(.title2).accessibilityHidden(true)
                    }
                    Optics().frame(height: short ? 138 : 164)
                    Text("Choose your view").font(.system(.title, design: .rounded, weight: .bold)).tracking(-0.6)
                    Text("Pair in Even. Choose your controls.")
                        .font(.subheadline.weight(.medium))
                }.padding(22).foregroundStyle(Color.pine)
                    .background(LinearGradient(colors: [Color(hex: 0xe1ffc0), Color(hex: 0x8fe6c5)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 30))
                VStack(spacing: 12) {
                    NavigationLink { MenuGuide() } label: {
                        RowLink(title: "ClawLens in the G2 menu", detail: "Ask, mail, news and books", symbol: "eyeglasses", tone: .dew)
                    }
                    Button { board = true } label: {
                        RowLink(title: library.display.view == nil ? "Interactive board" : "Live board remote",
                                detail: "Tools, cues and timers on G2", symbol: "square.grid.2x2", tone: Shade.lilac.color)
                    }
                    NavigationLink { AgentGuide() } label: {
                        RowLink(title: "Voice control", detail: "Ask OpenClaw through Even AI", symbol: "waveform", tone: Color(hex: 0xc3dbff))
                    }
                    NavigationLink { PromptGuide() } label: {
                        RowLink(title: "Long reads", detail: "Import a script in Teleprompt", symbol: "text.alignleft", tone: Color(hex: 0xf3e6a8))
                    }
                    NavigationLink { NotificationGuide() } label: {
                        RowLink(title: "Quick glances", detail: "Mirror one card as an alert", symbol: "bell", tone: Color(hex: 0xffcfac))
                    }
                }.buttonStyle(.plain)
                Footnote("ClawLens works through the Even app. Pairing, display and notification settings stay in Even.", symbol: "info.circle")
            }.toolbar(.hidden, for: .navigationBar)
                .sheet(isPresented: $board) { ShareBoard() }
        }
    }
}

struct MenuGuide: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("ClawLens in the G2 menu").font(.system(.title, design: .rounded, weight: .bold))
                Text("Open ClawLens on your glasses to speak to OpenClaw, see your day, mail and news, and read books. It connects straight to your own computer.")
                Steps(items: [
                    "On the computer that runs OpenClaw, get the ClawLens source and run its setup command. You need Tailscale there and on this iPhone.",
                    "Accept the invitation Even emails you. In the Even app, open Me → Beta tester and install ClawLens.",
                    "Open ClawLens from the menu on G2. Check that its six characters match your computer, then press Enter there."
                ]).roundCard()
                Footnote("The glasses app keeps its own books and lists. Add them in ClawLens inside the Even app.", symbol: "info.circle")
                Link("Setup command and guide ↗", destination: Links.menu)
            }.padding(20)
        }.background(Color.canvas.ignoresSafeArea()).navigationTitle("G2 menu").navigationBarTitleDisplayMode(.inline)
    }
}

struct NotificationGuide: View {
    @State private var message: String?
    @State private var busy = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Send a single card").font(.system(.title, design: .rounded, weight: .bold))
                Steps(items: [
                    "Pair G2 in the Even app and allow notification access when your iPhone asks.",
                    "Tap Send test alert, allow notifications, then switch away. The test says “A little light from ClawLens.”",
                    "In Even, open Settings → Notifications → Glasses. Turn on glasses notifications and enable ClawLens under Mobile apps.",
                    "Send another test. For a reading or answer, tap Use on G2 in the reader and send the current card."
                ]).roundCard()
                Footnote("Alerts can appear on your lock screen and other devices. Focus, preview settings and Even permissions can affect delivery.")
                Button("Send test alert", systemImage: "bell") {
                    busy = true
                    Task {
                        defer { busy = false }
                        do {
                            try await Alerts.send("A little light from ClawLens.")
                            message = "Test scheduled for 8 seconds from now. Switch to Even to check your setup."
                        } catch { message = error.localizedDescription }
                    }
                }.buttonStyle(ActionStyle()).disabled(busy)
                Link("Even notification guide ↗", destination: URL(string: "https://support.evenrealities.com/hc/en-us/articles/14274501482639-Notifications")!)
            }.padding(20)
        }.background(Color.canvas.ignoresSafeArea()).navigationTitle("Quick glances").navigationBarTitleDisplayMode(.inline)
            .problem($message)
    }
}

struct AgentGuide: View {
    @Environment(LibraryStore.self) private var library
    @State private var message: String?
    @State private var connect = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("OpenClaw by voice").font(.system(.title, design: .rounded, weight: .bold))
                Text("Use the optional ClawLens bridge on your private network to give your glasses their own connection. You can use the phone reader without it.")
                Steps(items: [
                    "Run the bridge on a trusted server with a dedicated, low-privilege OpenClaw agent. Use a private HTTPS address reachable from your phone.",
                    "In ClawLens, connect with your phone token. Check the server before copying its chat URL.",
                    "In Even, open Even AI → Settings → Agent configuration → Custom agent. Enter a name, the chat URL and your separate glasses token.",
                    "Save, select the new agent and ask a short question. For a live board, turn voice on before sharing and say “open board”. For a reading, choose Use on G2 → Voice reading.",
                    "For another assistant, configure its bridge route in Second opinion. If the route allows voice, say “ask” and the route name, then speak your question. Say “next” to review each card, then “send question” or “cancel”."
                ]).roundCard()
                Footnote("A gateway owner credential may control your whole server. Never put it in Even. The bridge can still use all tools allowed to its agent. Even handles spoken questions and replies.")
                if let gateway = library.gateway {
                    Button("Check and copy chat URL", systemImage: "doc.on.doc") {
                        Task {
                            do {
                                guard try await gateway.probe().voiceReader else { throw GatewayError.noReader }
                                copyLocally(gateway.chatURL.absoluteString)
                                message = "Chat URL copied for 10 minutes on this iPhone. Enter the separate glasses token in Even."
                            } catch { message = error.localizedDescription }
                        }
                    }.buttonStyle(ActionStyle())
                } else {
                    Button("Connect a server") { connect = true }.buttonStyle(ActionStyle())
                }
                Link("ClawLens bridge setup ↗", destination: Links.bridge)
                Link("Even Custom Agent guide ↗", destination: URL(string: "https://support.evenrealities.com/hc/en-us/articles/18505639031055-Custom-Agent-Setup-Guide")!)
            }.padding(20)
        }.background(Color.canvas.ignoresSafeArea()).navigationTitle("Voice control").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $connect) { ConnectionForm() }
            .problem($message)
    }
}

enum Links {
    static let help = URL(string: "https://yalladevrel.com/clawlens.html")!
    static let privacy = URL(string: "https://yalladevrel.com/clawlens-privacy.html")!
    static let menu = URL(string: "https://yalladevrel.com/clawlens.html#g2-menu")!
    static let bridge = URL(string: "https://yalladevrel.com/clawlens.html#bridge")!
}
