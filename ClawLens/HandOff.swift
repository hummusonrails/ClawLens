import SwiftUI
import UniformTypeIdentifiers

struct HandOff: View {
    @Environment(\.dismiss) private var dismiss
    let reading: Reading
    let cards: [Reading.Card]
    let resume: (Int) -> Void
    @State private var parts: [String] = []
    @State private var fromHere = false
    @State private var preparedFrom: Bool?
    @State private var part = 0
    @State private var export = false
    @State private var exportAll = false
    @State private var notify = false
    @State private var board = false
    @State private var message: String?
    @State private var busy = false

    init(reading: Reading, cards: [Reading.Card], resume: @escaping (Int) -> Void) {
        self.reading = reading
        self.cards = cards
        self.resume = resume
        _fromHere = State(initialValue: reading.source == .book && reading.position > 0)
    }

    private var isBook: Bool { reading.source == .book }
    private func filename(_ index: Int) -> String {
        // File providers receive a display name, never a path from the EPUB.
        let safe = reading.title.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        let base = isBook && !safe.isEmpty && safe.utf8.count <= 160 ? safe : "Reading"
        return parts.count > 1 ? base + String(format: " - %02d of %02d", index + 1, parts.count) : base
    }

    private var interactive: some View {
        Button { board = true } label: {
            RowLink(title: "Interactive board", detail: isBook ? "Swipe or play from here with your bridge" : "Swipe from this card in Even Hub",
                    symbol: "rectangle.stack", tone: Shade.lilac.color)
        }.buttonStyle(.plain)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Read on G2").font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    if !isBook { interactive }
                    VStack(alignment: .leading, spacing: 16) {
                        Label("Even Teleprompt", systemImage: "text.alignleft").font(.title3.bold())
                            .labelStyle(AdaptiveLabel()).accessibilityAddTraits(.isHeader)
                        Text(isBook
                             ? "Save the text below. In Even → Teleprompt, import the file and choose Manual. Put your phone away and swipe your temple or ring to read."
                             : "Save a text file and import it in Even. Swipe your temple or ring to move through the full reading.")
                            .font(.subheadline).foregroundStyle(Color.quiet)
                        if reading.position > 0 {
                            Toggle(isBook ? "Start at my place" : "Start at card \(reading.position + 1)", isOn: $fromHere)
                                .font(.subheadline.bold())
                            if isBook && fromHere {
                                Text([reading.chapter?.title, "Card \(reading.position + 1)"].compactMap { $0 }.joined(separator: "  ·  "))
                                    .font(.subheadline).foregroundStyle(Color.accentInk)
                            }
                        }
                        if isBook && parts.count > 1 {
                            Text("Even has a script size limit. Save all \(parts.count) text files together, then import them in order, starting with part 01.")
                                .font(.subheadline).foregroundStyle(Color.quiet)
                            Button("Save all \(parts.count) parts to Files", systemImage: "square.and.arrow.up") { exportAll = true }
                                .buttonStyle(ActionStyle()).disabled(preparedFrom != fromHere)
                            DisclosureGroup("Save just one part") { singleExport }
                        } else {
                            singleExport
                        }
                        if isBook { Footnote("Even tracks its own position. To continue back here, use Chapters or search for a phrase.") }
                        NavigationLink { PromptGuide() } label: {
                            Label("How to import in Even", systemImage: "questionmark.circle")
                                .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }.roundCard()
                    if isBook { interactive }
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Kicker("Card \(reading.position+1)")
                            Spacer()
                            Image(systemName: "eyeglasses").accessibilityHidden(true)
                        }.foregroundStyle(Color.dew)
                        Text(cards[reading.position].text).font(.system(.title3, design: .serif)).lineSpacing(5)
                        Button {
                            notify = true
                        } label: { Label("Send as notification", systemImage: "bell") }
                            .buttonStyle(ActionStyle(lit: true)).disabled(busy)
                        Button {
                            copyLocally(cards[reading.position].text)
                            message = "Copied on this iPhone for 10 minutes."
                        } label: {
                            Text("Copy this card").font(.subheadline.bold()).foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                        }
                    }.padding(20).foregroundStyle(.white)
                        .background(Color.pine, in: RoundedRectangle(cornerRadius: 24))
                    NavigationLink { VoiceReader(cards: cards, start: reading.position, id: reading.id, resume: resume) } label: {
                        RowLink(title: "Voice reading", detail: "Use your own ClawLens bridge with Even AI.",
                                symbol: "waveform", tone: .apricot)
                    }
                    Footnote("Saving a file creates a separate copy. Check where you save it and review Even’s cloud backup settings before importing.")
                }.padding(20)
            }.background(Color.canvas.ignoresSafeArea())
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() }.tint(Color.ink) }
                .sheet(isPresented: $board) { ShareBoard(excerpt: .init(reading: reading, cards: cards, resume: resume)) }
                .fileExporter(isPresented: $export,
                              document: ScriptFile(parts.indices.contains(part) ? parts[part] : ""),
                              contentType: .plainText, defaultFilename: filename(part)) { result in
                    switch result {
                    case .success:
                        message = "In Even, open Teleprompt and import the saved text file. Choose Manual for swipe controls."
                    case .failure: message = "Couldn’t save the file. Check your storage and try again."
                    }
                }
                .fileExporter(isPresented: $exportAll, documents: parts.indices.map { i in
                    ScriptFile(parts[i], filename: filename(i) + ".txt")
                }, contentType: .plainText) { result in
                    switch result {
                    case .success(let urls) where urls.count == parts.count:
                        message = "In Even → Teleprompt, import part 01 and choose Manual. Switch to the next part when you reach the end."
                    default: message = "Couldn’t save every part. Check Files or save one part at a time."
                    }
                }
                .confirmationDialog("Send this card in 8 seconds?", isPresented: $notify, titleVisibility: .visible) {
                    Button("Send one notification") {
                        busy = true
                        Task {
                            defer { busy = false }
                            do {
                                try await Alerts.send(cards[reading.position].text)
                                message = "Scheduled. Switch away from ClawLens and check your notifications. Glasses delivery depends on Even settings."
                            } catch { message = error.localizedDescription }
                        }
                    }
                } message: {
                    Text("The text may be visible on your lock screen, glasses and other devices. It replaces any pending ClawLens alert.")
                }
                .problem($message)
                .task(id: fromHere) {
                    guard preparedFrom != fromHere else { return }
                    preparedFrom = nil
                    part = 0
                    parts = []
                    let mode = fromHere
                    let item = reading
                    let first = mode ? cards[item.position] : nil
                    do {
                        let scripts = try await Task.detached { try item.scripts(from: first) }.value
                        guard !Task.isCancelled, mode == fromHere else { return }
                        parts = scripts
                        preparedFrom = mode
                    } catch { if !Task.isCancelled { message = error.localizedDescription } }
                }
        }
    }
    @ViewBuilder private var singleExport: some View {
        if parts.count > 1 {
            Picker("Section", selection: $part) {
                ForEach(parts.indices, id: \.self) { i in
                    Text("Part \(i+1) of \(parts.count)").tag(i)
                }
            }
            if !isBook { Text("Save one part at a time to fit Even’s script limit.").font(.footnote) }
        }
        Button { export = true } label: { Label("Save text to Files", systemImage: "square.and.arrow.up") }
            .buttonStyle(ActionStyle()).disabled(parts.isEmpty || preparedFrom != fromHere)
    }
}

