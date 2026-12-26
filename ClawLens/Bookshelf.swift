import SwiftUI
import PhotosUI

struct Bookshelf: View {
    @Environment(\.shortPage) private var short
    @Environment(\.dynamicTypeSize) private var size
    @Environment(LibraryStore.self) private var library
    @State private var selection: [PhotosPickerItem] = []
    @State private var chooseFile = false
    @State private var busy = ""
    @State private var operation: Task<Void, Never>?
    @State private var message: String?
    @State private var remove: Reading?

    var featured: Reading { library.shelf.first ?? .blueHour }
    var body: some View {
        Page(heading: library.books.title) {
            if library.incoming != nil {
                Button("Review incoming scan", systemImage: "text.viewfinder") { acceptPage() }
                    .buttonStyle(ActionStyle())
            }
            Button { library.read(featured) } label: { cover }.buttonStyle(.plain)
                .accessibilityIdentifier("featured-reading")
            VStack(alignment: .leading, spacing: 14) {
                sectionTitle("Add a reading")
                let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    PhotosPicker(selection: $selection, maxSelectionCount: ReadingDraft.photoLimit,
                                 selectionBehavior: .ordered, matching: .images) {
                        addTile("Photos", "text.viewfinder", .apricot)
                    }.accessibilityHint("Read text in selected page images")
                    Button { chooseFile = true } label: { addTile("Files", "folder", .glow) }
                        .accessibilityHint("Open an EPUB, PDF or text file")
                    Button { library.review() } label: { addTile("Write", "square.and.pencil", .dew) }
                        .accessibilityHint("Paste or type a reading")
                }.buttonStyle(.plain)
            }
            VStack(alignment: .leading, spacing: 14) {
                sectionTitle(library.shelf.isEmpty ? "Field notes" : "Your shelf")
                ForEach(library.shelf) { entry in
                    bookRow(entry).contextMenu {
                        Button("Remove from shelf", systemImage: "trash", role: .destructive) { remove = entry }
                    }
                }
                if !library.shelf.isEmpty && [Reading.blueHour, .fieldGuide].contains(where: { sample in
                    !library.shelf.contains(where: { $0.id == sample.id })
                }) {
                    sectionTitle("Field notes")
                    if !library.shelf.contains(where: { $0.id == Reading.blueHour.id }) { bookRow(.blueHour) }
                }
                if !library.shelf.contains(where: { $0.id == Reading.fieldGuide.id }) { bookRow(.fieldGuide) }
                Footnote("Photos and documents are read on this iPhone. You choose what to save or share.")
                    .padding(.horizontal, 6).padding(.top, 2)
            }
        }
        .allowsHitTesting(busy.isEmpty).accessibilityHidden(!busy.isEmpty)
        .overlay { if !busy.isEmpty { loading } }
        .fileImporter(isPresented: $chooseFile, allowedContentTypes: Importer.types) { result in
            guard case let .success(url) = result else { message = "Couldn’t open the selected file."; return }
            importing("Opening document") { .init(reading: try await Importer.document(url)) }
        }
        .onChange(of: selection) { _, photos in
            guard !photos.isEmpty else { return }
            selection = []
            importing("Scanning pages") {
                var pages: [String] = []
                var bytes = 0
                for (i, photo) in photos.enumerated() {
                    try Task.checkCancellation()
                    busy = "Reading page \(i + 1) of \(photos.count)"
                    do {
                        guard let data = try await photo.loadTransferable(type: Data.self) else { throw ReadingError.unreadable }
                        let text = try await Importer.scan(data)
                        pages.append(text)
                        bytes += text.utf8.count
                    } catch is CancellationError { throw CancellationError() }
                    catch { pages.append("") }
                    guard bytes <= Reading.byteLimit else { throw ReadingError.tooLarge }
                }
                return .init(draft: try ReadingDraft(scans: pages))
            }
        }
        .onChange(of: library.tab) { _, tab in if tab != 0 { operation?.cancel() } }
        .onChange(of: library.incoming?.id, initial: true) { _, _ in acceptPage() }
        .onChange(of: library.importID) { _, _ in
            operation?.cancel()
            remove = nil
            selection = []
        }
        .problem($message)
        .confirmationDialog("Remove this saved reading?", isPresented: .init(get: { remove != nil }, set: {
            if !$0 { remove = nil }
        }), titleVisibility: .visible, presenting: remove) { reading in
            Button("Remove from shelf", role: .destructive) {
                do { try library.forget(reading.id) } catch { message = error.localizedDescription }
            }
        }
    }

    private func acceptPage() {
        guard let item = library.incoming, library.session == nil, operation == nil,
              !chooseFile, remove == nil,
              UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .allSatisfy({ $0.keyWindow?.rootViewController?.presentedViewController == nil }) else { return }
        library.review(item)
        library.incoming = nil
    }

    private func sectionTitle(_ name: String) -> some View {
        Text(name).font(.system(.title2, design: .rounded, weight: .bold)).tracking(-0.5)
            .foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
    }
    private func addTile(_ title: String, _ icon: String, _ tint: Color) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 10))
        return layout {
            ZStack(alignment: .topTrailing) {
                Image(systemName: icon).font(.system(size: 25, weight: .medium))
                    .frame(width: 38, height: 34)
                Circle().fill(tint).frame(width: 10, height: 10).offset(x: 2, y: -1)
            }.accessibilityHidden(true)
            Text(title).font(.system(.subheadline, design: .rounded, weight: .semibold))
        }.foregroundStyle(Color.ink).padding(.vertical, 18).frame(maxWidth: .infinity)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 23))
            .contentShape(Rectangle())
    }
    private var cover: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                HStack(spacing: 7) {
                    Image(systemName: "book.pages").font(.footnote.bold()).accessibilityHidden(true)
                    Kicker(library.shelf.isEmpty ? "Sample" : "Continue")
                }.padding(.horizontal, 13).padding(.vertical, 9).background(.black.opacity(0.27), in: Capsule())
                Spacer()
            }
            Spacer(minLength: short ? 74 : 100)
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(featured.title).font(.system(.largeTitle, design: .serif, weight: .medium))
                        .tracking(-1.1).lineLimit(2).minimumScaleFactor(0.8)
                    Text("\(featured.minutes) min read  ·  \(featured.source.rawValue)")
                        .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.8))
                }
                if !size.isAccessibilitySize {
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right").font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color.pine).frame(width: 50, height: 50).background(Color.dew, in: Circle())
                        .accessibilityHidden(true)
                }
            }
        }.multilineTextAlignment(.leading).foregroundStyle(.white)
            .padding(22).frame(minHeight: short ? 244 : 282)
            .background {
                Nightfall()
                if size.isAccessibilitySize {
                    LinearGradient(colors: [.clear, Color(hex: 0x071729).opacity(0.85)], startPoint: .top, endPoint: .center)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 31))
            .shadow(color: Color(hex: 0x102650).opacity(0.11), radius: 10, y: 6)
            .accessibilityElement(children: .combine)
    }
    private func bookRow(_ entry: Reading) -> some View {
        Button { library.read(entry) } label: {
            RowLink(title: entry.title, detail: "\(entry.minutes) min read  ·  \(entry.source.rawValue)",
                    symbol: entry.source == .sample ? "location.north.line" : "bookmark",
                    tone: entry.source == .sample ? Color(hex: 0xffd7b0) : .dew)
        }.buttonStyle(.plain)
    }
    private var loading: some View {
        VStack(spacing: 20) {
            ProgressView().controlSize(.large)
            Text(busy).font(.headline)
            Button(role: .cancel) { operation?.cancel() } label: {
                Text("Cancel").frame(minWidth: 100, minHeight: 44).contentShape(Rectangle())
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.regularMaterial)
    }
    private func importing(_ status: String, operation work: @escaping @MainActor () async throws -> LibraryStore.Session) {
        guard operation == nil else { return }
        busy = status
        let generation = library.importID
        operation = Task { @MainActor in
            defer { busy = ""; operation = nil }
            do {
                let result = try await work()
                try Task.checkCancellation()
                guard library.importID == generation, library.session == nil, library.tab == 0 else { return }
                library.session = result
            } catch is CancellationError {} catch let problem as ReadingError { message = problem.localizedDescription }
            catch { message = "Couldn’t read this item. Make sure it’s downloaded and accessible." }
        }
    }
}
