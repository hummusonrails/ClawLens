import Foundation

enum Shade: String, CaseIterable, Identifiable, Codable {
    case lime, melon, sky, lilac, butter, sea, rose, pearl
    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    static func defaultFor(_ kind: ToolKind) -> Self {
        switch kind {
        case .ask, .focus, .agenda, .script, .scout, .meetingNotes: .lime
        case .briefing, .pitch, .weather, .attention, .slides, .deadlines: .melon
        case .mail, .steps, .prep, .rightNow, .desk, .custom: .sky
        case .news, .secondOpinion, .lastMeeting, .room, .improv: .lilac
        case .quickNote, .cues, .books, .updates, .home: .butter
        case .language, .wellness, .ring, .capture, .tonight, .prompt: .sea
        case .related, .flashcards: .rose
        }
    }
}

struct LensNote: Identifiable, Codable, Equatable {
    var id = UUID()
    var date = Date()
    var text: String
}

struct FocusClock: Codable, Equatable {
    var allocated: Int
    var paused: Int
    var end: Date?

    init(minutes: Int, now: Date) {
        allocated = minutes * 60
        paused = allocated
        end = now.addingTimeInterval(Double(allocated))
    }

    func remaining(at date: Date) -> Int {
        max(0, min(allocated, end.map { Int(ceil($0.timeIntervalSince(date))) } ?? paused))
    }

    mutating func toggle(at date: Date) {
        if end != nil {
            paused = remaining(at: date)
            end = nil
        } else if paused > 0 {
            end = date.addingTimeInterval(Double(paused))
        }
    }

    mutating func extend(by seconds: Int, at date: Date) {
        let extra = min(max(0, seconds), 86_400 - allocated)
        allocated += extra
        if let end { self.end = max(end, date).addingTimeInterval(Double(extra)) }
        else { paused += extra }
    }

    static func label(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

enum CuePace: String, Codable, CaseIterable, Identifiable {
    case manual = "Manual", timed = "Time limit", speech = "Words per minute"
    var id: String { rawValue }
}

struct LensTile: Codable, Identifiable, Equatable {
    var id = UUID()
    let kind: ToolKind
    var title: String
    var icon: String
    var shade: Shade
    var hint: String
    var request: String
    var agent = ""
    var companion: Companion?
    var text: String
    var minutes: Int
    var pace: CuePace
    var wpm = 120
    var itemCount = 5
    var notes = [LensNote]()
    var completed = Set<Int>()
    var focus: FocusClock?
    var position = 0
    var showHints = true
    var allowSpeech = true
    var readingSeconds = 12
    var readingSize = 1
    var followUps: [String]
    var mode: ToolMode { kind.mode }
    var group: ToolGroup { kind.template.group }
    var lines: [String] { text.cleanedLines }
    var hasRequest: Bool { !kind.template.prompt.isEmpty || mode == .agent || mode == .feed }
    var usesText: Bool { !kind.template.content.isEmpty }
    var canDictate: Bool { hasRequest || mode == .notes || mode == .scout }
    var isAgentFirst: Bool { mode == .feed || mode == .agent }
    var hasTimer: Bool { mode == .cue || mode == .slides || mode == .focus }

    init(_ kind: ToolKind) {
        self.kind = kind
        let template = kind.template
        title = template.title
        icon = template.icon
        shade = .defaultFor(kind)
        hint = template.hint
        request = template.prompt
        text = template.content
        minutes = template.minutes
        switch kind {
        case .pitch, .improv, .cues: pace = .timed
        case .script: pace = .speech
        default: pace = .manual
        }
        switch kind {
        case .secondOpinion: followUps = ["What might I be missing?", "Suggest a different approach"]
        case .mail:
            followUps = ["Show details", "Draft a short reply for review", "Snooze until tomorrow morning", "Mark as done"]
        case .desk, .attention:
            followUps = ["Show details and risks", "Approve this request once", "Decline this request"]
        case .news:
            followUps = ["Give me more context and sources", "Find a second perspective"]
        case .agenda:
            followUps = ["Prepare a meeting brief", "Find related notes"]
        case .deadlines: followUps = ["Show subtasks", "Suggest a first step"]
        default: followUps = ["Tell me more"]
        }
    }

    func copy() -> Self {
        var copy = self
        copy.id = UUID()
        copy.title = String(title.prefix(33)) + " copy"
        // Copy the design and editable content, never private notes or running state.
        copy.notes = []
        if kind == .secondOpinion {
            if title == companion.map({ "Ask " + $0.name }) || title == kind.template.title {
                copy.title = kind.template.title
            }
            if hint == companion?.route.rawValue { copy.hint = kind.template.hint }
        }
        copy.companion = nil
        copy.completed = []
        copy.focus = nil
        copy.position = 0
        return copy
    }

    func duration(for index: Int) -> TimeInterval {
        duration(for: index, in: lines)
    }

    func duration(for index: Int, in parts: [String]) -> TimeInterval {
        guard parts.indices.contains(index) else { return 0 }
        switch pace {
        case .manual: return 0
        case .speech:
            let words = parts[index].split(whereSeparator: \.isWhitespace).count
            return max(2, Double(words) * 60 / Double(wpm))
        case .timed:
            let duration = Double(minutes * 60)
            if (kind == .pitch || kind == .improv), parts.count == 3 {
                return duration * (index == 1 ? 0.5 : 0.25)
            }
            return duration / Double(parts.count)
        }
    }

    func validate() throws {
        if let companion {
            guard kind == .secondOpinion, agent.isEmpty else { throw StudioError.fields }
            try companion.validate()
        }
        guard !title.cleaned.isEmpty, title.count <= 40, hint.count <= 140, icon.count <= 96,
              (1...360).contains(minutes), (60...300).contains(wpm), (1...20).contains(itemCount),
              (4...60).contains(readingSeconds), (0...2).contains(readingSize),
              agent.utf8.count <= 64,
              agent.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0)
                  || (97...122).contains($0) || $0 == 45 || $0 == 95 }) else { throw StudioError.fields }
        guard request.utf8.count <= 6_000, followUps.count <= 12,
              followUps.allSatisfy({ !$0.cleaned.isEmpty && $0.utf8.count <= 500 }),
              text.utf8.count <= 120_000, notes.count <= 500, notes.allSatisfy({ $0.text.utf8.count <= 16_000 })
        else { throw StudioError.limit }
        if usesText {
            let rows = lines
            guard !rows.isEmpty, rows.count <= 1_000 else { throw StudioError.lines }
            if mode == .practice || mode == .slides {
                guard rows.allSatisfy({ !$0.pair.0.isEmpty && !$0.pair.1.isEmpty }) else { throw StudioError.pairs }
            }
        }
    }
}

