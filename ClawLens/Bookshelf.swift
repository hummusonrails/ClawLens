import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct Bookshelf: View {
    @Environment(\.shortPage) private var short
    @Environment(\.dynamicTypeSize) private var size
    @Environment(LibraryStore.self) private var library
    @State private var selection: [PhotosPickerItem] = []
    @State private var chooseFile = false
    @State private var addingBook = false
    @State private var showGuide = false
    @State private var addAfterGuide = false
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
            if library.shelf.isEmpty { addBook }
            Button { library.read(featured) } label: { cover }.buttonStyle(.plain)
                .accessibilityIdentifier("featured-reading")
            if !library.shelf.isEmpty { addBook }
            VStack(alignment: .leading, spacing: 14) {
                sectionTitle("Other ways to read")
                let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    PhotosPicker(selection: $selection, maxSelectionCount: ReadingDraft.photoLimit,
                                 selectionBehavior: .ordered, matching: .images) {
                        addTile("Photos", "text.viewfinder", .apricot)
                    }.accessibilityHint("Read text in selected page images")
                    Button { pick(book: false) } label: { addTile("PDF & text", "folder", .glow) }
                        .accessibilityHint("Open a PDF or text file")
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
        .sheet(isPresented: $showGuide, onDismiss: {
            guard addAfterGuide else { return }
            addAfterGuide = false
            if library.tab == 0, library.session == nil { pick(book: true) }
        }) {
            EbookGuide { addAfterGuide = true; showGuide = false }
        }
        .fileImporter(isPresented: $chooseFile, allowedContentTypes: addingBook ? [.epub] : Importer.types) { result in
            guard case let .success(url) = result else { message = "Couldn’t open the selected file."; return }
            importing(addingBook ? "Adding book" : "Opening document", saveBook: addingBook) {
                .init(reading: try await Importer.document(url))
            }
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
            addAfterGuide = false
            showGuide = false
            chooseFile = false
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
              !chooseFile, !showGuide, remove == nil,
              UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .allSatisfy({ $0.keyWindow?.rootViewController?.presentedViewController == nil }) else { return }
        library.review(item)
        library.incoming = nil
    }

    private func pick(book: Bool) {
        addingBook = book
        chooseFile = true
    }

    private var addBook: some View {
        VStack(alignment: .leading, spacing: 12) {
            if library.shelf.isEmpty {
                sectionTitle("Bring your own book")
            }
            Text("Choose a DRM-free .epub file. ClawLens saves the text and your place on this iPhone.")
                .font(.subheadline).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            Button("Add EPUB from Files", systemImage: "book.closed.fill") { pick(book: true) }
                .buttonStyle(ActionStyle())
            Button("Which ebooks work?", systemImage: "questionmark.circle") { showGuide = true }
                .font(.subheadline.bold()).foregroundStyle(Color.accentInk)
                .frame(maxWidth: .infinity, minHeight: 44)
        }.roundCard()
    }

    private func detail(_ entry: Reading) -> String {
        let info = [entry.author, entry.chapter?.title].compactMap { $0 }.joined(separator: "  ·  ")
        return info.isEmpty ? "\(entry.minutes) min read  ·  \(entry.source.rawValue)" : info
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
                    Text(detail(featured))
                        .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.8))
                        .lineLimit(size.isAccessibilitySize ? nil : 3)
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
            RowLink(title: entry.title, detail: detail(entry),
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
    private func importing(_ status: String, saveBook: Bool = false,
                           operation work: @escaping @MainActor () async throws -> LibraryStore.Session) {
        guard operation == nil else { return }
        busy = status
        let generation = library.importID
        operation = Task { @MainActor in
            defer { busy = ""; operation = nil }
            do {
                var result = try await work()
                try Task.checkCancellation()
                guard library.importID == generation, library.session == nil, library.tab == 0 else { return }
                if saveBook, let reading = result.reading { result.reading = try library.addBook(reading) }
                library.session = result
            } catch is CancellationError {} catch let problem as ReadingError { message = problem.localizedDescription }
            catch { message = "Couldn’t read this item. Make sure it’s downloaded and accessible." }
        }
    }
}

private struct EbookGuide: View {
    @Environment(\.dismiss) private var dismiss
    let add: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Look for a DRM-free EPUB").font(.system(.title, design: .rounded, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("Check the exact edition. You need a book you can download as an .epub file and open in other readers.")
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Kobo", systemImage: "book.closed").font(.headline).accessibilityAddTraits(.isHeader)
                        Text("Under Download options, look for **EPUB 2 (DRM-Free)** or **EPUB 3 (DRM-Free)**.")
                        Text("In your web library, open **My Books → Actions → Download**, then choose **Download file**.")
                    }.roundCard()
                    VStack(alignment: .leading, spacing: 12) {
                        Label("eBooks.com", systemImage: "books.vertical").font(.headline).accessibilityAddTraits(.isHeader)
                        Text("Check **About this Ebook → File formats**. EPUB should say **drm free** or **drm free, digitally watermarked**.")
                        Text("In **My Bookshelf**, select the title and download the EPUB.")
                    }.roundCard()
                    Footnote("An .acsm file is a license. Adobe DRM, protected EPUBs and books that stay inside an app like Kindle won’t open here. Other publishers’ DRM-free EPUBs work too.")
                    Text("From Downloads to your shelf").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Steps(items: [
                        "Save the file in Files. On a computer, put it in iCloud Drive to reach it on your iPhone.",
                        "Tap Add EPUB from Files. For a Safari download, look in Browse → iCloud Drive → Downloads or On My iPhone → Downloads.",
                        "Choose the .epub. Tap Chapters to pick your place, then Use on G2 to read on your glasses."
                    ])
                    Footnote("ClawLens keeps the text and your place on this iPhone. It skips illustrations and supports up to 3 MB of book text. Keep the original file separately.")
                    Button("Add EPUB from Files", systemImage: "folder") { add() }.buttonStyle(ActionStyle())
                }.padding(20)
            }.background(Color.canvas.ignoresSafeArea()).navigationTitle("Which ebooks work?")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        }
    }
}
