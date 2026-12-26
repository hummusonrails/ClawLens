import SwiftUI

struct BoardEditor: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State var board: LensBoard
    var creating = false
    var afterSave: (() -> Void)?
    @State private var adding = false
    @State private var showIcon = false
    @State private var message: String?
    @State private var remove = false
    @State private var discard = false
    @State private var moving = false
    @State private var activate = false

    private var dirty: Bool { creating || library.workspace.boards.first(where: { $0.id == board.id }) != board }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        Button("Choose symbol", systemImage: board.icon) { showIcon = true }.labelStyle(.iconOnly)
                            .font(.title3).frame(width: 42, height: 44).buttonStyle(.borderless)
                        TextField("Board name", text: $board.title)
                    }
                    Picker("Background", selection: $board.backdrop) {
                        ForEach(Backdrop.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Picker("Layout", selection: $board.layout) {
                        ForEach(LayoutStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                    Toggle("Show descriptions", isOn: $board.showLabels)
                    Toggle("Featured card", isOn: $board.showBanner)
                    if board.showBanner && !board.visible.isEmpty {
                        Picker("On top", selection: $board.featured) {
                            Text("First visible tool").tag(UUID?.none)
                            ForEach(library.workspace.visible(on: board)) { tile in Text(tile.title).tag(Optional(tile.id)) }
                        }
                    }
                    if !creating && board.id != library.workspace.active {
                        Toggle("Use this board on save", isOn: $activate)
                    }
                }
                Section {
                    ForEach(board.tiles, id: \.self) { id in
                        if let item = library.workspace.tile(id) {
                            HStack(spacing: 10) {
                                ToolGlyph(symbol: item.icon, tone: item.shade, side: 36)
                                Text(item.title).foregroundStyle(board.hidden.contains(id) ? Color.quiet : Color.ink)
                                Spacer()
                                if !moving {
                                    let hidden = board.hidden.contains(id)
                                    Button {
                                        if hidden { board.hidden.remove(id) }
                                        else {
                                            board.hidden.insert(id)
                                            if id == board.featured { board.featured = nil }
                                        }
                                    } label: {
                                        Image(systemName: hidden ? "eye.slash" : "eye")
                                            .frame(width: 44, height: 44).contentShape(Rectangle())
                                    }.buttonStyle(.borderless)
                                        .accessibilityLabel((hidden ? "Show " : "Hide ") + item.title)
                                }
                            }.swipeActions {
                                Button("Remove", role: .destructive) { board.remove(id) }
                            }
                        }
                    }.onMove { from, to in board.tiles.move(fromOffsets: from, toOffset: to) }
                        .environment(\.editMode, .constant(moving ? .active : .inactive))
                    if !moving {
                        Button("Add tools", systemImage: "plus.circle") { adding = true }
                    }
                } header: {
                    HStack {
                        Text("Tools · \(board.visible.count) visible")
                        Spacer()
                        Button(moving ? "Finish" : "Reorder") { moving.toggle() }.disabled(board.tiles.count < 2)
                            .frame(minHeight: 44)
                    }.textCase(nil)
                } footer: {
                    Text("Hide tools with the eye, drag to reorder, or swipe left to remove. Your saved data stays in Tools.")
                }
                if !creating && library.workspace.boards.count > 1 {
                    Section { Button("Delete board", role: .destructive) { remove = true } }
                }
            }.environment(\.editMode, .constant(moving ? .active : .inactive))
                .navigationTitle(creating ? "New board" : "Edit board").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { if dirty { discard = true } else { dismiss() } }
                    }
                    ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
                }
                .sheet(isPresented: $adding) {
                    PinTools(included: Set(board.tiles)) { ids in board.tiles.append(contentsOf: ids) }
                }
                .sheet(isPresented: $showIcon) { SymbolPicker(value: $board.icon) }
                .alert("Delete board?", isPresented: $remove) {
                    Button("Delete board", role: .destructive) {
                        do { try library.change { $0.removeBoard(board.id) }; dismiss() }
                        catch { message = error.localizedDescription }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("The tools, notes and other boards will stay on this iPhone.") }
                .unsaved(dirty, show: $discard) { dismiss() }
                .problem($message)
        }
    }

    private func save() {
        board.title = board.title.cleaned
        do {
            try library.change { space in space.replace(board, activate: creating || activate) }
            dismiss()
            afterSave?()
        } catch { message = error.localizedDescription }
    }
}

