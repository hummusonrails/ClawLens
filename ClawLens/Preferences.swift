import SwiftUI

struct Preferences: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var connect = false
    @State private var erase = false
    @State private var message: String?
    @State private var disconnect = false
    @State private var assistant: LensTile?
    @State private var display = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let server = library.gateway {
                        Label(server.host, systemImage: "server.rack")
                        Button("Manage interactive board", systemImage: "rectangle.connected.to.line.below") { display = true }
                        EndVoiceReading(server: server)
                        Button("Forget server", role: .destructive) { disconnect = true }
                    }
                    Button(library.gateway == nil ? "Connect OpenClaw" : "Change server") { connect = true }
                } header: { Text("Your server") } footer: {
                    Text("Your server and assistants may retain messages, contact a provider or take actions. End any shared board or reading and clear assistant replies before removing credentials.")
                }
                Section {
                    ForEach(library.workspace.tiles.filter { $0.kind == .secondOpinion }) { tool in
                        Button(tool.title, systemImage: tool.icon) { assistant = tool }
                    }
                } header: { Text("Other assistants") } footer: {
                    Text("Configure a second assistant or duplicate the tool in Studio for more. Each destination is separate.")
                }
                Section("Reading") {
                    Stepper("Card time  ·  \(library.books.readingSeconds) s", value: Binding(
                        get: { library.books.readingSeconds }, set: { library.readingSetting(\.readingSeconds, value: $0) }
                    ), in: 4...60, step: 2)
                    NavigationLink("Read on G2") { PromptGuide() }
                    NavigationLink("Scan a page with Shortcuts") { ShortcutsGuide() }
                    NavigationLink("Set up voice control") { AgentGuide() }
                }
                Section {
                    Button("Clear notifications") { Alerts.clear(); message = "Cleared ClawLens alerts on this iPhone." }
                    Button("Erase local data", role: .destructive) { erase = true }
                } header: { Text("Privacy") } footer: {
                    Text("Your boards, notes, timers and saved readings stay on this iPhone until you share them. Your server credentials are in Keychain. Erasing here won’t delete copies in Files, Even, Photos, your clipboard or your server.")
                }
                Section {
                    Link("Help and support ↗", destination: Links.help)
                    Link("Privacy policy ↗", destination: Links.privacy)
                    NavigationLink("About ClawLens") { About() }
                    if library.unavailable { Button("Retry local storage") { library.reload() } }
                }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .sheet(isPresented: $connect) { ConnectionForm() }
            .sheet(item: $assistant) { AssistantSetup(tile: $0) }
            .sheet(isPresented: $display) { ShareBoard() }
            .confirmationDialog("Remove credentials from this iPhone?", isPresented: $disconnect, titleVisibility: .visible) {
                Button("Forget server", role: .destructive) {
                    do { try library.connect(nil) } catch { message = error.localizedDescription }
                }
            } message: { Text("This doesn’t revoke tokens or clear remote data. End any board or reading and clear bridge replies first.") }
            .confirmationDialog("Erase all boards, tools, notes, readings, alerts, preferences and credentials on this iPhone?",
                                isPresented: $erase, titleVisibility: .visible) {
                Button("Erase local data", role: .destructive) {
                    do { try library.erase(); dismiss() } catch { message = error.localizedDescription }
                }
            } message: { Text("This can’t be undone. End any board or reading and clear bridge replies first.") }
            .problem($message)
        }
    }
}

struct About: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Mark().frame(width: 72, height: 72).padding(10).background(Color.pine, in: RoundedRectangle(cornerRadius: 22))
                Text("ClawLens").font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0") · Yalla DevRel LLC")
                Text("An independent OpenClaw companion for iPhone and G2. ClawLens has no affiliation with or endorsement from Even Realities or the OpenClaw project. Product names belong to their respective owners.")
                Text("Use only reading material you have permission to use. Don’t read or interact with glasses while driving or when it could distract you from hazards.")
                Text("ClawLens uses the system zlib library to read compressed EPUB text.").foregroundStyle(.secondary)
                DisclosureGroup("Source license") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("The public ClawLens source, forks and builds made from that source are available for noncommercial use only. The official App Store download is covered by its App Store agreement. Third-party assets retain their own terms.")
                        if let file = Bundle.main.url(forResource: "LICENSE", withExtension: nil),
                           let license = try? String(contentsOf: file, encoding: .utf8) {
                            Text(verbatim: license).font(.footnote).textSelection(.enabled)
                        }
                    }
                }
                DisclosureGroup("OpenClaw artwork") {
                    VStack(alignment: .leading, spacing: 12) {
                        OpenClawWordmark().padding(.top, 10)
                        Text(OpenClawWordmark.notice).font(.footnote).textSelection(.enabled)
                    }
                }
            }.padding(22)
        }.navigationTitle("About").navigationBarTitleDisplayMode(.inline)
    }
}