struct VoiceReader: View {
    @Environment(LibraryStore.self) private var library
    let cards: [Reading.Card]
    let start: Int
    let id: UUID
    let resume: (Int) -> Void
    @State private var confirm = false
    @State private var maximum = 25
    @State private var message: String?
    @State private var connect = false
    private var count: Int { min(maximum, cards.count - start) }
    private var options: [Int] {
        let available = min(500, cards.count - start)
        return [1, 5, 25, 100].filter { $0 < available } + [available]
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Turn a page by voice.").font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("The optional bridge runs on a server you control. Connect it as a Custom agent in Even first.")
                NavigationLink { AgentGuide() } label: {
                    RowLink(title: "Set up Even AI", detail: "Two separate access tokens", symbol: "eyeglasses")
                }
                if let server = library.gateway {
                    if let previous = library.voice, previous.reading == id {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Pick up where you left off").font(.headline)
                            Text("Check your place on the bridge before ending the reading. This moves the phone to the same card.")
                                .font(.subheadline)
                            Button("Resume on iPhone", systemImage: "bookmark") {
                                update(server, .resume(previous, id, cards.count))
                            }.buttonStyle(ActionStyle()).disabled(library.voiceBusy)
                        }.roundCard()
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        Kicker(count == 1 ? "Card \(start+1)" : "Cards \(start+1)–\(start+count)")
                        Text(server.host).font(.headline)
                        if options.count > 1 {
                            Picker("Cards to send", selection: Binding(
                                get: { count },
                                set: { maximum = $0 }
                            )) {
                                ForEach(options, id: \.self) { size in
                                    Text(size == 1 ? "This card only" : "\(size) cards").tag(size)
                                }
                            }.pickerStyle(.menu).disabled(library.voiceBusy)
                        }
                        Text("Starting sends this selection to your bridge and replaces its last reading. The bridge keeps it in memory for up to one hour. Even receives each card it requests. Anyone with your glasses token can read it.")
                        Text("While reading, say “read page”, “next page”, “previous page” or “end reading”. Questions from Even are paused until you finish.")
                    }.roundCard()
                    Button("Start voice reading") { confirm = true }.buttonStyle(ActionStyle()).disabled(library.voiceBusy)
                    EndVoiceReading(server: server).buttonStyle(ActionStyle(subtle: true))
                    if library.voiceBusy { ProgressView() }
                } else {
                    Button("Connect a server") { connect = true }.buttonStyle(ActionStyle())
                }
                Footnote("Use the bridge’s phone token here. Never put an OpenClaw owner token in Even.")
            }.padding(20)
        }.background(Color.canvas.ignoresSafeArea()).navigationTitle("Voice reading").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $connect) { ConnectionForm() }
            .confirmationDialog("Replace the reading on \(library.gateway?.host ?? "your bridge")?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Send and start") {
                    if let server = library.gateway {
                        update(server, .start(cards[start..<(start + count)].map(\.text), id, start))
                    }
                }
            } message: {
                Text(count == 1 ? "Send card \(start+1) only." : "Send cards \(start+1) through \(start+count).")
            }
            .problem($message)
    }
    private func update(_ gateway: Gateway, _ action: LibraryStore.VoiceAction) {
        Task {
            do {
                if let position = try await library.voiceAction(action, server: gateway) {
                    resume(position)
                } else {
                    message = "Ready. Open your Custom agent on G2 and say “read page”. To pick up here later, tap Resume on iPhone before ending the voice reading."
                }
            } catch { message = error.localizedDescription }
        }
    }
}