struct ToolEditor: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var tile: LensTile
    private let original: LensTile
    private let creating: Bool
    @State private var pin = true
    @State private var reset = false
    @State private var discard = false
    @State private var message: String?
    @State private var showIcon = false
    @State private var actions: String
    @State private var replace = false

    init(tile: LensTile, creating: Bool = false) {
        _tile = State(initialValue: tile)
        _actions = State(initialValue: tile.followUps.joined(separator: "\n"))
        original = tile
        self.creating = creating
    }
    private var changed: Bool { tile != original || actions.cleanedLines != original.followUps }
    private var contentGuide: String {
        switch tile.mode {
        case .practice: "Each line is one pair. Separate the two sides with |."
        case .slides: "Write one slide per line. Put a | between the audience title and your private cue."
        case .cue: "One cue per line. Paste a script here or write your own. Empty lines are skipped."
        case .checklist, .scout: "One step per line. Editing this list resets checkmarks and keeps your notes."
        case .focus: "What will you work on? Changes to duration apply to the next session."
        default: "Write the text you’d like to keep close."
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                appearance
                if tile.usesText {
                    Section {
                        TextField("Content", text: $tile.text, axis: .vertical)
                            .lineLimit(2...18).accessibilityLabel("Tool content")
                    } header: { Text(tile.mode == .focus ? "Focus on" : "Content") } footer: {
                        Text(contentGuide + " Up to 1,000 lines and 120 KB.")
                    }
                }
                if tile.hasTimer { pace }
                if tile.mode == .books {
                    Section("Reading") {
                        Stepper("\(tile.readingSeconds) seconds per card", value: $tile.readingSeconds, in: 4...60, step: 2)
                        Picker("Type size", selection: $tile.readingSize) {
                            Text("Small").tag(0)
                            Text("Medium").tag(1)
                            Text("Large").tag(2)
                        }
                    }
                }
                if tile.hasRequest { server }
                if tile.canDictate {
                    Section { Toggle("Offer on-device dictation", isOn: $tile.allowSpeech) }
                }
                if creating {
                    Section { Toggle("Pin to \(library.board.title)", isOn: $pin) }
                } else {
                    Section {
                        Button("Restore defaults", role: .destructive) { reset = true }
                    } footer: {
                        Text("Changes apply to every board that uses this tool. Duplicate a tool in the library to keep a separate version.")
                    }
                }
            }.navigationTitle(creating ? "New tool" : "Customize tool").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { if changed { discard = true } else { dismiss() } }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            if original.text != tile.text && !original.completed.isEmpty { replace = true }
                            else { save() }
                        }
                    }
                }
                .sheet(isPresented: $showIcon) { SymbolPicker(value: $tile.icon) }
                .alert("Restore the original template?", isPresented: $reset) {
                    Button("Restore defaults", role: .destructive) {
                        var restored = LensTile(tile.kind)
                        restored.id = tile.id
                        restored.notes = tile.notes
                        restored.focus = tile.focus
                        tile = restored
                        actions = restored.followUps.joined(separator: "\n")
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("This replaces your settings and editable content when you save. Notes and any running timer are kept.") }
                .alert("Reset checkmarks?", isPresented: $replace) {
                    Button("Save and reset", role: .destructive, action: save)
                    Button("Cancel", role: .cancel) {}
                } message: { Text("The list changed. The new list will start unchecked.") }
                .unsaved(changed, show: $discard) { dismiss() }.problem($message)
        }
    }

    private var appearance: some View {
        Section {
            HStack(spacing: 12) {
                Button { showIcon = true } label: { ToolGlyph(symbol: tile.icon, tone: tile.shade) }
                    .buttonStyle(.borderless).accessibilityLabel("Change symbol")
                TextField("Tool name", text: $tile.title).font(.headline)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 3) {
                ForEach(Shade.allCases) { color in
                    Button {
                        tile.shade = color
                    } label: {
                        Circle().fill(color.color).frame(width: 35, height: 35)
                            .overlay { if color == tile.shade { Image(systemName: "checkmark").bold().foregroundStyle(Color.pine) } }
                            .frame(width: 44, height: 44)
                    }.buttonStyle(.borderless).accessibilityLabel(color.name)
                        .accessibilityAddTraits(color == tile.shade ? [.isSelected] : [])
                }
            }
            TextField("Description", text: $tile.hint, axis: .vertical).lineLimit(1...4)
            Toggle("Show description", isOn: $tile.showHints)
        } header: { Text(tile.kind.template.title) }
    }
    private var pace: some View {
        Section {
            if tile.mode != .focus {
                Picker("Pace", selection: $tile.pace) {
                    ForEach(CuePace.allCases) { choice in Text(choice.rawValue).tag(choice) }
                }
            }
            if tile.mode == .focus || tile.pace == .timed {
                Stepper("\(tile.minutes) min", value: $tile.minutes, in: 1...360)
                Picker("Preset", selection: $tile.minutes) {
                    let values = Array(Set([1,2,5,10,15,25,30,45,60,tile.minutes])).sorted()
                    ForEach(values, id: \.self) { value in Text("\(value) min").tag(value) }
                }
            }
            if tile.mode != .focus && tile.pace == .speech {
                Stepper("\(tile.wpm) words per minute", value: $tile.wpm, in: 60...300, step: 5)
            }
        } header: { Text("Timing") } footer: {
            if [.pitch, .improv].contains(tile.kind) && tile.pace == .timed {
                Text("With three cues, the middle cue gets half the time. Other lengths split time equally.")
            }
        }
    }
    private var server: some View {
        Group {
            Section {
                TextField("Starting request", text: $tile.request, axis: .vertical).lineLimit(3...12)
                    .accessibilityLabel("Starting request")
                if tile.kind != .secondOpinion {
                    TextField("Agent ID (optional)", text: $tile.agent)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                if tile.mode == .feed {
                    Stepper("Up to \(tile.itemCount) items", value: $tile.itemCount, in: 1...20)
                }
            } header: { Text(tile.kind == .secondOpinion ? "Second assistant" : "OpenClaw") } footer: {
                if tile.kind == .secondOpinion {
                    Text("Choose the destination when you open this tool. Duplicate it to set up another assistant. A copy starts without a destination.")
                } else {
                    Text("Describe the sources, filters and results you want. Leave the agent blank to use the server default you configured. The bridge supports its configured agent only. Keep secrets out of requests. Up to 6 KB.")
                }
            }
            Section {
                TextField("One follow-up per line", text: $actions, axis: .vertical).lineLimit(2...12)
            } header: { Text("Follow-ups") } footer: {
                Text("Up to 12 actions, one per line. Each opens an editable request for your review.")
            }
        }
    }

    private func save() {
        var copy = tile
        copy.title = copy.title.cleaned
        copy.hint = copy.hint.cleaned
        copy.agent = copy.agent.cleaned
        copy.followUps = actions.cleanedLines
        if copy.text != original.text { copy.completed = []; copy.position = 0 }
        do {
            if creating { try library.change { $0.replace(copy, pin: pin) } }
            else { try library.update(original) { $0 = copy } }
            dismiss()
        } catch { message = error.localizedDescription }
    }
}

