import Foundation

enum ReadingError: LocalizedError {
    case empty, tooLarge, unsupported, protectedFile, lockedBook, unreadable, saveFailed, full, corrupt
    var errorDescription: String? {
        switch self {
        case .empty: return "No readable text found. Try a clearer page or paste text."
        case .tooLarge: return "Choose a shorter section. A reading can hold up to 3 MB of text."
        case .unsupported: return "Choose a UTF-8 text file, a text PDF or an unprotected EPUB."
        case .protectedFile: return "This file is locked or protected. Choose an unprotected copy you are allowed to use."
        case .lockedBook: return "This book is protected. Check your library for a DRM-free EPUB download. An .acsm file is an Adobe license."
        case .unreadable: return "This page couldn’t be read. Try a clear, straight photo with larger type."
        case .saveFailed: return "Couldn’t save on this iPhone. Check your available storage and try again."
        case .full: return "Your shelf is full. Remove a saved reading or save a shorter section."
        case .corrupt: return "This file is incomplete or uses a format the reader doesn’t support."
        }
    }
}

/// Keep an editable slot for every chosen photo. A failed scan must never
/// shift the remaining pages or silently remove part of a reading.
struct ReadingDraft {
    static let photoLimit = 24
    var title: String
    var pages: [String]
    let source: Source

    init(_ reading: Reading? = nil) {
        title = reading?.title ?? ""
        pages = [reading?.text ?? ""]
        source = reading?.source ?? .text
    }

    init(scans: [String]) throws {
        guard (1...Self.photoLimit).contains(scans.count) else { throw ReadingError.unreadable }
        guard scans.contains(where: { !$0.allSatisfy(\.isWhitespace) }) else { throw ReadingError.unreadable }
        title = "Page scan"
        pages = scans
        source = .scan
    }

    var missing: [Int] { pages.indices.filter { pages[$0].allSatisfy(\.isWhitespace) }.map { $0 + 1 } }

    func reading(omitting confirmed: [Int] = []) throws -> Reading {
        let blank = missing
        guard blank.count < pages.count else { throw ReadingError.empty }
        guard blank == confirmed else { throw ReadingError.unreadable }
        let retained = pages.indices.filter { !blank.contains($0 + 1) }.map { pages[$0] }
        guard retained.reduce(0, { $0 + $1.utf8.count }) <= Reading.byteLimit else { throw ReadingError.tooLarge }
        return try Reading(title: title, text: retained.joined(separator: "\n\n"), source: source)
    }
}

enum Source: String, Codable, Sendable {
    case sample = "Field notes"
    case scan = "Page scan"
    case text = "Text"
    case document = "Document"
    case reply = "OpenClaw"
    case book = "EPUB"
}

struct Reading: Codable, Identifiable, Sendable {
    struct Chapter: Codable, Identifiable, Sendable {
        let title: String
        let card: Int
        var id: Int { card }
    }

    static let byteLimit = 3_000_000
    static let partLimit = 240_000
    let id: UUID
    var title: String
    let source: Source
    let text: String
    let minutes: Int
    var position: Int
    // Optional so shelves saved before chapter navigation still decode.
    private(set) var author: String?
    private(set) var chapters: [Chapter]?
    // Books with too many short lines are reflowed. Preserve just their
    // heading boundaries so a chapter never starts with the previous ending.
    private var chapterBreaks: [Int]?
    private var reflowLines: Bool { text.utf8.lazy.filter { $0 == 10 }.prefix(32_001).count > 32_000 }
    var chapter: Chapter? { chapters?.last { $0.card <= position } }
    var chapterEnd: Int? { chapters?.first { $0.card > position }?.card }

