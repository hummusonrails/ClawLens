import SwiftUI

struct ShareBoard: View {
    struct Excerpt {
        let reading: Reading
        let cards: [Reading.Card]
        let resume: (Int) -> Void
    }

    var only: LensTile?
    var excerpt: Excerpt?
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var selected = Set<UUID>()
    @State private var notes = [UUID: UUID]()
    @State private var chosen: UUID?
    @State private var pageLimit: Int?
    @State private var reviewed: BoardPayload?
    @State private var voice = false
    @State private var audience = false
    @State private var message: String?
    @State private var connecting = false
    @State private var checked = false

    private var board: LensBoard {
        library.workspace.boards.first { $0.id == chosen } ?? library.board
    }
    private var tools: [LensTile] {
        if let only { return [only] }
        return library.workspace.visible(on: board)
    }
    private var live: Bool { library.display.view != nil }
    private var busy: Bool { library.display.busy }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(live ? "Board remote" : reviewed == nil ? "Interactive board" : "Check your cards")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold)).tracking(-0.8)
                        .accessibilityAddTraits(.isHeader)
                    if live, let server = library.gateway {
                        BoardRemote(server: server, session: library.display, takePlace: resume)
                    } else if let reviewed {
                        review(reviewed)
                    } else {
                        selection
                    }
                    if !live {
                        NavigationLink { BoardGuide() } label: {
                            RowLink(title: "Pair a display", detail: "Even Hub, G2 or a browser", symbol: "link", tone: .dew)
                        }.buttonStyle(.plain)
                    }
                }.padding(20)
            }.background(Color.canvas.ignoresSafeArea()).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        if reviewed != nil && !live {
                            Button("Edit") { reviewed = nil }.disabled(busy)
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.disabled(busy) }
                }
                .sheet(isPresented: $connecting) { ConnectionForm() }
                .interactiveDismissDisabled(busy)
                .onChange(of: library.resetID) { _, _ in
                    checked = false
                    voice = false
                    audience = false
                    reviewed = nil
                }
                .onChange(of: live) { _, running in
                    reviewed = nil
                    checked = false
                    if !running { voice = false; audience = false }
                }
                .onChange(of: chosen) { _, _ in selected = []; notes = [:] }
                .problem($message)
        }
    }

    private var resume: ((Int) -> Void)? {
        guard let excerpt, let current = library.display.view,
              library.display.readingPosition(for: excerpt.reading.id) != nil else { return nil }
        return { offset in
            guard self.library.display.view?.selection == current.selection,
                  self.library.display.view?.at == offset,
                  let destination = self.library.display.readingPosition(for: excerpt.reading.id),
                  excerpt.cards.indices.contains(destination) else { return }
            dismiss()
            excerpt.resume(destination)
        }
    }

    private func count(_ excerpt: Excerpt) -> Int {
        let limit = pageLimit ?? (excerpt.reading.source == .book ? 500 : 20)
        return min(limit, excerpt.cards.count - excerpt.reading.position)
    }

    private var selection: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let server = library.gateway {
                Button(busy ? "Checking…" : "Check live board", systemImage: "antenna.radiowaves.left.and.right") {
                    check(server)
                }.buttonStyle(ActionStyle(subtle: true)).disabled(busy)
                if checked { Text("No active board on this server.").font(.subheadline).foregroundStyle(Color.quiet) }
            }
            if let warning = library.display.warning { Footnote(warning, symbol: "exclamationmark.triangle") }
            if let excerpt {
                let start = excerpt.reading.position
                let maximum = max(1, min(excerpt.cards.count - start, 500))
                let requested = count(excerpt)
                VStack(alignment: .leading, spacing: 12) {
                    Kicker("From this card").foregroundStyle(Color.accentInk)
                    Text(excerpt.reading.title).font(.title3.bold())
                    if let chapter = excerpt.reading.chapter { Text(chapter.title).foregroundStyle(Color.accentInk) }
                    Text("Cards \(start + 1)–\(start + requested)").font(.headline)
                    Stepper("Send \(requested) cards", value: Binding(get: { requested }, set: { pageLimit = $0 }),
                            in: 1...maximum)
                    if excerpt.reading.source == .book {
                        if let end = excerpt.reading.chapterEnd, end - start < maximum {
                            Button("Just the rest of this chapter") { pageLimit = end - start }.frame(minHeight: 44)
                        }
                        Text("Swipe to turn cards. Tap to start or pause automatic reading at \(library.books.readingSeconds) seconds per card. Before ending the board, return here and choose Resume at this card on iPhone.")
                            .font(.subheadline).foregroundStyle(Color.quiet)
                    }
                    if requested < maximum {
                        Button("Select all \(maximum) cards") { pageLimit = maximum }.frame(minHeight: 44)
                    }
                }.roundCard()
            } else {
                if only == nil {
                    HStack {
                        Kicker("Board").foregroundStyle(Color.quiet)
                        Spacer()
                        Picker("Board", selection: Binding(get: { board.id }, set: { chosen = $0 })) {
                            ForEach(library.workspace.boards) { value in Text(value.title).tag(value.id) }
                        }.labelsHidden().accessibilityLabel("Board")
                    }
                    Footnote("Choose the tools you’d like to use on G2. Ask for a reply in any connected tool first, then select it here. Review your cards before sharing.", symbol: "square.grid.2x2")
                }
                if tools.isEmpty { Text("Pin tools to this board in Studio.").foregroundStyle(Color.quiet) }
                ForEach(tools) { tile in option(tile) }
            }
            Button("Preview cards", systemImage: "rectangle.stack") { prepare() }
                .buttonStyle(ActionStyle()).disabled(busy || (only == nil && excerpt == nil && selected.isEmpty))
            Footnote("Preview works offline. A live board needs the optional bridge. Timers start fresh. Changes made on the live board don’t edit your phone’s tools.")
        }
    }

    private func detail(_ tile: LensTile) -> String {
        switch tile.mode {
        case .agent, .feed: return library.replies[tile.id] == nil ? "Ask first to include a reply" : "Last reply on this iPhone"
        case .clock: return "Current time at preview"
        case .focus: return "\(tile.minutes) minute timer"
        case .notes: return tile.notes.isEmpty ? "Add a note first" : "Choose one saved note"
        case .books: return "Open a reading and choose Use on G2"
        case .slides: return "Private cues and slide titles"
        case .text: return "Custom text"
        default: return "\(tile.lines.count) cards"
        }
    }

    private func available(_ tile: LensTile) -> Bool {
        switch tile.mode {
        case .books: false
        case .agent, .feed: library.replies[tile.id] != nil
        case .notes: !tile.notes.isEmpty
        default: true
        }
    }

    private func option(_ tile: LensTile) -> some View {
        let picked = only != nil || selected.contains(tile.id)
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                if selected.contains(tile.id) { selected.remove(tile.id); notes[tile.id] = nil }
                else { selected.insert(tile.id) }
            } label: {
                HStack(spacing: 12) {
                    ToolGlyph(symbol: tile.icon, tone: tile.shade, side: 42)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tile.title).font(.headline).foregroundStyle(Color.ink)
                        Text(detail(tile)).font(.subheadline).foregroundStyle(Color.quiet)
                    }
                    Spacer()
                    if available(tile) {
                        Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(Color.accentInk).font(.title2)
                    }
                }.multilineTextAlignment(.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(only != nil || !available(tile))
                .accessibilityAddTraits(picked ? .isSelected : [])
            if picked && tile.mode == .notes {
                Picker("Note", selection: Binding<UUID?>(get: { notes[tile.id] }, set: { notes[tile.id] = $0 })) {
                    Text("Select one").tag(Optional<UUID>.none)
                    ForEach(tile.notes) { note in Text(String(note.text.prefix(54))).tag(Optional(note.id)) }
                }
            }
        }.roundCard()
    }

    private func prepare() {
        do {
            let payload: BoardPayload
            if let excerpt {
                let start = excerpt.reading.position
                payload = try .reading(title: excerpt.reading.title, pages: excerpt.cards, start: start,
                                       count: count(excerpt), seconds: excerpt.reading.source == .book ? library.books.readingSeconds : nil)
            } else if let only {
                let item = try BoardPayload.item(only, reply: library.replies[only.id], note: notes[only.id], now: Date())
                payload = BoardPayload(title: only.title, items: [item])
            } else {
                payload = try BoardPayload.select(library.workspace, board: board.id, selected: selected,
                                                  replies: library.replies, notes: notes, now: Date())
            }
            _ = try payload.encoded()
            voice = false
            audience = false
            reviewed = payload
        } catch { message = error.localizedDescription }
    }

    private func review(_ payload: BoardPayload) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Kicker("Private display").foregroundStyle(Color.dew)
                Text(payload.title).font(.system(.title, design: .rounded, weight: .bold))
                Text("\(payload.total) cards   ·   1 hour").font(.headline).foregroundStyle(Color.dew)
            }.foregroundStyle(.white).padding(22).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.pine, in: RoundedRectangle(cornerRadius: 25))
            ForEach(payload.items.indices, id: \.self) { index in
                let item = payload.items[index]
                NavigationLink { CardReview(item: item) } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(item.title).font(.headline)
                            Spacer()
                            Text("\(item.cards.count)").monospacedDigit()
                            Image(systemName: "chevron.right")
                        }
                        Text(item.cards.first?.text ?? "").foregroundStyle(Color.quiet).lineLimit(4)
                        Text("Review all cards").font(.subheadline.bold()).foregroundStyle(Color.accentInk)
                    }.multilineTextAlignment(.leading).roundCard()
                }.buttonStyle(.plain)
            }
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Allow voice access in Even AI", isOn: $voice).font(.headline)
                Footnote("Anyone with the glasses token can read or control these cards through Even AI while this board is live. Even handles the spoken exchange.")
                if payload.hasSlides {
                    Divider()
                    Toggle("Enable an audience screen", isOn: $audience).font(.headline)
                    Footnote("The separate audience code shares slide titles. Review each title for public display. Cues stay on the private display and your server.")
                }
            }.roundCard().disabled(busy)
            if let server = library.gateway {
                Text(server.host).font(.headline).textSelection(.enabled)
                Footnote("Send the reviewed titles, cards, pacing and checkmarks to this server. The board expires after one hour. You can end it sooner from Glasses. Share only material you have permission to use.")
                Button(busy ? "Starting…" : "Start on this server", systemImage: "play.fill") {
                    start(payload, server: server)
                }.buttonStyle(ActionStyle()).disabled(busy)
            } else {
                Button("Connect a bridge", systemImage: "link") { connecting = true }.buttonStyle(ActionStyle())
            }
        }
    }

    private func check(_ server: Gateway) {
        let session = library.display
        Task {
            do { try await session.check(server); checked = !live }
            catch { if session === library.display { message = error.localizedDescription } }
        }
    }

    private func start(_ payload: BoardPayload, server: Gateway) {
        var chosen = payload
        chosen.voice = voice
        chosen.audience = audience
        let session = library.display
        Task {
            do {
                try await session.start(chosen, server: server, reading: excerpt?.reading)
            } catch {
                if session === library.display { message = error.localizedDescription }
            }
        }
    }
}

