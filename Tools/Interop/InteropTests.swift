import XCTest
@testable import ClawLens

/// Runs only in the short-lived simulator created by make interop. Fixture constants
/// are unique to this test process. The production client uses normal TLS validation.
@MainActor
final class InteropTests: XCTestCase {
    func testPhoneAndGlassesUseSeparateSessions() async throws {
        let phone = try Gateway(address: fixtureBase + "/v1", token: fixturePhone)
        let glasses = try Gateway(address: fixtureBase + "/v1/chat/completions", token: fixtureGlasses)
        let phoneFeatures = try await phone.probe()
        let glassesFeatures = try await glasses.probe()
        XCTAssertTrue(phoneFeatures.voiceReader)
        XCTAssertFalse(glassesFeatures.voiceReader)
        let answer = try await phone.ask("Phone question", thread: UUID())
        XCTAssertEqual(answer, "Phone reply")
        let store = LibraryStore()
        XCTAssertFalse(store.unavailable)
        guard store.gateway == nil, store.shelf.isEmpty else { return XCTFail("Use only a new simulator") }
        try store.connect(phone)
        defer { try? store.erase() }
        let reading = try Reading(title: "Test", text: "Beginning\nAt sea\nAt dusk\nHome", source: .text)
        try await store.voiceAction(.start(reading.cards().dropFirst().map(\.text), reading.id, 1), server: phone)
        let selection = try XCTUnwrap(store.voice)
        let current = try await glasses.ask("Read page.", thread: UUID())
        XCTAssertEqual(current, "1/3  At sea")
        let advanced = try await glasses.ask("Next page!", thread: UUID())
        XCTAssertEqual(advanced, "2/3  At dusk")
        let synced = try await store.voiceAction(.resume(selection, reading.id, 4), server: phone)
        XCTAssertEqual(synced, 2)
        do {
            try await glasses.endReading()
            XCTFail("A glasses token cleared the phone API")
        } catch GatewayError.authentication {}
        try await store.voiceAction(.clear, server: phone)
        let cleared = try await phone.progress()
        XCTAssertNil(cleared.selection)
        XCTAssertEqual(cleared.pages, 0)
        let regular = try await glasses.ask("Glasses question", thread: UUID())
        XCTAssertEqual(regular, "Glasses reply")
    }

    func testSecondAssistantAndReviewedBoardStaySeparate() async throws {
        let phone = try Gateway(address: fixtureBase, token: fixturePhone)
        let glasses = try Gateway(address: fixtureBase, token: fixtureGlasses)
        let features = try await phone.probe()
        XCTAssertTrue(features.advisors && features.board)
        let routes = try await phone.advisors()
        let editor = try XCTUnwrap(routes.first)
        XCTAssertEqual(editor, AdvisorListing(id: "editor", voice: true, relay: false))
        do {
            _ = try await phone.otherAgent("reviewer")
            XCTFail("A bridge route allowed an arbitrary agent override")
        } catch ConsultError.primary {}
        let first = try await phone.consult(.ask, route: editor, question: "One more view")
        var reply = first
        for _ in 0..<24 where reply.waiting {
            try await Task.sleep(for: .milliseconds(150))
            reply = try await phone.consult(.reply, route: editor)
        }
        XCTAssertEqual(reply.answer, "Second reply")
        XCTAssertEqual(reply.receipt, first.receipt)
        do {
            _ = try await phone.consult(.ask, route: editor, question: "One more view")
            XCTFail("Duplicate request accepted")
        } catch ConsultError.conflict {}
        let removed = try await phone.consult(.clear, route: editor, previous: first.receipt)
        XCTAssertEqual(removed.state, .empty)

        var slides = LensTile(.slides)
        slides.text = "One | First private cue\nTwo | Second private cue"
        let item = try BoardPayload.item(slides, reply: nil, note: nil, now: Date())
        let session = BoardSession()
        try await session.start(BoardPayload(title: "Slides", items: [item], voice: true, audience: true), server: phone)
        let shown = try XCTUnwrap(session.view)
        XCTAssertEqual(shown.text, "First private cue")
        let code = try XCTUnwrap(session.state?.displayCode)
        XCTAssertNotEqual(session.state?.audienceCode, code)
        do {
            _ = try await glasses.board(check: false)
            XCTFail("Glasses exposed phone controls")
        } catch GatewayError.authentication {}
        try await session.perform(.next, server: phone, shown: shown)
        XCTAssertEqual(session.view?.text, "Second private cue")
        do {
            _ = try await phone.control(.previous, at: shown)
            XCTFail("Stale control succeeded")
        } catch GatewayError.changedBoard {}
        try await session.perform(.display, server: phone, shown: XCTUnwrap(session.view))
        XCTAssertNotEqual(session.state?.displayCode, code)
        try await session.perform(.end, server: phone, shown: XCTUnwrap(session.view))
        XCTAssertNil(session.state?.displayCode)
        XCTAssertNil(session.view)
    }

    func testBookResumeUsesTheOriginalRangeOnlyWhileThatBoardIsLive() async throws {
        let phone = try Gateway(address: fixtureBase + "/v1", token: fixturePhone)
        var book = try Reading(title: "Garden", text: "Preface\nSeeds\nLeaves\nFruits\nIndex", source: .book)
        book.position = 2
        let payload = try BoardPayload.reading(title: book.title, pages: book.cards(), start: book.position,
                                              count: 2, seconds: 12)
        let session = BoardSession()
        try await session.start(payload, server: phone, reading: book)
        XCTAssertEqual(session.view?.text, "Leaves")
        XCTAssertEqual(session.view?.seconds, 12)
        XCTAssertEqual(session.state?.voice, false)
        XCTAssertEqual(session.state?.audience, false)
        try await session.perform(.tap, server: phone, shown: XCTUnwrap(session.view))
        XCTAssertEqual(session.view?.running, true)
        try await session.perform(.tap, server: phone, shown: XCTUnwrap(session.view))
        XCTAssertEqual(session.view?.running, false)
        try await session.perform(.next, server: phone, shown: XCTUnwrap(session.view))
        book.position = 0
        XCTAssertEqual(session.view?.text, "Fruits")
        XCTAssertEqual(session.readingPosition(for: book.id), 3)
        XCTAssertNil(session.readingPosition(for: UUID()))
        try await session.perform(.end, server: phone, shown: XCTUnwrap(session.view))
        XCTAssertNil(session.readingPosition(for: book.id))
    }

    func testExchangeRejectsRedirectsWrongTokenAndOversizedStreams() async throws {
        do {
            _ = try await Gateway(address: fixtureBase + "/moved", token: fixturePhone).probe()
            XCTFail("Followed a redirect")
        } catch GatewayError.redirect {}
        do {
            _ = try await Gateway(address: fixtureBase, token: UUID().uuidString).probe()
            XCTFail("Connected without a valid token")
        } catch GatewayError.authentication {}
        do {
            _ = try await Gateway(address: fixtureBase + "/excess", token: fixturePhone).probe()
            XCTFail("Did not limit a chunked response")
        } catch GatewayError.limit {}
    }
}