    /// A bookmark made before chapter navigation has only the text and its place.
    /// Keep its ID, custom title and position when filling in missing metadata.
    func matchingBook(in shelf: [Reading]) -> Reading {
        guard var saved = shelf.first(where: {
            $0.source == .book && $0.text.utf8.elementsEqual(text.utf8)
        }) else { return self }
        saved.author = saved.author ?? author
        if saved.chapters == nil {
            if let chapterBreaks {
                let old = saved.cards()
                if old.indices.contains(saved.position) {
                    let offset = saved.text.utf8.distance(from: saved.text.startIndex, to: old[saved.position].start)
                    saved.position = cards().lastIndex { text.utf8.distance(from: text.startIndex, to: $0.start) <= offset } ?? 0
                }
                saved.chapterBreaks = chapterBreaks
            }
            saved.chapters = chapters
        }
        return saved
    }

    init(title: String, text: String, source: Source, id: UUID = UUID(), author: String? = nil) throws {
        guard text.utf8.count <= Self.byteLimit, title.utf8.count <= 1024 else { throw ReadingError.tooLarge }
        let body = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { throw ReadingError.empty }
        guard !body.utf8.contains(0) else { throw ReadingError.unsupported }
        var words = 0
        var letters = 0
        var inWord = false
        for character in body {
            guard character.utf8.count <= 256 else { throw ReadingError.unsupported }
            if character.isWhitespace { inWord = false; continue }
            if !inWord { words += 1 }
            inWord = true
            letters += 1
        }
        let clean = String(title.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(88))
        self.title = clean.isEmpty ? "Untitled reading" : clean
        self.author = author
        self.text = body
        self.source = source
        self.id = id
        self.position = 0
        self.minutes = max(1, (words + 199) / 200, (letters + 1199) / 1200)
    }

    /// Split for UTF-8 file transfer. Keep all original whitespace and prefer paragraph boundaries.
    /// Even accepts scripts of up to 255 KB. Leave room for the receiving app.
    func scripts(from card: Card? = nil) throws -> [String] {
        var start = card?.start ?? text.startIndex
        if text[start...].utf8.count <= Self.partLimit { return [String(text[start...])] }
        var parts: [String] = []
        while start < text.endIndex {
            var end = start
            var paragraph: String.Index?
            var space: String.Index?
            var size = 0
            while end < text.endIndex {
                let next = text.index(after: end)
                let bytes = text[end..<next].utf8.count
                if size + bytes > Self.partLimit { break }
                size += bytes
                if size > Self.partLimit * 3 / 4 {
                    if text[end].isNewline { paragraph = next }
                    if text[end].isWhitespace { space = next }
                }
                end = next
            }
            guard end > start else { throw ReadingError.tooLarge }
            let cut = end == text.endIndex ? end : paragraph ?? space ?? end
            parts.append(String(text[start..<cut]))
            start = cut
        }
        return parts
    }

    struct Card: Sendable {
        let text: String
        fileprivate let start: String.Index
    }

    /// Map ordered headings once, while importing. Matching the text would send a
    /// repeated chapter name to its first mention (often the table of contents).
    mutating func indexChapters(_ marks: [(offset: Int, title: String)]) {
        guard !marks.isEmpty else { return }
        chapterBreaks = reflowLines ? marks.map(\.offset) : nil
        let pages = cards()
        var index = 0
        var entries: [Chapter] = []
        for mark in marks {
            while index + 1 < pages.count,
                  text.utf8.distance(from: text.startIndex, to: pages[index + 1].start) <= mark.offset {
                index += 1
            }
            if entries.last?.card != index {
                entries.append(Chapter(title: mark.title, card: index))
            }
        }
        chapters = entries
    }

    /// The index lives only in the navigation sheet. Recover spaces from the source:
    /// joining every card with a space breaks matches in a word split across cards.
    struct SearchIndex: Sendable {
        struct Hit: Identifiable, Sendable {
            let id: Int
            let last: Int
        }
        private let starts: [Int]
        private let body: Data

        init(_ reading: Reading, cards: [Card]) {
            var data = Data()
            data.reserveCapacity(reading.text.utf8.count)
            var starts = [Int]()
            starts.reserveCapacity(cards.count)
            for card in cards {
                if card.start != reading.text.startIndex,
                   reading.text[reading.text.index(before: card.start)].isWhitespace {
                    data.append(32)
                }
                starts.append(data.count)
                data.append(contentsOf: Self.fold(card.text).utf8)
            }
            self.starts = starts
            self.body = data
        }