private struct CardReview: View {
    let item: BoardPayload.Item
    var body: some View {
        List(item.cards.indices, id: \.self) { i in
            let card = item.cards[i]
            VStack(alignment: .leading, spacing: 8) {
                Kicker("Card \(i + 1)").foregroundStyle(Color.accentInk)
                if item.kind == .slides {
                    Text("Slide title").font(.caption.bold())
                    Text(card.other ?? "").font(.headline)
                    Text("Private cue").font(.caption.bold())
                }
                Text((card.done == true ? "✓ " : "") + card.text)
                if item.kind == .study { Text(card.other ?? "").foregroundStyle(Color.quiet) }
                if let time = card.seconds {
                    Label("\(time.formatted()) seconds", systemImage: "timer").font(.footnote)
                }
            }.padding(.vertical, 6)
        }.navigationTitle(item.title).navigationBarTitleDisplayMode(.inline)
    }
}

struct OnBoardButton: View {
    let tile: LensTile
    @State private var show = false
    var body: some View {
        Button(tile.mode == .slides ? "Present on two screens" : "Use on interactive board", systemImage: "eyeglasses") {
            show = true
        }.buttonStyle(ActionStyle(subtle: true)).sheet(isPresented: $show) { ShareBoard(only: tile) }
    }
}