private struct SymbolPicker: View {
    @Binding var value: String
    @Environment(\.dismiss) private var dismiss
    private let choices = ToolKind.allCases.map(\.template.icon) + [
        "sun.max", "hourglass", "leaf", "bookmark", "heart", "map", "location", "star", "airplane",
        "pencil", "graduationcap", "tray", "lightbulb", "globe", "laptopcomputer", "eyeglasses",
        "square.grid.2x2", "briefcase", "camera", "car", "figure.run", "music.note", "mic", "moon", "drop"
    ]
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 60))], spacing: 12) {
                    ForEach(choices, id: \.self) { symbol in
                        Button { value = symbol; dismiss() } label: {
                            ToolGlyph(symbol: symbol, tone: value == symbol ? .lime : .pearl, side: 56)
                        }.buttonStyle(.plain).accessibilityLabel(symbol.replacingOccurrences(of: ".", with: " "))
                    }
                }.padding()
            }.navigationTitle("Choose a symbol").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

private extension View {
    func unsaved(_ dirty: Bool, show: Binding<Bool>, discard: @escaping () -> Void) -> some View {
        interactiveDismissDisabled(dirty)
            .alert("Discard changes?", isPresented: show) {
                Button("Discard", role: .destructive, action: discard)
                Button("Keep editing", role: .cancel) {}
            }
    }
}
