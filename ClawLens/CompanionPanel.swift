import SwiftUI
import MessageUI

struct CompanionPanel: View {
    let tile: LensTile
    @Environment(LibraryStore.self) private var library
    @Environment(\.scenePhase) private var phase
    @State private var setup: AssistantChoice?
    @State private var connecting = false
    @State private var draft = ""
    @State private var errorText: String?
    @State private var notice: String?
    @State private var mail: MailDraft?
    @State private var review: AssistantDraft?
    @State private var pasted = ""
    @State private var thread = UUID()
    @State private var route: AdvisorListing?
    @State private var status: Consultation?
    @State private var followUp = false
    @State private var clearRemote = false
    @State private var loading = false
    @State private var operation: Task<Void, Never>?
    @State private var pollID = UUID()
    @FocusState private var editing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let profile = tile.companion {
                destination(profile)
                if profile.route == .bridge { inbox(profile) }
                if profile.route.needsServer, let answer = library.replies[tile.id] { response(answer) }
                compose(profile)
                if !profile.route.needsServer { pasteReply }
            } else {
                introductions
            }
        }
        .onAppear {
            if draft.isEmpty { draft = tile.request }
            if tile.companion?.route == .direct, let saved = library.thread(for: tile.id) {
                thread = saved
            }
        }
        .onChange(of: library.resetID) { _, _ in reset() }
        .onChange(of: tile.companion) { _, _ in reset() }
        .onChange(of: tile.request) { _, _ in reset() }
        .onChange(of: phase) { _, next in if next == .active { pollID = UUID() } }
        .task(id: pollID) { await poll() }
        .onDisappear { stop() }
        .sheet(item: $setup) { AssistantSetup(tile: tile, seed: $0) }
        .sheet(isPresented: $connecting) { ConnectionForm() }
        .sheet(item: $review) { request in
            AssistantReview(draft: request) { send(request, text: $0) }
        }
        .sheet(item: $mail) { $0 }
        .confirmationDialog("Clear the last reply from this bridge?", isPresented: $clearRemote,
                            titleVisibility: .visible) {
            Button("Clear from bridge", role: .destructive) { clearBridge() }
        } message: {
            Text("Clearing the reply ends this thread in ClawLens. It can’t cancel work already sent or erase the recipient’s copy.")
        }
        .problem($errorText)
    }

    private var introductions: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Kicker("Your second assistant").foregroundStyle(Shade.lilac.color)
                Text("Who else would you like to ask?").font(.system(.title, design: .rounded, weight: .bold))
                    .tracking(-0.6).fixedSize(horizontal: false, vertical: true)
                Text("Choose a conversation. Review your question. Bring the reply to G2.")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.82))
            }.padding(21).frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(.white)
                .background(LinearGradient(colors: [Color(hex: 0x2c3350), Color.pine],
                                           startPoint: .topTrailing, endPoint: .bottomLeading),
                            in: RoundedRectangle(cornerRadius: 26))
            VStack(alignment: .leading, spacing: 8) {
                Kicker("Setup guides").foregroundStyle(Color.quiet)
                let colors: [Shade] = [.lime, .melon, .lilac, .sky, .sea, .butter, .pearl]
                ForEach(Array(AssistantChoice.allCases.enumerated()), id: \.element.id) { i, choice in
                    Button { setup = choice } label: {
                        HStack(spacing: 13) {
                            Text(choice == .custom ? "+" : String(choice.rawValue.prefix(1)))
                                .font(.system(.headline, design: .rounded, weight: .bold)).foregroundStyle(Color.pine)
                                .frame(width: 39, height: 39).background(colors[i % colors.count].color, in: Circle())
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(choice.rawValue).font(.headline).foregroundStyle(Color.ink)
                                Text(choice.company).font(.subheadline).foregroundStyle(Color.quiet)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color.quiet)
                        }.multilineTextAlignment(.leading).frame(minHeight: 52).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if choice != .custom { Divider() }
                }
            }.roundCard()
            Footnote("Keep more than one assistant by duplicating this tool in Studio. Choose a destination for each copy.")
        }
    }

    private func destination(_ profile: Companion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Kicker(profile.route.rawValue).foregroundStyle(Color.accentInk)
                Spacer()
                Button("Change") { setup = profile.choice }.frame(minHeight: 44).disabled(loading)
            }
            if !profile.destination.isEmpty {
                Label(profile.destination, systemImage: profile.route == .mail ? "envelope" : "arrow.triangle.branch")
                    .font(.headline).textSelection(.enabled)
            }
            if profile.route.needsServer {
                if let server = library.gateway {
                    Label(server.host, systemImage: "server.rack").font(.subheadline).textSelection(.enabled)
                    if let route {
                        Text(route.kind + (route.voice ? " · Voice on G2" : " · Phone only")).font(.subheadline)
                        if route.voice {
                            Text("In Even AI, say “ask " + route.id + "”, then speak your question. Review every card and say “send question” or “cancel”. Later say “last reply from " + route.id + "”.")
                                .font(.subheadline).foregroundStyle(Color.quiet)
                        }
                    }
                } else {
                    Button("Connect a server", systemImage: "link") { connecting = true }.buttonStyle(ActionStyle())
                }
            }
            Footnote(profile.route.explanation, symbol: "info.circle")
        }.roundCard()
    }

    private func inbox(_ profile: Companion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let status {
                HStack {
                    if status.waiting { ProgressView() }
                    Text(status.description).font(.headline)
                }
            }
            Button(status == nil ? "Check last reply" : "Refresh reply", systemImage: "arrow.clockwise") {
                refresh(profile)
            }.buttonStyle(ActionStyle(subtle: true)).disabled(library.gateway == nil || loading)
            if status?.receipt != nil {
                Button("Clear bridge reply", role: .destructive) { clearRemote = true }
                    .frame(minHeight: 44).disabled(loading)
            }
            Footnote("The bridge keeps one conversation per route in memory for up to 24 hours. Check the latest turn before sending a question.")
        }
    }

    private func response(_ answer: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Kicker("Reply").foregroundStyle(Color.accentInk)
            Text(answer).font(.system(.body, design: .serif)).lineSpacing(3).lineLimit(14).textSelection(.enabled)
            Button("View on G2", systemImage: "eyeglasses") { library.show(answer, titled: tile.title, source: .reply) }
                .buttonStyle(ActionStyle())
            ForEach(tile.followUps.indices, id: \.self) { index in
                Button(tile.followUps[index]) {
                    draft = tile.followUps[index]
                    followUp = true
                    editing = true
                }.frame(minHeight: 44).disabled(loading)
            }
        }.roundCard()
    }

    private func compose(_ profile: Companion) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Kicker("Question").foregroundStyle(Color.accentInk)
            if profile.route.needsServer, library.replies[tile.id] != nil,
               profile.route == .direct || status?.receipt != nil {
                Toggle("Continue this conversation", isOn: $followUp).disabled(loading)
                if profile.route == .direct {
                    Button("Clear local reply") {
                        library.received(nil, for: tile)
                        reset()
                    }.disabled(loading)
                }
            }
            TextField("What would you like to ask?", text: $draft, axis: .vertical)
                .lineLimit(4...12).padding(14).background(Color.canvas, in: RoundedRectangle(cornerRadius: 16))
                .focused($editing).disabled(loading).accessibilityLabel("Question for " + profile.name)
            HStack {
                if tile.allowSpeech { DictateButton(text: $draft) }
                Spacer()
                Button("Reset draft") { draft = tile.request; notice = nil }.frame(minHeight: 44)
            }.disabled(loading)
            if let primary = library.workspace.original(.ask), let reply = library.replies[primary.id] {
                Button("Add last primary reply", systemImage: "plus.bubble") {
                    draft = [draft.cleaned, reply].filter { !$0.isEmpty }.joined(separator: "\n\n")
                }.disabled(loading).frame(minHeight: 44)
                Footnote("Add only the parts you want the other assistant to see. You can edit them first.")
            }
            if loading {
                ProgressView("Contacting your server…")
                Button("Stop waiting") { stop(); notice = "Check the recipient before repeating an action." }
            } else if profile.route.needsServer {
                Button("Review question", systemImage: "arrow.up.circle") { prepare(profile) }
                    .buttonStyle(ActionStyle())
                    .disabled(library.gateway == nil || draft.cleaned.isEmpty || status?.waiting == true)
                Footnote("Questions can trigger actions. Check the destination and permissions on your server.")
            } else {
                if profile.route == .mail {
                    if MFMailComposeViewController.canSendMail() {
                        Button("Draft in Mail", systemImage: "envelope") { composeMail(profile) }
                            .buttonStyle(ActionStyle()).disabled(draft.cleaned.isEmpty)
                    } else {
                        Footnote("Mail isn’t configured on this iPhone. Copy the question to your mail app and check the recipient there.")
                    }
                }
                Button("Copy question", systemImage: "doc.on.doc") {
                    editing = false
                    copyLocally(draft.cleaned)
                    notice = "Copied on this iPhone for 10 minutes. Paste it into the intended conversation."
                }.buttonStyle(ActionStyle(subtle: profile.route == .mail)).disabled(draft.cleaned.isEmpty)
            }
            if let notice { Text(notice).font(.subheadline).foregroundStyle(Color.accentInk) }
        }.roundCard()
    }

    private var pasteReply: some View {
        VStack(alignment: .leading, spacing: 12) {
            Kicker("Bring a reply to G2").foregroundStyle(Color.accentInk)
            TextField("Paste the assistant’s answer", text: $pasted, axis: .vertical).lineLimit(3...12)
                .padding(14).background(Color.canvas, in: RoundedRectangle(cornerRadius: 16))
            Button("View on G2", systemImage: "eyeglasses") {
                library.show(pasted.cleaned, titled: tile.title, source: .reply)
            }.buttonStyle(ActionStyle()).disabled(pasted.cleaned.isEmpty)
        }.roundCard()
    }
}

