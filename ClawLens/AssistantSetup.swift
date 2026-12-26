import SwiftUI

struct AssistantSetup: View {
    let tile: LensTile
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var profile: Companion
    @State private var choices = [AdvisorListing]()
    @State private var connecting = false
    @State private var message: String?
    @State private var fetching = false
    @State private var removing = false

    init(tile: LensTile, seed: AssistantChoice = .dot) {
        self.tile = tile
        _profile = State(initialValue: tile.companion ?? Companion(choice: seed, name: seed == .custom ? "" : seed.rawValue))
    }

    private var ready: Bool {
        if profile.route == .bridge {
            return choices.contains { $0.id == profile.destination }
        }
        return true
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Assistant", selection: $profile.choice) {
                        ForEach(AssistantChoice.allCases) { choice in
                            Text(choice.rawValue + " · " + choice.company).tag(choice)
                        }
                    }
                    .onChange(of: profile.choice) { _, choice in
                        profile = Companion(choice: choice, name: choice == .custom ? "" : choice.rawValue)
                    }
                    TextField("Display name", text: $profile.name).accessibilityLabel("Display name")
                    Picker("Contact using", selection: $profile.route) {
                        ForEach(profile.options) { route in Text(route.rawValue).tag(route) }
                    }.onChange(of: profile.route) { _, _ in profile.destination = "" }
                } header: { Text("Your assistant") } footer: {
                    Text(profile.route.explanation)
                }
                destination
                Section {
                    Steps(items: profile.choice.guidance).padding(.vertical, 6)
                    if let url = profile.choice.guide {
                        Link("Open setup guide ↗", destination: url)
                    }
                } header: { Text(profile.choice.rawValue + " setup") } footer: {
                    Text("Availability depends on your account, region and plan. A name alone doesn’t link an account. Never enter a provider password or API key here.")
                }
                if tile.companion != nil {
                    Section {
                        Button("Remove assistant", role: .destructive) { removing = true }
                    }
                }
            }.navigationTitle("Second assistant").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save() }.disabled(!ready || fetching)
                    }
                }.sheet(isPresented: $connecting) { ConnectionForm() }
                .onChange(of: library.resetID) { _, _ in
                    choices = []
                    if profile.route.needsServer { profile.destination = "" }
                }
                .confirmationDialog("Remove this destination?", isPresented: $removing, titleVisibility: .visible) {
                    Button("Remove assistant", role: .destructive) { save(remove: true) }
                } message: {
                    Text("This keeps your tool, prompt and follow-ups. The original conversation stays with its provider. Clear any bridge reply first.")
                }.problem($message)
        }
    }

    @ViewBuilder private var destination: some View {
        switch profile.route {
        case .copy: EmptyView()
        case .mail:
            Section {
                TextField("Assistant email", text: $profile.destination)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.emailAddress)
            } header: { Text("To") } footer: {
                Text(profile.choice.emailHost.map { "Use the exact address issued under " + $0 + ". Saved in protected storage on this iPhone." }
                     ?? "Only use an address that you have verified. Saved in protected storage on this iPhone.")
            }
        case .bridge, .direct:
            Section {
                if let server = library.gateway {
                    Label(server.host, systemImage: "lock").textSelection(.enabled)
                    if profile.route == .direct {
                        TextField("Second agent ID", text: $profile.destination)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        if let url = URL(string: "https://docs.openclaw.ai/cli/agents") {
                            Link("Create an OpenClaw agent ↗", destination: url)
                        }
                    } else {
                        Button(fetching ? "Checking…" : "Find available routes", systemImage: "arrow.clockwise") {
                            find(server)
                        }.disabled(fetching)
                        if !profile.destination.isEmpty && !ready {
                            Text("Check the saved route “" + profile.destination + "” on this server before saving again.")
                                .font(.footnote)
                        }
                        ForEach(choices) { item in
                            Button { profile.destination = item.id } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(item.id).font(.headline)
                                        Text(item.kind + (item.voice ? " · Voice on G2" : " · Phone only"))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if profile.destination == item.id { Image(systemName: "checkmark") }
                                }
                            }.accessibilityAddTraits(profile.destination == item.id ? .isSelected : [])
                        }
                        Link("Set up a bridge ↗", destination: Links.bridge)
                    }
                } else {
                    Button("Connect a server", systemImage: "link") { connecting = true }
                    Link("Server setup guide ↗", destination: Links.bridge)
                }
            } header: { Text("Server destination") } footer: {
                Text(profile.route == .bridge
                     ? "The route must already connect to your chosen assistant. Check that the relay points to your private conversation. Checking routes sends only your phone credential to this server."
                     : "Use a separate agent with its own ID. Choosing a model doesn’t connect a personal chat account. Check which tools that agent can run.")
            }
        }
    }

    private func find(_ server: Gateway) {
        fetching = true
        choices = []
        let revision = library.resetID
        Task {
            defer { fetching = false }
            do {
                let result = try await server.advisors()
                guard revision == library.resetID else { return }
                choices = result
                if result.isEmpty { message = ConsultError.missing.localizedDescription }
            } catch { if revision == library.resetID { message = error.localizedDescription } }
        }
    }

    private func save(remove: Bool = false) {
        do {
            profile.name = profile.name.cleaned
            profile.destination = profile.destination.cleaned
            if !remove {
                try profile.validate()
                if profile.route.needsServer {
                    guard let server = library.gateway else { throw ConsultError.missing }
                    guard ready else { throw ConsultError.unknown }
                    let primary = server.agent.isEmpty ? "main" : server.agent
                    if profile.route == .direct, primary.lowercased() == profile.destination.lowercased() {
                        throw ConsultError.primary
                    }
                }
            }
            try library.update(tile) { item in
                let template = ToolKind.secondOpinion.template
                if item.title == template.title || item.title == item.companion.map({ "Ask " + $0.name }) {
                    item.title = remove ? template.title : "Ask " + profile.name
                }
                if item.hint == template.hint || item.hint == item.companion?.route.rawValue {
                    item.hint = remove ? template.hint : profile.route.rawValue
                }
                item.companion = remove ? nil : profile
                item.agent = ""
            }
            dismiss()
        } catch { message = error.localizedDescription }
    }
}
