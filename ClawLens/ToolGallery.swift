import SwiftUI

struct ToolGallery: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.dynamicTypeSize) private var type
    @State private var query = ""
    @State private var selection: ToolGroup?
    @State private var editing: LensTile?
    @State private var creating: LensTile?
    @State private var deleting: LensTile?

    var body: some View {
        Page(heading: "Tools") {
            ToolSearch(query: $query, selection: $selection)
            let header = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            header {
                Kicker("Library · \(library.workspace.tiles.count)").foregroundStyle(Color.quiet)
                if !type.isAccessibilitySize { Spacer() }
                Menu {
                    ForEach([ToolKind.prompt, .secondOpinion, .custom, .quickNote, .steps, .focus, .flashcards, .script, .slides]) { kind in
                        Button(kind.template.title, systemImage: kind.template.icon) { creating = LensTile(kind) }
                    }
                } label: {
                    Label("New tool", systemImage: "plus").font(.subheadline.bold()).frame(minHeight: 44)
                }
            }.padding(.vertical, type.isAccessibilitySize ? 0 : -9)
            let matches = filtered(library.workspace.tiles, selection, query)
            if matches.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(ToolGroup.allCases, id: \.self) { group in
                        let tools = matches.filter { $0.group == group }
                        if !tools.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(group.rawValue).font(.system(.title2, design: .rounded, weight: .bold))
                                    .foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                                ForEach(tools) { tool in row(tool) }
                            }
                        }
                    }
                }
            }
        }
        .sheet(item: $editing) { item in ToolEditor(tile: item) }
        .sheet(item: $creating) { item in ToolEditor(tile: item, creating: true) }
        .alert("Delete this copy?", isPresented: .init(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { tile in
            Button("Delete tool", role: .destructive) { library.apply { $0.removeTool(tile.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { item in Text("“\(item.title)” and its notes will be removed from all boards. This can’t be undone.") }
    }

    private func row(_ tool: LensTile) -> some View {
        let pinned = library.board.visible.contains(tool.id)
        return HStack(spacing: 4) {
            Button { library.open(tool) } label: {
                HStack(spacing: 12) {
                    if !type.isAccessibilitySize { ToolGlyph(symbol: tool.icon, tone: tool.shade) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tool.title).font(.system(.headline, design: .rounded, weight: .bold)).foregroundStyle(Color.ink)
                        if tool.showHints && !tool.hint.isEmpty {
                            Text(tool.hint).font(.subheadline).foregroundStyle(Color.quiet)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle()).multilineTextAlignment(.leading)
            }.buttonStyle(.plain)
            Menu {
                if pinned {
                    Button("Remove from \(library.board.title)", systemImage: "pin.slash") {
                        library.apply { model in
                            var board = model.current
                            board.remove(tool.id)
                            model.replace(board)
                        }
                    }
                } else {
                    Button("Pin to \(library.board.title)", systemImage: "pin") { library.pin(tool) }
                }
                Button("Customize", systemImage: "slider.horizontal.3") { editing = tool }
                Button("Duplicate", systemImage: "plus.square.on.square") { creating = tool.copy() }
                if library.workspace.original(tool.kind)?.id != tool.id {
                    Button("Delete copy", systemImage: "trash", role: .destructive) { deleting = tool }
                }
            } label: {
                Image(systemName: "ellipsis").font(.headline)
                    .frame(width: 44, height: 48).contentShape(Rectangle())
            }.accessibilityLabel("Options for \(tool.title)").accessibilityValue(pinned ? "Pinned" : "Unpinned")
        }.padding(.leading, 14).padding(.trailing, 5).padding(.vertical, 13)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 22))
    }
}

private func filtered(_ tiles: [LensTile], _ group: ToolGroup?, _ query: String) -> [LensTile] {
    tiles.filter { tile in
        (group == nil || tile.group == group) && (query.cleaned.isEmpty ||
            [tile.title, tile.kind.template.title, tile.group.rawValue, tile.hint,
             tile.kind == .secondOpinion ? AssistantChoice.allCases.map { $0.rawValue }.joined(separator: " ") : ""].joined(separator: " ")
            .localizedCaseInsensitiveContains(query.cleaned))
    }
}

private struct ToolSearch: View {
    @Binding var query: String
    @Binding var selection: ToolGroup?
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet)
                TextField("Find a tool", text: $query).autocorrectionDisabled()
                if !query.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { query = "" }.labelStyle(.iconOnly)
                        .frame(width: 44, height: 44)
                }
            }.padding(.horizontal, 18).frame(minHeight: 54)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 18))
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    filterButton(nil)
                    ForEach(ToolGroup.allCases, id: \.self) { group in filterButton(group) }
                }
            }.scrollIndicators(.hidden)
        }
    }
    private func filterButton(_ group: ToolGroup?) -> some View {
        Button(group?.rawValue ?? "All") { selection = group }
            .font(.subheadline.bold()).padding(.horizontal, 17).frame(minHeight: 44)
            .foregroundStyle(group == selection ? Color.canvas : Color.ink)
            .background(group == selection ? Color.ink : Color.card, in: Capsule())
            .accessibilityAddTraits(group == selection ? [.isSelected] : [])
    }
}

struct PinTools: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var filter: ToolGroup?
    @State private var selected = Set<UUID>()
    @State private var message: String?
    var included: Set<UUID>?
    var onSelect: (([UUID]) -> Void)?

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                ToolSearch(query: $query, selection: $filter).padding(.horizontal)
                let occupied = included ?? Set(library.board.visible)
                let options = filtered(library.workspace.tiles, filter, query).filter { !occupied.contains($0.id) }
                if options.isEmpty {
                    ContentUnavailableView("No more tools here", systemImage: "checkmark.circle",
                                           description: Text("Select a different category or create a copy in Tools."))
                } else {
                    List(options) { tile in
                        Button {
                            if selected.contains(tile.id) { selected.remove(tile.id) }
                            else { selected.insert(tile.id) }
                        } label: {
                            HStack {
                                ToolGlyph(symbol: tile.icon, tone: tile.shade, side: 40)
                                Text(tile.title).foregroundStyle(Color.ink)
                                Spacer()
                                Image(systemName: selected.contains(tile.id) ? "checkmark.circle.fill" : "circle")
                            }.contentShape(Rectangle())
                        }.accessibilityAddTraits(selected.contains(tile.id) ? [.isSelected] : [])
                    }.scrollContentBackground(.hidden)
                }
            }.background(Color.canvas).navigationTitle("Add tools").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(selected.isEmpty ? "Add" : "Add \(selected.count)") {
                            let items = library.workspace.tiles.filter { selected.contains($0.id) }
                            do {
                                if let onSelect { onSelect(items.map(\.id)) }
                                else { try library.change { space in for item in items { space.replace(item, pin: true) } } }
                                dismiss()
                            } catch { message = error.localizedDescription }
                        }.disabled(selected.isEmpty)
                    }
                }.problem($message)
        }
    }
}
