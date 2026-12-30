import Foundation

@main
struct Checks {
    static func reject(_ operation: () throws -> Void) {
        do { try operation(); fatalError("Unexpectedly accepted invalid input") } catch {}
    }

    static func checkDestinations() throws {
        let local = UUID().uuidString
        var profile = Companion(route: .mail, destination: local + "@desk.dotmail.com")
        try profile.validate()
        for invalid in ["", "@" + local, local + "@dotmail.com.example.org", local + "@otherdotmail.com",
                        local + "@-bad.dotmail.com", local + "@.dotmail.com", local + "@dotmail.com\nBcc: x",
                        local + "@dotmail.com,other@example.org", local + "@dotmail.com?Cc=" + local,
                        local + ".." + local + "@dotmail.com", "." + local + "@dotmail.com", local + "@dotmaıl.com"] {
            profile.destination = invalid
            reject { try profile.validate() }
        }
        profile = Companion(choice: .duet, route: .mail, destination: local + "@example.org")
        reject { try profile.validate() }
        profile.route = .copy
        reject { try profile.validate() }
        profile = Companion(route: .bridge, destination: "dot")
        try profile.validate()
        for invalid in ["1agent", "Agent", "a/other", "x y", String(repeating: "a", count: 33)] {
            profile.destination = invalid
            reject { try profile.validate() }
        }
    }

    static func checkDisplaySelection() throws {
        var space = Workspace()
        try space.validate()
        var assistant = space.original(.secondOpinion)!
        assistant.companion = Companion(route: .bridge, destination: "private_alias")
        assistant.request = "unsent prompt"
        precondition(assistant.copy().companion == nil)
        let selected = LensNote(text: "Selected")
        var notebook = space.original(.quickNote)!
        notebook.notes = [selected, LensNote(text: "Unselected")]
        space.replace(notebook)
        space.replace(assistant)
        let ids: Set<UUID> = [assistant.id, notebook.id]
        let primary = space.original(.ask)!.id
        func display(_ note: UUID, reply: String? = "Only this answer") throws -> BoardPayload {
            var answers = [primary: "Primary answer"]
            answers[assistant.id] = reply
            return try BoardPayload.select(space, board: space.active, selected: ids,
                                           replies: answers, notes: [notebook.id: note], now: Date())
        }
        let chosen = try display(selected.id)
        precondition(chosen.total == 2 && !chosen.voice && !chosen.audience)
        let text = String(decoding: try chosen.encoded(), as: UTF8.self)
        precondition(text.contains("Selected") && text.contains("Only this answer"))
        for hidden in ["Unselected", "Primary answer", "unsent prompt", "private_alias", selected.id.uuidString] {
            precondition(!text.contains(hidden))
        }
        reject { _ = try display(UUID()) }
        reject { _ = try display(selected.id, reply: nil) }
        var board = space.current
        board.hidden.insert(assistant.id)
        space.replace(board)
        reject { _ = try display(selected.id) }
        board.remove(assistant.id)
        space.replace(board)
        reject { _ = try display(selected.id) }
        let item = BoardPayload.Item(kind: .text, title: "Reading", cards: Array(repeating: .init(text: "OK"), count: 500))
        var maximum = BoardPayload(title: "Cards", items: [item])
        _ = try maximum.encoded()
        maximum.audience = true
        reject { _ = try maximum.encoded() }
        reject { _ = try BoardPayload(title: "Cards", items: [item, chosen.items[0]]).encoded() }
    }