private extension CompanionPanel {
    func composeMail(_ profile: Companion) {
        do { try profile.validate() } catch { errorText = error.localizedDescription; return }
        editing = false
        mail = MailDraft(to: profile.destination, question: draft.cleaned) { outcome in
            mail = nil
            switch outcome {
            case .sent: notice = "Handed to Mail. Check your inbox for a reply."
            case .failed: notice = "Mail could not send the draft. Check your outbox."
            case .saved: notice = "Saved in Mail."
            default: notice = nil
            }
        }
    }

    func stop() {
        operation?.cancel()
        operation = nil
        loading = false
    }

    func reset() {
        stop()
        thread = UUID()
        route = nil
        status = nil
        draft = tile.request
        pasted = ""
        notice = nil
        review = nil
        mail = nil
        followUp = false
        pollID = UUID()
    }

    func active(_ revision: UUID) -> Bool {
        !Task.isCancelled && revision == library.resetID && library.workspace.tile(tile.id) == tile
    }

    func receive(_ result: Consultation) {
        if status?.receipt != result.receipt { followUp = false }
        status = result
        library.received(result.answer, for: tile)
    }

    func poll() async {
        guard let server = library.gateway, let route, let receipt = status?.receipt, status?.waiting == true else { return }
        let revision = library.resetID
        do {
            for attempt in 0..<25 {
                try await Task.sleep(for: .seconds(attempt == 0 ? 2 : 5))
                guard active(revision), status?.receipt == receipt, status?.waiting == true, phase == .active else { return }
                if loading { continue }
                let next = try await server.consult(.reply, route: route)
                guard active(revision), status?.receipt == receipt, !loading else { return }
                guard next.receipt == receipt else {
                    status = nil
                    errorText = ConsultError.conflict.localizedDescription
                    return
                }
                receive(next)
                if !next.waiting { return }
            }
            notice = "Still waiting. Use Refresh reply when you’re ready."
        } catch {
            if active(revision) && !loading { notice = "Can’t refresh automatically. Use Refresh reply to try again." }
        }
    }