struct EndVoiceReading: View {
    @Environment(LibraryStore.self) private var library
    let server: Gateway
    @State private var message: String?
    @State private var confirm = false
    var body: some View {
        Button("End and clear on bridge") { confirm = true }
            .disabled(library.voiceBusy)
            .confirmationDialog("End voice reading on \(server.host)?", isPresented: $confirm, titleVisibility: .visible) {
                Button("End reading", role: .destructive) { clear() }
            } message: {
                Text("This removes the current selection and its position from your bridge. Copies in Even are separate.")
            }
            .problem($message)
    }
    private func clear() {
        Task {
            do {
                try await library.voiceAction(.clear, server: server)
                message = "The bridge cleared its reading. OpenClaw questions are available again."
            } catch { message = error.localizedDescription }
        }
    }
}

struct PromptGuide: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("A whole script on your glasses").font(.system(.title, design: .rounded, weight: .bold))
                Steps(items: [
                    "Open a reading, tap Use on G2 and save the text to Files. For a long book, start with part one.",
                    "In the Even app, open Teleprompt. Add a new script and import your saved .txt file.",
                    "Choose Manual and start. Swipe on a temple or your ring to move through the text. For automatic movement, choose Auto.",
                    "When you finish a part, import the next one the same way."
                ]).roundCard()
                Footnote("Even manages scripts after import. Review Settings → Privacy → Cloud backup in Even before importing sensitive text.")
                Link("Even Teleprompt guide ↗", destination: URL(string: "https://support.evenrealities.com/hc/en-us/articles/14273863878415-Teleprompt")!)
            }.padding(20)
        }.background(Color.canvas.ignoresSafeArea()).navigationTitle("Teleprompt").navigationBarTitleDisplayMode(.inline)
    }
}
