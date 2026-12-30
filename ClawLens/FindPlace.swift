import SwiftUI

struct FindPlace: View {
    @Environment(\.dismiss) private var dismiss
    let reading: Reading
    let cards: [Reading.Card]
    let go: (Int) -> Void
    @State private var card = ""
    @State private var query = ""
    @State private var index: Reading.SearchIndex?
    @State private var building: Task<Reading.SearchIndex, Never>?
    @State private var results: [Reading.SearchIndex.Hit] = []
    @State private var busy = false

    private var target: Int? {
        guard let number = Int(card), (1...cards.count).contains(number) else { return nil }
        return number - 1
    }

    private var phrase: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasChapters: Bool { reading.chapters?.isEmpty == false }
    private var chapters: [Reading.Chapter] {
        guard let sections = reading.chapters, query.utf8.count <= 1024 else { return [] }
        return phrase.isEmpty ? sections : sections.filter { $0.title.localizedStandardContains(phrase) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if hasChapters {
                        DisclosureGroup("Card \(reading.position + 1) of \(cards.count) · Jump") { jump }
                            .font(.subheadline.bold()).tint(Color.accentInk)
                    } else {
                        VStack(alignment: .leading, spacing: 12) { Kicker("Go to card"); jump }.roundCard()
                    }
                    HStack(spacing: 12) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet).accessibilityHidden(true)
                        TextField(hasChapters ? "Chapter or passage" : "Search this reading", text: $query)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                            .frame(minHeight: 44)
                        if !query.isEmpty {
                            Button { query = "" } label: {
                                Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                            }.accessibilityLabel("Clear search")
                        }
                    }.padding(.horizontal, 16).padding(.vertical, 6)
                        .background(Color.card, in: RoundedRectangle(cornerRadius: 18))
                    let matches = chapters
                    if !matches.isEmpty { chapterList(matches) }
                    if phrase.isEmpty {
                        if !hasChapters { Footnote("Find a phrase or enter a card number. Search stays on this iPhone.") }
                    } else if query.utf8.count > 1024 {
                        Text("Try a shorter phrase.")
                    } else if busy || index == nil {
                        ProgressView("Searching").frame(maxWidth: .infinity)
                    } else if results.isEmpty {
                        if matches.isEmpty { Text("No matching cards. Try another word.") }
                    } else {
                        Text(results.count > 200 ? "First 200 cards · Try a more specific phrase to narrow the list."
                             : results.count == 1 ? "1 matching card" : "\(results.count) matching cards")
                            .foregroundStyle(Color.quiet).font(.subheadline)
                        LazyVStack(spacing: 12) {
                            ForEach(results.prefix(200)) { hit in
                                Button { go(hit.id) } label: {
                                    VStack(alignment: .leading, spacing: 10) {
                                        HStack {
                                            Kicker(hit.id == hit.last ? "Card \(hit.id+1)" : "Cards \(hit.id+1)–\(hit.last+1)")
                                            Spacer()
                                            Image(systemName: "arrow.up.right").accessibilityHidden(true)
                                        }.foregroundStyle(Color.accentInk)
                                        Text(cards[hit.id].text).font(.system(.body, design: .serif))
                                            .lineSpacing(3).lineLimit(5)
                                    }.roundCard()
                                }.buttonStyle(.plain).multilineTextAlignment(.leading)
                                    .accessibilityIdentifier("found-card-\(hit.id+1)")
                            }
                        }
                    }
                }.padding(20)
            }.scrollDismissesKeyboard(.interactively)
                .background(Color.canvas.ignoresSafeArea())
                .navigationTitle(hasChapters ? "Chapters" : "Find your place").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
        }
        .task(id: query) {
            results = []
            busy = !phrase.isEmpty && query.utf8.count <= 1024
            guard busy else { return }
            do { try await Task.sleep(for: .milliseconds(230)) } catch { return }
            if index == nil, building == nil {
                let item = reading
                let fragments = cards
                // Share one build across keystrokes, even on a book with thousands of cards.
                building = Task.detached(priority: .userInitiated) {
                    Reading.SearchIndex(item, cards: fragments)
                }
            }
            if let building {
                let value = await building.value
                guard !Task.isCancelled else { return }
                index = value
                self.building = nil
            }
            guard let index else { return }
            let pattern = query
            let matches = await Task.detached(priority: .userInitiated) { index.find(pattern) }.value
            if !Task.isCancelled { results = matches; busy = false }
        }
    }

    @ViewBuilder private var jump: some View {
        HStack(spacing: 12) {
            TextField("1 – \(cards.count)", text: $card)
                .font(.title2.monospacedDigit()).keyboardType(.numberPad)
                .accessibilityLabel("Card number")
                .onSubmit { if let target { go(target) } }
            Button("Jump") { if let target { go(target) } }
                .font(.headline).frame(minWidth: 60, minHeight: 44)
                .disabled(target == nil)
        }
        if !card.isEmpty && target == nil {
            Text("Choose a number from 1 to \(cards.count).").font(.footnote)
        }
    }

    private func chapterList(_ sections: [Reading.Chapter]) -> some View {
        let current = reading.chapter?.card
        return LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(sections) { chapter in
                Button { go(chapter.card) } label: {
                    HStack(spacing: 12) {
                        Text(chapter.title).font(.body.weight(chapter.card == current ? .bold : .regular))
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Image(systemName: chapter.card == current ? "bookmark.fill" : "chevron.right")
                            .font(.footnote.bold()).foregroundStyle(Color.accentInk)
                    }.foregroundStyle(Color.ink).padding(.vertical, 12)
                        .frame(minHeight: 48).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(chapter.title)
                    .accessibilityValue(chapter.card == current ? "Current chapter" : "Card \(chapter.card + 1)")
                if chapter.card != sections.last?.card { Divider() }
            }
        }.roundCard()
    }
}