    func refresh(_ profile: Companion, prepareAfter: Bool = false) {
        guard let server = library.gateway, !loading else { return }
        let revision = library.resetID
        notice = nil
        loading = true
        operation = Task {
            defer { if !Task.isCancelled { loading = false } }
            do {
                guard let listed = try await server.advisors().first(where: { $0.id == profile.destination })
                else { throw ConsultError.unknown }
                guard active(revision) else { return }
                let result = try await server.consult(.reply, route: listed)
                guard active(revision) else { return }
                route = listed
                receive(result)
                pollID = UUID()
                if prepareAfter {
                    if result.state == .empty { makeReview(profile, server) }
                    else { notice = "There is already a conversation here. Check the last reply before continuing." }
                }
            } catch { if active(revision) { errorText = error.localizedDescription } }
        }
    }

    func prepare(_ profile: Companion) {
        guard let server = library.gateway, !loading else { return }
        editing = false
        notice = nil
        do { try profile.validate() } catch { errorText = error.localizedDescription; return }
        if profile.route == .bridge && (route == nil || status == nil) {
            refresh(profile, prepareAfter: true)
        } else {
            makeReview(profile, server)
        }
    }

    func makeReview(_ profile: Companion, _ server: Gateway) {
        review = AssistantDraft(profile: profile, route: route, server: server, revision: library.resetID,
                                thread: thread, previous: status?.receipt,
                                followUp: followUp && library.replies[tile.id] != nil, text: draft.cleaned)
    }

    func send(_ request: AssistantDraft, text: String) {
        guard active(request.revision), !loading, tile.companion == request.profile, request.thread == thread,
              request.previous == status?.receipt, request.server == library.gateway else { return }
        loading = true
        draft = text
        operation = Task {
            defer { if !Task.isCancelled { loading = false } }
            do {
                if let listed = request.route, request.profile.route == .bridge {
                    let result = try await request.server.consult(.ask, route: listed, previous: request.previous,
                                                                  question: text, followUp: request.followUp)
                    guard active(request.revision) else { return }
                    receive(result)
                    pollID = UUID()
                } else {
                    guard request.profile.route == .direct else { throw ConsultError.missing }
                    let agent = try await request.server.otherAgent(request.profile.destination)
                    guard active(request.revision) else { return }
                    let session = request.followUp ? request.thread : UUID()
                    let answer = try await agent.ask(text, thread: session)
                    guard active(request.revision) else { return }
                    thread = session
                    library.received(answer, for: tile, thread: session)
                    followUp = true
                }
                draft = ""
            } catch { if active(request.revision) { errorText = error.localizedDescription } }
        }
    }

    func clearBridge() {
        guard let server = library.gateway, let route, let previous = status?.receipt, !loading else { return }
        let revision = library.resetID
        loading = true
        operation = Task {
            defer { if !Task.isCancelled { loading = false } }
            do {
                let result = try await server.consult(.clear, route: route, previous: previous)
                guard active(revision) else { return }
                receive(result)
                notice = nil
            } catch { if active(revision) { errorText = error.localizedDescription } }
        }
    }
}