        private static func fold(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        }

        /// One result per starting card. Keep the UI bounded on very common queries.
        func find(_ query: String, limit: Int = 201) -> [Hit] {
            guard !starts.isEmpty, query.utf8.count <= 1024 else { return [] }
            let phrase = query.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let needle = Data(Self.fold(phrase).utf8)
            guard !needle.isEmpty else { return [] }
            var hits: [Hit] = []
            var first = 0
            while first < starts.count, hits.count < limit,
                  let match = body.range(of: needle, in: starts[first]..<body.endIndex) {
                while first+1 < starts.count, starts[first+1] <= match.lowerBound { first += 1 }
                var last = first
                while last+1 < starts.count, starts[last+1] < match.upperBound { last += 1 }
                hits.append(Hit(id: first, last: last))
                first += 1
            }
            return hits
        }
    }

    /// Index each card against the original text so a partial export preserves punctuation,
    /// whitespace and Unicode, even when it starts in the middle of a very long word.
    func cards(limit: Int = 140) -> [Card] {
        let length = max(1, limit)
        var result: [Card] = []
        var line = ""
        var count = 0
        var lineStart = text.startIndex
        // Bound tiny cards from files with millions of line breaks, without dropping words.
        let honorBreaks = !reflowLines
        let headings = Set(chapterBreaks ?? [])
        var word = ""
        var wordLength = 0
        var wordStart = text.startIndex
        func flushLine() {
            if count > 0 { result.append(Card(text: line, start: lineStart)) }
            line = ""
            count = 0
        }
        func flushWord() {
            guard wordLength > 0 else { return }
            if count > 0, count + 1 + wordLength > length || line.utf8.count + 1 + word.utf8.count > 1024 {
                flushLine()
            }
            if count > 0 { line += " "; count += 1 }
            else { lineStart = wordStart }
            line += word
            count += wordLength
            word = ""
            wordLength = 0
        }
        var breaks = 0
        for index in text.indices {
            let character = text[index]
            if character.isWhitespace {
                flushWord()
                if character.isNewline && honorBreaks && breaks < 32_000 { flushLine(); breaks += 1 }
                continue
            }
            if wordLength == length || word.utf8.count + character.utf8.count > 1024 {
                flushWord()
                flushLine()
            }
            if wordLength == 0 {
                if !headings.isEmpty, headings.contains(text.utf8.distance(from: text.startIndex, to: index)) {
                    flushLine()
                }
                wordStart = index
            }
            word.append(character)
            wordLength += 1
        }
        flushWord()
        flushLine()
        return result
    }
}

extension Reading {
    static let blueHour = try! Reading(title: "The blue hour", text: """
    For a few minutes after sunset, the city and the sky agree on a single shade of blue.

    Start at the water. A streetlight comes on, and its reflection stretches from one bank to the other.

    The first star is often a planet. Hold a hand above the horizon and wait for the next light to appear.

    Listen for the small sounds you miss in daylight. The click of a bicycle. A spoon tapping a cup in an open window.

    Look east. Long after the sun has slipped away in the west, a thin pink band can linger above the rising shadow of the earth.

    On the way home, leave the camera in your pocket. See how many shades of blue you can bring back.
    """, source: .sample, id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!)
    static let fieldGuide = try! Reading(title: "How to find north", text: """
    Find the Big Dipper in the northern sky. Look for the two stars that form the outer edge of its bowl.

    Draw an imaginary line from the bottom star through the top one. Follow it about five times the distance between them.

    The modest point of light at the end of that line is Polaris, the North Star. It sits at the tip of the Little Dipper’s handle.

    Face Polaris and you are looking almost due north. Turn a quarter turn to your right to face east.
    """, source: .sample, id: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!)
}
