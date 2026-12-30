import Foundation

enum BoardError: LocalizedError {
    case missing, unavailable, length, fields(String), count, stale, noCards, large, active
    var errorDescription: String? {
        switch self {
        case .missing: "Connect a ClawLens bridge with the interactive board enabled."
        case .unavailable: "Open this tool first and get a reply or add content, then try again."
        case .length: "Choose up to 20 tools and 500 cards. Shorten long items or send them from the reader."
        case .fields(let title): "Check “" + title + "”. Use a short title and keep each cue, side or step to 160 characters on one line."
        case .count: "Choose at least one tool with display content."
        case .stale: "Your selection changed. Review the latest board before sharing."
        case .noCards: "No display cards are available for this selection."
        case .large: "This selection is over 512 KB. Choose fewer cards."
        case .active: "A board is already live. Open the remote and end it before starting another."
        }
    }
}

struct BoardPayload: Encodable, Equatable, Sendable {
    struct Card: Encodable, Equatable, Sendable {
        let text: String
        var other: String?
        var done: Bool?
        var seconds: Double?
    }
    struct Item: Encodable, Equatable, Sendable {
        enum Kind: String, Encodable, Sendable {
            case text, timer, checklist, study, slides, cues
        }
        let kind: Kind
        let title: String
        let cards: [Card]
    }
    let title: String
    let items: [Item]
    var voice = false
    var audience = false
    var total: Int { items.reduce(0) { $0 + $1.cards.count } }
    var hasSlides: Bool { items.contains { $0.kind == .slides } }

    func encoded() throws -> Data {
        guard !items.isEmpty else { throw BoardError.count }
        guard items.count <= 20, total <= 500 else { throw BoardError.length }
        guard !audience || hasSlides else { throw BoardError.stale }
        func valid(_ value: String, max: Int) -> Bool {
            !value.cleaned.isEmpty && value.utf8.count <= 1024 && value.unicodeScalars.count <= max
                && !value.contains(where: \.isNewline) && !value.contains("\0")
        }
        guard valid(title, max: 88) else { throw BoardError.fields(title) }
        for item in items {
            guard valid(item.title, max: 88), !item.cards.isEmpty else { throw BoardError.fields(item.title) }
            let pair = item.kind == .slides || item.kind == .study
            for card in item.cards {
                guard valid(card.text, max: 160), pair == (card.other != nil),
                      card.other.map({ valid($0, max: 160) }) ?? true,
                      card.done == nil || item.kind == .checklist else { throw BoardError.fields(item.title) }
                if item.kind == .timer {
                    guard item.cards.count == 1, let duration = card.seconds, (1...86400).contains(duration)
                    else { throw BoardError.fields(item.title) }
                } else if let duration = card.seconds {
                    guard [.slides, .cues].contains(item.kind), (0.1...86400).contains(duration)
                    else { throw BoardError.fields(item.title) }
                }
            }
        }
        let data = try JSONEncoder().encode(self)
        guard data.count <= 512 * 1024 else { throw BoardError.large }
        return data
    }

    // The UI chooses IDs; no user prompt, hidden tool, note history, credentials or
    // server settings can be encoded by this deliberately narrow display format.
    static func select(_ space: Workspace, board id: UUID, selected: Set<UUID>, replies: [UUID: String],
                       notes: [UUID: UUID], now: Date) throws -> BoardPayload {
        guard let board = space.boards.first(where: { $0.id == id }), selected.isSubset(of: Set(board.visible))
        else { throw BoardError.stale }
        let tools = space.visible(on: board).filter { selected.contains($0.id) }
        guard tools.count == selected.count else { throw BoardError.stale }
        guard tools.count <= 20 else { throw BoardError.length }
        let items = try tools.map {
            try item($0, reply: replies[$0.id], note: notes[$0.id], now: now)
        }
        return BoardPayload(title: board.title, items: items)
    }

    static func item(_ tile: LensTile, reply: String?, note: UUID?, now: Date) throws -> Item {
        func plain(_ text: String) throws -> Item {
            let input = try Reading(title: tile.title, text: text, source: .text)
            return Item(kind: .text, title: tile.title, cards: input.cards(limit: 128).map { Card(text: $0.text) })
        }
        let rows = tile.lines
        switch tile.mode {
        case .books: throw BoardError.unavailable
        case .agent, .feed:
            guard let reply else { throw BoardError.unavailable }
            return try plain(reply)
        case .clock:
            return try plain(now.formatted(date: .abbreviated, time: .shortened))
        case .notes:
            guard let note, let entry = tile.notes.first(where: { $0.id == note }) else { throw BoardError.unavailable }
            return try plain(entry.text)
        case .text: return try plain(tile.text)
        case .practice:
            return Item(kind: .study, title: tile.title, cards: rows.map { Card(text: $0.pair.0, other: $0.pair.1) })
        case .checklist, .scout:
            return Item(kind: .checklist, title: tile.title, cards: rows.enumerated().map {
                Card(text: $0.element, done: tile.completed.contains($0.offset))
            })
        case .focus:
            return Item(kind: .timer, title: tile.title, cards: [
                Card(text: rows.joined(separator: " "), seconds: Double(tile.minutes) * 60)
            ])
        case .cue, .slides:
            guard rows.count <= 500 else { throw BoardError.length }
            let slides = tile.mode == .slides
            return Item(kind: slides ? .slides : .cues, title: tile.title, cards: rows.enumerated().map { i, row in
                let seconds = tile.duration(for: i, in: rows)
                return Card(text: slides ? row.pair.1 : row, other: slides ? row.pair.0 : nil,
                            seconds: seconds == 0 ? nil : max(0.1, seconds))
            })
        }
    }

    static func reading(title: String, pages: [Reading.Card], start: Int, count: Int, seconds: Int? = nil) throws -> BoardPayload {
        guard pages.indices.contains(start), (1...500).contains(count), count <= pages.count - start
        else { throw BoardError.noCards }
        if let seconds, !(4...60).contains(seconds) { throw BoardError.fields(title) }
        let cards = pages[start..<(start + count)].map { Card(text: $0.text, seconds: seconds.map { Double($0) }) }
        return BoardPayload(title: title, items: [Item(kind: seconds == nil ? .text : .cues, title: title, cards: cards)])
    }
}

struct BoardState: Decodable, Equatable, Sendable {
    struct View: Decodable, Equatable, Sendable {
        let selection: String
        let revision: Int
        let expires: Int
        let title: String
        let kind: String
        let text: String
        let tap: String
        let at: Int
        let count: Int
        let seconds: Int
        let running: Bool
        let done: Bool
    }
    let view: View?
    var displayCode: String?
    var audienceCode: String?
    let connected: Bool
    let presenting: Bool
    let voice: Bool
    let audience: Bool

    var valid: Bool {
        guard let view else {
            return !connected && !presenting && !voice && !audience && displayCode == nil && audienceCode == nil
        }
        return view.selection.utf8.count == 64 && view.selection.allSatisfy(\.isHexDigit)
            && view.revision > 0 && (1...500).contains(view.count) && (0..<view.count).contains(view.at)
            && (0...86400).contains(view.seconds) && (audience || (!presenting && audienceCode == nil))
            && [displayCode, audienceCode].compactMap { $0 }.allSatisfy { $0.utf8.count == 10 && $0.allSatisfy(\.isHexDigit) }
    }
}
