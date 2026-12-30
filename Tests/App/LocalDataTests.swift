import XCTest
import UIKit
@testable import ClawLens

@MainActor
final class LocalDataTests: XCTestCase {
    func testSwitchingAssistantsInvalidatesTheThreadAndStaleEditors() async throws {
        let store = LibraryStore()
        let file = try LayoutFile.url()
        try XCTSkipIf(store.unavailable || store.gateway != nil || !store.shelf.isEmpty ||
                      FileManager.default.fileExists(atPath: file.path), "Use an empty simulator")
        let original = try XCTUnwrap(store.workspace.original(.secondOpinion))
        try store.update(original) { $0.companion = Companion(route: .direct, destination: "second") }
        defer { try? LayoutFile.erase() }
        let configured = try XCTUnwrap(store.workspace.tile(original.id))
        let session = UUID()
        store.received("Visible only until reset", for: configured, thread: session)
        XCTAssertEqual(store.thread(for: original.id), session)
        XCTAssertThrowsError(try store.update(original) { $0.companion = nil })
        let restored = LibraryStore()
        XCTAssertEqual(restored.workspace.tile(original.id), configured)
        XCTAssertTrue(restored.replies.isEmpty)
        try store.update(configured) { $0.companion = Companion(route: .bridge, destination: "next") }
        store.received("Late answer", for: configured, thread: session)
        XCTAssertTrue(store.replies.isEmpty)
        XCTAssertNil(store.thread(for: original.id))
        let latest = try XCTUnwrap(store.workspace.tile(original.id))
        store.received("Temporary", for: latest)
        try store.erase()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(store.replies.isEmpty)
        XCTAssertNil(store.workspace.original(.secondOpinion)?.companion)
    }

    /// Never replace a person's connection or operate on a populated simulator.
    func testSavedDataIsOptInAndCanBeRemoved() async throws {
        let store = LibraryStore()
        try XCTSkipIf(store.unavailable || !store.shelf.isEmpty || store.gateway != nil, "Use an empty simulator")
        var reading = try Reading(title: "Sample", text: "North\nSouth", source: .text)
        store.read(reading)
        XCTAssertTrue(LibraryStore().shelf.isEmpty)
        let server = try Gateway(address: "https://example.invalid/v1", token: UUID().uuidString)
        try store.connect(server)
        defer { try? store.connect(nil) }
        XCTAssertTrue(try Vault.load() == server)
        let newServer = try Gateway(address: "https://other.invalid", token: UUID().uuidString)
        try store.connect(newServer)
        XCTAssertTrue(try Vault.load() == newServer)
        try store.save(reading)
        defer { try? store.forget(reading.id) }
        reading.position = 1
        try store.save(reading)
        let snapshot = LibraryStore()
        XCTAssertEqual(snapshot.shelf.count, 1)
        XCTAssertEqual(snapshot.shelf.first?.position, 1)
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: false).appending(path: "Library")
        let url = directory.appending(path: "shelf.json")
        let documents = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(documents.contains(newServer.token))
        XCTAssertTrue(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        // Simulator volumes can report no protection class. A passcode-enabled
        // iPhone is required to validate actual locked-device behavior.
        XCTAssertEqual(Shelf.writeOptions, [.atomic, .completeFileProtection])
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        if let protection = attributes[.protectionKey] as? FileProtectionType {
            XCTAssertEqual(protection, .complete)
        }
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: Bundle.main.bundleIdentifier!,
            kSecAttrAccount: "connection", kSecReturnAttributes: true
        ]
        var value: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching(query as CFDictionary, &value), errSecSuccess)
        let metadata = try XCTUnwrap(value as? [CFString: Any])
        XCTAssertEqual(metadata[kSecAttrAccessible] as? String, kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        try store.forget(reading.id)
        try store.connect(nil)
        XCTAssertNil(try Vault.load())
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testAddingTheSameBookAfterRelaunchKeepsItsPlaceAndOtherEditions() throws {
        let store = LibraryStore()
        try XCTSkipIf(store.unavailable || !store.shelf.isEmpty || store.gateway != nil, "Use an empty simulator")
        defer { try? Shelf.store([]) }
        var original = try Reading(title: "Night", text: "Dusk 🌙\nDawn", source: .book, author: "River Gray")
        original.indexChapters([(0, "Dusk"), ("Dusk 🌙\n".utf8.count, "Dawn")])
        // The old shelf encoded no chapter or author keys. An upgrade must
        // recover them without changing a saved title, identity or position.
        var saved = try Reading(title: "My edition", text: original.text, source: .book)
        saved.position = 1
        try store.save(saved)
        let updated = try LibraryStore().addBook(original)
        XCTAssertEqual(updated.id, saved.id)
        XCTAssertEqual(updated.title, saved.title)
        XCTAssertEqual(updated.chapter?.title, "Dawn")
        let other = try Reading(title: saved.title, text: "Dusk\nA new ending", source: .book)
        _ = try LibraryStore().addBook(other)
        let reopened = LibraryStore()
        let renamed = try Reading(title: "download", text: original.text, source: .book)
        let kept = try reopened.addBook(renamed)
        XCTAssertEqual(kept.id, saved.id)
        XCTAssertEqual(kept.author, original.author)
        XCTAssertEqual(kept.chapter?.title, "Dawn")
        XCTAssertEqual(kept.position, 1)
        XCTAssertEqual(LibraryStore().shelf.map(\.id), [saved.id, other.id])
        XCTAssertThrowsError(try reopened.addBook(.blueHour))
        try reopened.forget(saved.id)
        XCTAssertEqual(LibraryStore().shelf.map(\.id), [other.id])
    }

    func testProtectionCoversPresentedContent() async throws {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first
        else { throw XCTSkip("A visible simulator window is required") }
        let anchor = PrivacyCurtain.Anchor()
        window.addSubview(anchor)
        let modal = UIView(frame: window.bounds)
        window.addSubview(modal)
        defer { anchor.revealContent(); modal.removeFromSuperview(); anchor.removeFromSuperview() }
        anchor.hideContent()
        let top = try XCTUnwrap(window.subviews.last as? UILabel)
        XCTAssertEqual(top.frame, window.bounds)
        XCTAssertEqual(top.backgroundColor?.cgColor.alpha, 1)
        anchor.revealContent()
        XCTAssertFalse(window.subviews.contains(top))
    }

    func testTextPDFAndNonImages() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Guide.pdf")
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 600))
        try renderer.writePDF(to: url) { context in
            for page in ["First page", "Second page"] {
                context.beginPage()
                page.draw(at: CGPoint(x: 30, y: 30), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
            }
        }
        let reading = try await Importer.document(url)
        XCTAssertEqual(reading.cards().map(\.text), ["First page", "Second page"])
        let text = folder.appending(path: "Notes.txt")
        try Data("\u{FEFF}Café\r\n北".utf8).write(to: text)
        let note = try await Importer.document(text)
        XCTAssertEqual(note.text, "Café\n北")
        do {
            _ = try await Importer.scan(Data(contentsOf: text))
            XCTFail("accepted non-image content")
        } catch ReadingError.unreadable {}
    }
}
