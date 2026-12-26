import SwiftUI

struct Notebook: View {
    let tile: LensTile
    let onSuggest: ((String) -> Void)?
    @Environment(LibraryStore.self) private var library
    @State private var writing: LensNote?
    @State private var removing: LensNote?
    @State private var message: String?
    @State private var search = ""
    @State private var showAgent = false
    var body: some View {
        let results = tile.notes.filter { search.cleaned.isEmpty || $0.text.localizedCaseInsensitiveContains(search.cleaned) }
        VStack(alignment: .leading, spacing: 15) {
            if tile.mode == .notes {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Kicker(tile.kind == .meetingNotes ? "With consent" : "On this iPhone")
                        Spacer()
                        Image(systemName: "lock").accessibilityHidden(true)
                    }
                    Text(tile.kind == .meetingNotes ? "Keep the decisions." : "Catch a thought.")
                        .font(.system(.title, design: .rounded, weight: .bold))
                    if tile.allowSpeech {
                        Text("Type or dictate. Review before saving.").font(.subheadline)
                    }
                }.foregroundStyle(Color.pine).padding(22)
                    .background(LinearGradient(colors: [tile.shade.color, .dew],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 26))
            }
            Button(tile.mode == .scout ? "Log a find" : "New note", systemImage: "square.and.pencil") {
                writing = LensNote(text: "")
            }.buttonStyle(ActionStyle())
            if tile.notes.count > 2 || !search.isEmpty {
                TextField("Find in notes", text: $search).padding(15).background(Color.card, in: RoundedRectangle(cornerRadius: 18))
            }
            if !tile.notes.isEmpty {
                Kicker("Saved · \(results.count)").foregroundStyle(Color.quiet)
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(results) { note in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(note.date, format: .dateTime.month().day().hour().minute()).foregroundStyle(Color.quiet)
                                    .font(.footnote)
                                Spacer()
                                Menu {
                                    Button("Edit note", systemImage: "pencil") { writing = note }
                                    Button("View on G2", systemImage: "eyeglasses") { library.show(note.text, titled: tile.title) }
                                    if let onSuggest {
                                        Button("Draft OpenClaw request", systemImage: "waveform") {
                                            onSuggest(note.text)
                                            showAgent = true
                                        }
                                    }
                                    Button("Delete note", systemImage: "trash", role: .destructive) { removing = note }
                                } label: {
                                    Image(systemName: "ellipsis").font(.headline).frame(width: 44, height: 44)
                                }.accessibilityLabel("Note options")
                            }.padding(.vertical, -7)
                            Text(note.text).textSelection(.enabled).lineSpacing(3)
                        }.roundCard()
                    }
                }
            }
            Footnote("Saved here only. Use the note menu to share a particular entry.")
        }.sheet(item: $writing) { note in
            NoteEditor(tile: tile, source: note)
        }
        .alert("Request ready", isPresented: $showAgent) {
            Button("OK") {}
        } message: { Text("Review the request below the notebook. Nothing has been sent.") }
        .alert("Delete this note?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
               presenting: removing) { note in
            Button("Delete note", role: .destructive) {
                do { try library.update(tile) { $0.notes.removeAll { $0.id == note.id } } }
                catch { message = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("This can’t be undone.") }
        .problem($message)
    }
}

private struct NoteEditor: View {
    let tile: LensTile
    let source: LensNote
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var discard = false
    @State private var message: String?
    init(tile: LensTile, source: LensNote) {
        self.tile = tile
        self.source = source
        _text = State(initialValue: source.text)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Write a note", text: $text, axis: .vertical).lineLimit(5...30)
                    if tile.allowSpeech { DictateButton(text: $text, meeting: tile.kind == .meetingNotes) }
                } footer: {
                    Text("The note stays in this notebook on your iPhone. Up to 16 KB.")
                }
            }.navigationTitle(tile.title).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { if text != source.text { discard = true } else { dismiss() } }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            var note = source
                            note.text = text.cleaned
                            do {
                                try library.update(tile) { target in
                                    target.notes.removeAll { $0.id == note.id }
                                    target.notes.insert(note, at: 0)
                                }
                                dismiss()
                            } catch { message = error.localizedDescription }
                        }.disabled(text.cleaned.isEmpty || text.utf8.count > 16_000)
                    }
                }
                .interactiveDismissDisabled(text != source.text)
                .alert("Discard changes?", isPresented: $discard) {
                    Button("Discard", role: .destructive) { dismiss() }
                    Button("Keep writing", role: .cancel) {}
                }
                .problem($message)
        }
    }
}

struct StudyPanel: View {
    let tile: LensTile
    @Environment(LibraryStore.self) private var library
    @State private var back = false
    @State private var message: String?
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        let lines = tile.lines
        let index = min(max(0, tile.position), lines.count - 1)
        let words = lines[index].pair
        VStack(alignment: .leading, spacing: 16) {
            Button { back.toggle() } label: {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Kicker(back ? "Answer" : "Prompt")
                        Spacer()
                        Text("\(index+1) / \(lines.count)").font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                    Spacer(minLength: 16)
                    Text(back ? words.1 : words.0)
                        .font(.system(.largeTitle, design: .serif, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                    Spacer(minLength: 16)
                    Label("Tap to turn", systemImage: "arrow.triangle.2.circlepath").font(.headline)
                }.padding(24).frame(maxWidth: .infinity, minHeight: 280, alignment: .leading)
                    .foregroundStyle(Color.pine)
                    .background(LinearGradient(colors: [back ? Color.dew : tile.shade.color, Color(hex: 0xf5ffe4)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 30))
            }.buttonStyle(.plain).accessibilityHint("Flip card")
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
            layout {
                Button("Previous") { move((index + lines.count - 1) % lines.count) }.buttonStyle(ActionStyle(subtle: true))
                Button("Next") { move((index + 1) % lines.count) }.buttonStyle(ActionStyle())
            }
            Button("Surprise me", systemImage: "shuffle") {
                if let value = lines.indices.filter({ $0 != index }).randomElement() { move(value) }
            }.disabled(lines.count < 2).frame(minHeight: 44)
            G2Button(text: lines.map { $0.pair.0 + "\n" + $0.pair.1 }.joined(separator: "\n\n"), title: tile.title)
        }.onChange(of: tile.text) { _, _ in back = false }
            .problem($message)
    }
    private func move(_ index: Int) {
        do { try library.update(tile) { $0.position = index }; back = false }
        catch { message = error.localizedDescription }
    }
}