extension String {
    var cleaned: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var cleanedLines: [String] {
        split(whereSeparator: \.isNewline).map { String($0).cleaned }.filter { !$0.isEmpty }
    }
    var pair: (String, String) {
        let pieces = split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        return (pieces.first.map { String($0).cleaned } ?? "", pieces.count == 2 ? String(pieces[1]).cleaned : "")
    }
}

enum LayoutStyle: String, CaseIterable, Codable {
    case tiles = "Tiles", rows = "List", compact = "Compact"
}

enum Backdrop: String, CaseIterable, Codable {
    case summit = "Summit", ocean = "Tide", dusk = "Orbit", plain = "Ink"
}

struct LensBoard: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var icon: String
    var backdrop: Backdrop
    var layout: LayoutStyle = .tiles
    var tiles: [UUID]
    var hidden = Set<UUID>()
    var visible: [UUID] { tiles.filter { !hidden.contains($0) } }
    var featured: UUID?
    var hero: UUID? { featured.flatMap { visible.contains($0) ? $0 : nil } ?? visible.first }
    var showBanner = true
    var showLabels = true

    mutating func remove(_ id: UUID) {
        tiles.removeAll { $0 == id }
        hidden.remove(id)
        if featured == id { featured = nil }
    }
}

enum BoardPreset: String, CaseIterable, Identifiable {
    case today = "My day", work = "Work", stage = "On stage", field = "Offscreen"
    case meeting = "Between calls", study = "Study", evening = "Wind down", custom = "Blank board"
    case travel = "Travel"
    var id: String { rawValue }
    var defaults: (String, Backdrop, [ToolKind]) {
        switch self {
        case .today: ("sun.max", .summit, [.briefing,.ask,.secondOpinion,.mail,.focus,.news,.quickNote,.agenda,.prep,.steps,.books,.weather,.scout])
        case .work: ("laptopcomputer", .ocean, [.focus,.desk,.steps,.agenda,.mail,.deadlines,.quickNote,.ask,.secondOpinion,.attention])
        case .stage: ("mic", .dusk, [.pitch,.cues,.slides,.script,.capture,.improv,.quickNote])
        case .field: ("binoculars", .summit, [.scout,.desk,.room,.home,.ring,.weather,.wellness,.quickNote])
        case .meeting: ("person.2", .ocean, [.prep,.meetingNotes,.lastMeeting,.related,.agenda,.attention,.secondOpinion])
        case .study: ("books.vertical", .dusk, [.language,.flashcards,.books,.custom,.focus,.quickNote,.ask])
        case .travel: ("airplane", .ocean, [.rightNow,.language,.weather,.agenda,.scout,.quickNote,.books,.ask])
        case .evening: ("moon.stars", .plain, [.tonight,.home,.wellness,.books,.rightNow,.quickNote])
        case .custom: ("square.grid.2x2", .plain, [])
        }
    }