    static func main() throws {
        try checkDestinations()
        try checkDisplaySelection()
        var scan = try ReadingDraft(scans: ["One", "", "Three", " \n "])
        precondition(scan.missing == [2, 4])
        reject { _ = try scan.reading() }
        reject { _ = try scan.reading(omitting: [2, 3]) }
        let partial = try scan.reading(omitting: [2, 4])
        precondition(partial.text == "One\n\nThree")
        scan.pages[1] = "Two"
        reject { _ = try scan.reading(omitting: [2, 4]) }
        let corrected = try scan.reading(omitting: [4])
        precondition(corrected.text == "One\n\nTwo\n\nThree")
        reject { _ = try ReadingDraft(scans: [" ", ""]) }
        let stamp = UUID()
        let link = Gateway.VoiceSelection(reading: stamp, selection: "current", start: 84, count: 16)
        let progress = Gateway.Progress(selection: "current", pages: 16, index: 15)
        let place = try link.position(progress, in: stamp, total: 100)
        precondition(place == 99)
        reject { _ = try link.position(progress, in: UUID(), total: 100) }
        reject { _ = try link.position(progress, in: stamp, total: 99) }
        for status in [Gateway.Progress(selection: nil, pages: 0, index: 0),
                       .init(selection: "other", pages: 16, index: 0),
                       .init(selection: "current", pages: 15, index: 0),
                       .init(selection: "current", pages: 16, index: -1),
                       .init(selection: "current", pages: 16, index: 16)] {
            reject { _ = try link.position(status, in: stamp, total: 100) }
        }
        let synthetic = "test-" + UUID().uuidString
        for address in ["http://example.org", "https://name:pass@example.org", "https://example.org:0",
                        "https://example.org/#secret", "https://example.org/?k=key", "https://other@example.org",
                        "https://example.org/../v1", "https://example.org/%2e", "https://example.org\\@other.invalid",
                        "https://example.org:/", "https://example.org/v1/v1", "https://example.org/prefix//a",
                        "https://example.org:99999", "https:///example.org", "https://a b.example.org"] {
            reject { _ = try Gateway(address: address, token: synthetic) }
        }
        for token in ["", "bad key", "value\r\nX-Test: evil"] {
            reject { _ = try Gateway(address: "https://example.org", token: token) }
        }
        for suffix in ["", "/", "/v1", "/v1/", "/v1/chat/completions"] {
            let connection = try Gateway(address: "https://example.org:8443/prefix" + suffix, token: synthetic, agent: "reader")
            let request = try connection.question("my question", thread: stamp)
            let roundTrip = try Gateway(address: connection.base.absoluteString, token: synthetic, agent: "reader")
            precondition(roundTrip == connection)
            precondition(request.url?.absoluteString == "https://example.org:8443/prefix/v1/chat/completions")
            precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer " + synthetic)
            precondition(!String(decoding: request.httpBody!, as: UTF8.self).contains(synthetic))
            let payload = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
            precondition(payload["model"] as? String == "openclaw/reader")
            precondition(payload["messages"] as? [[String: String]] == [["role": "user", "content": "my question"]])
        }
        for paragraph in ["aerial 🌙 déjà vu. ", "זהו מבחן\n", "読書", "🧗🏽‍♀️", "e\u{301} "] {
            let original = String(repeating: paragraph, count: 250_000 / paragraph.utf8.count + 64)
            let reading = try Reading(title: "Sample", text: original, source: .text)
            let scripts = try reading.scripts()
            precondition(scripts.count > 1 && scripts.allSatisfy { $0.utf8.count <= Reading.partLimit })
            precondition(scripts.joined().utf8.elementsEqual(reading.text.utf8))
            let pages = reading.cards()
            let cards = pages.map(\.text)
            precondition(cards.allSatisfy { (1...140).contains($0.count) && $0.utf8.count <= 1024 })
            precondition(cards.joined().filter { !$0.isWhitespace } == reading.text.filter { !$0.isWhitespace })
            let cut = pages.count / 3
            let tail = try reading.scripts(from: pages[cut]).joined()
            precondition(tail.hasPrefix(String(cards[cut].prefix(1))))
            precondition(tail.filter { !$0.isWhitespace } == cards[cut...].joined().filter { !$0.isWhitespace })
        }
        let excerpt = try Reading(title: "Copy", text: "Earlier 🌿 words.\n\n  Start\t\there!  \n\nTwo.\n\nThree", source: .text)
        let suffix = try excerpt.scripts(from: excerpt.cards()[1])
        precondition(suffix == ["Start\t\there!  \n\nTwo.\n\nThree"])
        let searchText = try Reading(title: "Find", text: "Café\nmelody\n👓\tNORTH\nنهر", source: .text)
        let fragments = searchText.cards(limit: 3)
        let search = Reading.SearchIndex(searchText, cards: fragments)
        for (phrase, first, last) in [("cafe   MELODY", 0, 3), ("lody", 2, 3), ("👓 north", 4, 6),
                                      ("north\nنهر", 5, 7), ("نهر", 7, 7)] {
            let matches = search.find(phrase)
            precondition(matches.count == 1 && matches[0].id == first && matches[0].last == last)
        }
        for query in ["", " ", "CA FE", "cafemelody", String(repeating: "a", count: 1025)] {
            precondition(search.find(query).isEmpty)
        }
        let many = try Reading(title: "Lines", text: String(repeating: "a\n", count: 60_000), source: .text)
        let cards = many.cards().map(\.text)
        precondition(cards.count < 1000 && cards.joined().filter { $0 == "a" }.count == 60_000)
        // Reflow must still let a reader export from the exact chapter boundary.
        let lead = many.text + "\n"
        var longBook = try Reading(title: "Long", text: lead + "Dawn 🌙\nLight", source: .book)
        longBook.indexChapters([(0, "Night"), (lead.utf8.count, "Dawn")])
        let reopened = try JSONDecoder().decode(Reading.self, from: JSONEncoder().encode(longBook))
        let dawn = reopened.cards()[reopened.chapters!.last!.card]
        let ending = try reopened.scripts(from: dawn)
        precondition(ending == ["Dawn 🌙\nLight"])
        for text in [" \t\n", String(repeating: "a", count: Reading.byteLimit+1), "\0bad",
                     "a" + String(repeating: "\u{301}", count: 5000)] {
            reject { _ = try Reading(title: "x", text: text, source: .text) }
        }
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        for url in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            let bytes = try Data(contentsOf: url)
            if url.lastPathComponent.hasPrefix("valid") {
                let result = try EPUB.read(bytes, fallbackTitle: "download-123")
                precondition(result.title == "Moon & Sea" && result.author == "River Gray")
                let pages = result.cards()
                precondition(pages.map(\.text) == ["First 🌙", "Second 🌊", "First 🌙", "First 🌙"])
                precondition(result.chapters?.map(\.title) == ["First 🌙", "Second 🌊", "First 🌙"])
                precondition(result.chapters?.map(\.card) == [0, 1, 3])
                let resume = try result.scripts(from: pages[3])
                precondition(resume.count == 1 && resume[0].trimmingCharacters(in: .whitespaces) == "First 🌙")
            } else {
                reject { _ = try EPUB.read(bytes) }
            }
        }
        print("Checked assistant destinations, display selection, gateway isolation, pagination, export and EPUB boundaries.")
    }
}
