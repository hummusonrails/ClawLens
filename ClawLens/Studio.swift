import SwiftUI

struct Studio: View {
    @Environment(LibraryStore.self) private var library
    @State private var editing: LensBoard?
    @State private var tool: LensTile?
    @State private var creating = false
    @State private var remove: LensBoard?
    @State private var ordering = false
    @Environment(\.dynamicTypeSize) private var font
    var body: some View {
        Page(heading: "Studio") {
            HStack {
                Text("Your boards").font(.system(.title2, design: .rounded, weight: .bold)).foregroundStyle(Color.ink)
                Spacer()
                Button("New board", systemImage: "plus") { creating = true }.font(.subheadline.bold()).frame(minHeight: 44)
            }.padding(.vertical, -8)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                                     count: font.isAccessibilitySize ? 1 : 2), spacing: 12) {
                ForEach(library.workspace.boards) { board in
                    Button { editing = board } label: {
                        BoardPreview(board: board, active: library.workspace.active == board.id)
                    }.buttonStyle(.plain).accessibilityHint("Edit board")
                        .contextMenu {
                            Button("Use this board", systemImage: "checkmark") { choose(board) }
                            Button("Duplicate", systemImage: "plus.square.on.square") {
                                var copy = board
                                copy.id = UUID()
                                copy.title = String(board.title.prefix(33)) + " copy"
                                library.apply { $0.replace(copy) }
                            }
                            if library.workspace.boards.count > 1 {
                                Button("Delete board", systemImage: "trash", role: .destructive) { remove = board }
                            }
                        }
                }
            }
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Kicker("Customize tools").foregroundStyle(Color.accentInk)
                    Text(library.board.title).font(.system(.title, design: .rounded, weight: .bold)).foregroundStyle(Color.ink)
                }
                Spacer()
                Button("Arrange", systemImage: "arrow.up.arrow.down") { editing = library.board }
                    .font(.subheadline.bold()).frame(minHeight: 44)
            }
            VStack(spacing: 9) {
                ForEach(library.board.tiles, id: \.self) { id in
                    if let item = library.workspace.tile(id) {
                        Button { tool = item } label: {
                            RowLink(title: item.title,
                                    detail: library.board.hidden.contains(id) ? "Hidden on this board" :
                                        item.isAgentFirst ? "Request & agent" : item.hint,
                                    symbol: item.icon, tone: item.shade.color, tail: "slider.horizontal.3")
                        }.buttonStyle(.plain)
                    }
                }
            }
            Button("All tools", systemImage: "square.stack") { library.tab = 4 }.buttonStyle(ActionStyle(subtle: true))
            Button("Reorder boards") { ordering = true }.frame(minHeight: 44)
            Footnote("Tools are shared across boards. Duplicate a tool in the library to customize it separately.", symbol: "square.on.square")
        }
        .sheet(isPresented: $creating) { NewBoard() }
        .sheet(item: $editing) { item in BoardEditor(board: item) }
        .sheet(item: $tool) { item in ToolEditor(tile: item) }
        .sheet(isPresented: $ordering) { OrderBoards(boards: library.workspace.boards) }
        .alert("Delete board?", isPresented: .init(get: { remove != nil }, set: { if !$0 { remove = nil } }),
               presenting: remove) { board in
            Button("Delete board", role: .destructive) { library.apply { $0.removeBoard(board.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { item in Text("“\(item.title)” will be removed. Its tools and saved notes will stay in the library.") }
    }

    private func choose(_ board: LensBoard) {
        library.selectBoard(board.id)
        library.path = []
        library.tab = 0
    }
}

struct BoardPreview: View {
    let board: LensBoard
    var active = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: board.icon).font(.system(size: 18, weight: .semibold))
                    .frame(width: 36, height: 36).background(.black.opacity(0.36), in: Circle()).accessibilityHidden(true)
                Spacer()
                if active {
                    Image(systemName: "checkmark.circle.fill").font(.title2).symbolRenderingMode(.palette)
                        .foregroundStyle(Color.pine, Color.dew).accessibilityLabel("Active board")
                }
            }
            Spacer(minLength: 12)
            Text(board.title).font(.system(.headline, design: .rounded, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
            Text("\(board.visible.count) visible").font(.subheadline)
        }.padding(15).frame(maxWidth: .infinity, minHeight: 142, alignment: .leading)
            .foregroundStyle(.white).multilineTextAlignment(.leading)
            .background { Skyline(style: board.backdrop) }.clipShape(RoundedRectangle(cornerRadius: 23))
            .accessibilityElement(children: .combine)
    }
}

struct NewBoard: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var proposed: LensBoard?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Start from a preset or a blank board. You can change everything later.").foregroundStyle(Color.quiet)
                    ForEach(BoardPreset.allCases) { option in
                        let board = option.make(using: library.workspace.tiles)
                        Button { proposed = board } label: {
                            RowLink(title: option.rawValue, detail: board.tiles.isEmpty ? "Choose every tool" :
                                        library.workspace.visible(on: board).prefix(3).map(\.title).joined(separator: " · "),
                                    symbol: board.icon, tone: Shade.defaultFor(option.defaults.2.first ?? .custom).color)
                        }.buttonStyle(.plain)
                    }
                }.padding()
            }.background(Color.canvas).navigationTitle("New board").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                .sheet(item: $proposed) { item in BoardEditor(board: item, creating: true) { dismiss() } }
        }
    }
}

private struct OrderBoards: View {
    @State var boards: [LensBoard]
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?
    var body: some View {
        NavigationStack {
            List {
                ForEach(boards) { b in Label(b.title, systemImage: b.icon) }
                    .onMove { from, to in boards.move(fromOffsets: from, toOffset: to) }
            }.environment(\.editMode, .constant(.active)).navigationTitle("Board order")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            do { try library.change { $0.boards = boards }; dismiss() }
                            catch { message = error.localizedDescription }
                        }
                    }
                }.problem($message)
        }
    }
}