    func make(using tools: [LensTile]) -> LensBoard {
        let (symbol, backdrop, kinds) = defaults
        let identifiers = kinds.compactMap { kind in tools.first { $0.kind == kind }?.id }
        return LensBoard(title: self == .custom ? "My board" : rawValue, icon: symbol,
                         backdrop: backdrop, tiles: identifiers)
    }
}

struct Workspace: Codable, Equatable {
    var boards: [LensBoard]
    var active: UUID
    var tiles: [LensTile]

    init() {
        let cards = ToolKind.allCases.map(LensTile.init)
        tiles = cards
        boards = [BoardPreset.today, .work, .stage, .field].map { $0.make(using: cards) }
        active = boards[0].id
    }

    var current: LensBoard { boards.first { $0.id == active } ?? boards[0] }
    func tile(_ id: UUID) -> LensTile? { tiles.first { $0.id == id } }
    func original(_ kind: ToolKind) -> LensTile? { tiles.first { $0.kind == kind } }
    func visible(on board: LensBoard) -> [LensTile] { board.visible.compactMap(tile) }

    mutating func replace(_ board: LensBoard, activate: Bool = false) {
        if let index = boards.firstIndex(where: { $0.id == board.id }) { boards[index] = board }
        else { boards.append(board) }
        if activate { active = board.id }
    }

    mutating func replace(_ tile: LensTile, pin: Bool = false) {
        if let index = tiles.firstIndex(where: { $0.id == tile.id }) { tiles[index] = tile }
        else { tiles.append(tile) }
        if pin {
            var board = current
            if !board.tiles.contains(tile.id) { board.tiles.append(tile.id) }
            board.hidden.remove(tile.id)
            replace(board)
        }
    }

    mutating func removeTool(_ id: UUID) {
        guard let item = tile(id), original(item.kind)?.id != id else { return }
        for index in boards.indices { boards[index].remove(id) }
        tiles.removeAll { $0.id == id }
    }

    mutating func removeBoard(_ id: UUID) {
        guard boards.count > 1 else { return }
        boards.removeAll { $0.id == id }
        if active == id { active = boards[0].id }
    }

    func validate() throws {
        guard (1...32).contains(boards.count), tiles.count <= 180,
              boards.contains(where: { $0.id == active }),
              Set(boards.map(\.id)).count == boards.count,
              Set(tiles.map(\.id)).count == tiles.count else { throw StudioError.limit }
        let ids = Set(tiles.map(\.id))
        for board in boards {
            let members = Set(board.tiles)
            guard !board.title.cleaned.isEmpty, board.title.count <= 40, board.tiles.count == members.count,
                  members.isSubset(of: ids), board.hidden.isSubset(of: members) else { throw StudioError.fields }
        }
        for tile in tiles { try tile.validate() }
    }
}

enum StudioError: LocalizedError {
    case fields, lines, pairs, limit, missing, changed, full
    var errorDescription: String? {
        switch self {
        case .fields: "Check names (1–40 characters), descriptions (up to 140) and agent IDs (letters, numbers, hyphens or underscores)."
        case .lines: "Add 1 to 1,000 non-empty lines."
        case .pairs: "Use one pair per line, with a | between the two sides."
        case .limit: "Check the limits in the editor. You can have up to 32 boards, 180 tools and 500 notes per notebook."
        case .missing: "This tool no longer exists."
        case .changed: "This item changed while you were editing it. Reopen it to edit the latest version."
        case .full: "Studio storage is full. Shorten a script or remove notes you no longer need."
        }
    }
}