struct ConnectionForm: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var token = ""
    @State private var agent = ""
    @State private var result: Gateway.Discovery?
    @State private var tested: Gateway?
    @State private var message: String?
    @State private var busy = false
    @State private var confirm = false

    private var candidate: Gateway? { try? Gateway(address: address, token: token, agent: agent) }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://your-server.example", text: $address)
                        .textContentType(.URL).keyboardType(.URL).accessibilityLabel("Private HTTPS server address")
                    SecureField("Phone access token", text: $token).privacySensitive()
                    TextField("Agent ID (optional)", text: $agent)
                } header: {
                    OpenClawWordmark(width: 134).padding(.bottom, 6)
                        .accessibilityLabel("OpenClaw server")
                } footer: {
                    Text("Enter a trusted HTTPS base URL. Use a dedicated, restricted agent. With the optional bridge, use its phone token and leave Agent ID blank.")
                }.textInputAutocapitalization(.never).autocorrectionDisabled().disabled(busy)
                Section {
                    if let result, tested == candidate {
                        Label(result.voiceReader ? "Voice bridge available" : "Models list available", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Color.accentInk)
                        if result.board { Label("Interactive board available", systemImage: "square.grid.2x2") }
                        if result.advisors { Label("Secondary routes available", systemImage: "bubble.left.and.bubble.right") }
                        Text("The server returned \(result.data.count) model entries. Send a question after saving to check chat.")
                            .font(.footnote)
                        Button("Save connection") {
                            guard let tested, candidate == tested else { return }
                            do { try library.connect(tested); dismiss() }
                            catch { message = error.localizedDescription }
                        }
                    } else {
                        Button {
                            do {
                                _ = try Gateway(address: address, token: token, agent: agent)
                                confirm = true
                            } catch { message = error.localizedDescription }
                        } label: {
                            if busy { ProgressView() } else { Text("Check connection") }
                        }.disabled(busy)
                    }
                } footer: {
                    Text("The check sends your token to the server’s models endpoint. It sends no question. Saving keeps the address, token and agent in this iPhone’s Keychain.")
                }
                Section("Before connecting") {
                    Text("A gateway token may grant owner access. Prefer a dedicated bridge token. Keep the server on a private network. Don’t use a model provider API key.")
                    Text("Your OpenClaw host must support the Chat Completions endpoint. The server and its providers can store messages and act on requests. Review their permissions first.")
                    Link("View setup instructions ↗", destination: Links.bridge)
                }.font(.subheadline)
            }
            .navigationTitle("Connect OpenClaw").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear {
                if let current = library.gateway { address = current.base.absoluteString; agent = current.agent }
            }
            .onChange(of: address) { _, _ in token = ""; tested = nil; result = nil }
            .onChange(of: token) { _, _ in tested = nil; result = nil }
            .confirmationDialog("Send this token to \(candidate?.base.absoluteString ?? "the server")?",
                                isPresented: $confirm, titleVisibility: .visible) {
                Button("Check connection") { if let candidate { check(candidate) } }
            } message: { Text("Continue only if you trust this exact address. No book or question is included.") }
            .problem($message)
        }
    }
    private func check(_ gateway: Gateway) {
        busy = true
        Task {
            defer { busy = false }
            do {
                let discovery = try await gateway.probe()
                guard !discovery.voiceReader || gateway.agent.isEmpty else {
                    message = "This bridge chooses its own agent. Clear Agent ID and try again."
                    return
                }
                tested = gateway
                result = discovery
            } catch { message = error.localizedDescription }
        }
    }
}
