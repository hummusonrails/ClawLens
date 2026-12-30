import SwiftUI

struct Reader: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var size
    private var seconds: Int { library.books.readingSeconds }
    private var typeSize: Int { library.books.readingSize }
    @State private var reading: Reading
    @State private var cards: [Reading.Card] = []
    @State private var playing = false
    @State private var customize = false
    @State private var send = false
    @State private var confirmRemove = false
    @State private var failedToSave = false
    @State private var message: String?
    @State private var jump = false

    init(_ item: Reading) { _reading = State(initialValue: item) }
    private var saved: Bool { library.shelf.contains { $0.id == reading.id } }
    private var last: Bool { reading.position >= cards.count - 1 }
    private var current: String { cards.indices.contains(reading.position) ? cards[reading.position].text : "" }
    private var hasChapters: Bool { reading.chapters?.isEmpty == false }

    var body: some View {
        VStack(spacing: 12) {
            header
            if cards.isEmpty { Spacer(); ProgressView().tint(.white); Spacer() }
            else {
                if size.isAccessibilitySize { progress }
                else { meter }
                pageText
                transport
                Button { playing = false; send = true } label: {
                    Label("Use on G2", systemImage: "eyeglasses")
                }.buttonStyle(ActionStyle(lit: true))
            }
        }.padding(.horizontal, 22).padding(.vertical, 14)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            LinearGradient(colors: [Color(hex: 0x163338), Color(hex: 0x091618), Color(hex: 0x081214)],
                           startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            Circle().stroke(Color.dew.opacity(0.06), lineWidth: 1).scaleEffect(1.7).offset(x: 100, y: -75)
                .allowsHitTesting(false)
        }
        .preferredColorScheme(.dark)
        .task {
            let content = reading
            guard cards.isEmpty else { return }
            let fragments = await Task.detached(priority: .userInitiated) { content.cards() }.value
            guard !Task.isCancelled else { return }
            reading.position = min(max(0, content.position), max(0, fragments.count - 1))
            cards = fragments
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-preview-send") { send = true }
            #endif
        }
        .task(id: playing) {
            while playing, !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(max(4, min(60, seconds)))) } catch { return }
                if playing, !Task.isCancelled { advance() }
            }
        }
        .onChange(of: phase) { _, activity in
            if activity != .active { playing = false; rememberPosition() }
        }
        .onDisappear { playing = false }
        .sheet(isPresented: $customize) { controls.presentationDetents([.medium, .large]) }
        .sheet(isPresented: $send) {
            HandOff(reading: reading, cards: cards) { position in
                guard cards.indices.contains(position) else { return }
                reading.position = position
                send = false
                rememberPosition()
            }
        }
        .sheet(isPresented: $jump) {
            FindPlace(reading: reading, cards: cards) { target in
                guard cards.indices.contains(target) else { return }
                reading.position = target
                jump = false
                rememberPosition()
            }
        }
        .confirmationDialog("Remove this saved reading?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove from shelf", role: .destructive) {
                do { try library.forget(reading.id) } catch { message = error.localizedDescription }
            }
        }
        .alert("Couldn’t remember your place", isPresented: $failedToSave) {
            Button("Keep reading", role: .cancel) {}
            Button("Close without saving", role: .destructive) { dismiss() }
        } message: {
            Text("Check your iPhone storage or unlock your phone and try again. Your previous bookmark is still on the shelf.")
        }
        .problem($message)
    }

    private var header: some View {
        HStack(spacing: 8) {
            roundButton("chevron.down", "Close reader") {
                playing = false
                if rememberPosition() { dismiss() }
            }
            Spacer()
            if size.isAccessibilitySize {
                roundButton(hasChapters ? "list.bullet" : "magnifyingglass", hasChapters ? "Chapters and search" : "Find your place") {
                    playing = false; jump = true
                }.accessibilityIdentifier("find-place").disabled(cards.isEmpty)
                    .accessibilityValue("Card \(reading.position+1) of \(cards.count)")
                Spacer()
                roundButton("textformat.size", "Reading speed and type size") {
                    playing = false; customize = true
                }.accessibilityValue("\(seconds) seconds per card")
            } else {
                Text(reading.title).font(.system(.headline, design: .rounded)).lineLimit(2)
                    .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            }
            Spacer()
            roundButton(saved ? "bookmark.fill" : "bookmark", saved ? "Remove from shelf" : "Save to shelf") {
                playing = false
                if saved { confirmRemove = true }
                else {
                    do { try library.save(reading); message = "Saved on this iPhone. Your place will be kept when you close the reader." }
                    catch { message = error.localizedDescription }
                }
            }
        }
    }
    private var meter: some View {
        VStack(spacing: 15) {
            HStack {
                Button { playing = false; jump = true } label: {
                    HStack(spacing: 6) {
                        if hasChapters {
                            Image(systemName: "list.bullet")
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Chapters").font(.headline)
                                Text(reading.chapter?.title ?? "Beginning").font(.subheadline).lineLimit(1)
                            }
                        } else {
                            Circle().fill(Color.apricot).frame(width: 7, height: 7)
                            Kicker("Card \(reading.position + 1) of \(cards.count)")
                        }
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                    }.foregroundStyle(Color.dew).frame(minHeight: 44)
                }.accessibilityLabel(hasChapters ? "Chapters" : "Card \(reading.position + 1) of \(cards.count)")
                    .accessibilityValue(hasChapters ? "\(reading.chapter?.title ?? "Beginning"), card \(reading.position + 1) of \(cards.count)" : "")
                    .accessibilityHint("Search this reading or go to a card")
                    .accessibilityIdentifier("find-place")
                Spacer()
                Button { playing = false; customize = true } label: {
                    HStack(spacing: 8) {
                        Text("\(seconds)s").font(.subheadline.monospacedDigit())
                        Image(systemName: "textformat.size")
                    }.foregroundStyle(.white.opacity(0.85)).frame(minHeight: 44)
                }.accessibilityLabel("Reading speed and type size")
                    .accessibilityValue("\(seconds) seconds per card")
            }
            progress
        }.padding(.top, 6)
    }
    private var progress: some View {
        ProgressView(value: Double(reading.position + 1), total: Double(max(1,cards.count)))
            .tint(Color.dew).accessibilityHidden(true)
    }
    private var pageText: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if size.isAccessibilitySize {
                        if reading.position == 0 {
                            Text(reading.title).font(.headline).accessibilityAddTraits(.isHeader)
                        }
                        Text("Card \(reading.position+1) of \(cards.count)")
                            .font(.caption).foregroundStyle(Color.dew).accessibilityHidden(true)
                    } else {
                        Image(systemName: "quote.opening").font(.system(size: 34, weight: .bold))
                            .foregroundStyle(Color.dew).accessibilityHidden(true)
                    }
                    Text(current)
                        .font(.system(typeSize == 0 ? .title2 : typeSize == 1 ? .title : .largeTitle, design: .serif))
                        .tracking(-0.3).lineSpacing(9).fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(.white).textSelection(.enabled)
                        .accessibilityAction(named: "Next card") { playing = false; advance() }
                        .accessibilityAction(named: "Previous card") {
                            playing = false; reading.position = max(0, reading.position - 1)
                        }
                    HStack(spacing: 7) {
                        ForEach(0..<3) { i in
                            Circle().fill(Color.dew.opacity(0.35+Double(i)*0.25)).frame(width: 4, height: 4)
                        }
                    }.accessibilityHidden(true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 5).padding(.vertical, 12).frame(minHeight: proxy.size.height)
            }.id(reading.position)
        }.contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 38).onEnded { value in
            if abs(value.translation.width) > abs(value.translation.height) * 1.4 {
                playing = false
                if value.translation.width < 0 { advance() }
                else { reading.position = max(0, reading.position - 1) }
            }
        })
    }
    private var transport: some View {
        HStack(spacing: 34) {
            roundButton("backward.end.fill", "Previous card") {
                playing = false; reading.position = max(0, reading.position - 1)
            }.disabled(reading.position == 0).opacity(reading.position == 0 ? 0.4 : 1)
            Button {
                if last { reading.position = 0; playing = false } else { playing.toggle() }
            } label: {
                Image(systemName: last ? "arrow.counterclockwise" : playing ? "pause.fill" : "play.fill")
                    .font(size.isAccessibilitySize ? .system(size: 27) : .title2)
                    .frame(width: 70, height: 70).foregroundStyle(Color.pine)
                    .background(.white, in: Circle())
            }.accessibilityLabel(last ? "Read again" : playing ? "Pause" : "Start automatic reading")
            roundButton("forward.end.fill", "Next card") { playing = false; advance() }
                .disabled(last).opacity(last ? 0.4 : 1)
        }.padding(.bottom, 13)
    }
    private func roundButton(_ icon: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                .frame(width: 46, height: 46).foregroundStyle(.white).background(.white.opacity(0.10), in: Circle())
        }.accessibilityLabel(title)
    }
    private var controls: some View {
        NavigationStack {
            Form {
                Section("Type size") {
                    Picker("Type size", selection: Binding(get: { typeSize }, set: { library.readingSetting(\.readingSize, value: $0) })) {
                        Text("Small").tag(0); Text("Medium").tag(1); Text("Large").tag(2)
                    }.pickerStyle(.automatic)
                }
                Section("Automatic reading") {
                    Stepper("\(seconds) seconds per card", value: Binding(get: { seconds }, set: {
                        library.readingSetting(\.readingSeconds, value: $0)
                    }), in: 4...60, step: 2)
                    Text("Play advances the reader while ClawLens is open. Adjust the glasses separately in Even.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.navigationTitle("Reading settings").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { customize = false } }
        }
    }
    private func advance() {
        reading.position = min(max(0, cards.count-1), reading.position+1)
        if last { playing = false }
    }
    @discardableResult private func rememberPosition() -> Bool {
        if let previous = library.shelf.first(where: { $0.id == reading.id }),
           previous.position != reading.position || library.shelf.first?.id != reading.id {
            do { try library.save(reading) }
            catch { failedToSave = true; return false }
        }
        return true
    }
}
