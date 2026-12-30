import Foundation
import Observation
import UserNotifications
import UIKit

/// Only Add EPUB and the reader's bookmark opt in to persistence.
enum Shelf {
    static let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtection]
    static func location() throws -> URL {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        var folder = root.appending(path: "Library", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                               attributes: [.protectionKey: FileProtectionType.complete])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        return folder.appending(path: "shelf.json")
    }
    static func load() throws -> [Reading] {
        let url = try location()
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([Reading].self, from: Data(contentsOf: url))
    }
    static func store(_ readings: [Reading]) throws {
        guard readings.count <= 100, readings.reduce(0, { $0 + $1.text.utf8.count }) <= 24_000_000
        else { throw ReadingError.full }
        do {
            let file = try location()
            if readings.isEmpty {
                if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            } else {
                try JSONEncoder().encode(readings).write(to: file, options: writeOptions)
            }
        } catch { throw ReadingError.saveFailed }
    }
}

enum LayoutFile {
    static func url() throws -> URL {
        try Shelf.location().deletingLastPathComponent().appending(path: "workspace.json")
    }
    static func load() throws -> Workspace {
        let path = try url()
        guard FileManager.default.fileExists(atPath: path.path) else { return Workspace() }
        let workspace = try JSONDecoder().decode(Workspace.self, from: Data(contentsOf: path))
        try workspace.validate()
        return workspace
    }
    static func save(_ workspace: Workspace) throws {
        try workspace.validate()
        let data = try JSONEncoder().encode(workspace)
        guard data.count <= 8_000_000 else { throw StudioError.full }
        try data.write(to: url(), options: Shelf.writeOptions)
    }
    static func erase() throws {
        let path = try url()
        if FileManager.default.fileExists(atPath: path.path) { try FileManager.default.removeItem(at: path) }
    }
}

enum Destination: Hashable { case tool(UUID), books }

@MainActor @Observable
final class LibraryStore {
    static let shared = LibraryStore()
    var tab = 0
    var path = [Destination]()
    private(set) var workspace = Workspace()
    var board: LensBoard { workspace.current }

    func open(_ tile: LensTile) {
        if tile.mode == .books { openBooks(tile.id); return }
        if tile.kind == .ask, workspace.original(.ask)?.id == tile.id {
            tab = 1
            return
        }
        tab = 0
        path = [.tool(tile.id)]
    }
    private var readerID: UUID?
    var books: LensTile {
        readerID.flatMap(workspace.tile) ?? workspace.original(.books) ?? LensTile(.books)
    }
    func openBooks(_ id: UUID? = nil) {
        readerID = id
        tab = 0
        path = [.books]
    }
    func readingSetting(_ property: WritableKeyPath<LensTile, Int>, value: Int) {
        do { try update(books) { $0[keyPath: property] = value } }
        catch { notice = error.localizedDescription }
    }
    func change(_ update: (inout Workspace) throws -> Void) throws {
        guard !unavailable else { throw ReadingError.saveFailed }
        var copy = workspace
        try update(&copy)
        try LayoutFile.save(copy)
        conversations = conversations.filter { id, _ in
            guard let tile = copy.tile(id), let before = workspace.tile(id) else { return false }
            return tile.agent == before.agent && tile.companion == before.companion
                && tile.request == before.request && tile.itemCount == before.itemCount
        }
        workspace = copy
    }
    func apply(_ update: (inout Workspace) throws -> Void) {
        do { try change(update) }
        catch { notice = error.localizedDescription }
    }
    func update(_ tile: LensTile, _ edit: (inout LensTile) throws -> Void) throws {
        try change { space in
            guard let index = space.tiles.firstIndex(where: { $0.id == tile.id }) else { throw StudioError.missing }
            guard space.tiles[index] == tile else { throw StudioError.changed }
            try edit(&space.tiles[index])
        }
    }
    func selectBoard(_ id: UUID) {
        if id != workspace.active { apply { $0.active = id } }
    }
    func pin(_ tile: LensTile) {
        apply { space in
            guard let current = space.tile(tile.id) else { throw StudioError.missing }
            space.replace(current, pin: true)
        }
    }
    func show(_ text: String, titled title: String, source: Source = .text) {
        do { read(try Reading(title: title, text: text, source: source)) }
        catch { notice = error.localizedDescription }
    }
    struct Session: Identifiable {
        let id = UUID()
        var reading: Reading?
        var draft: ReadingDraft?
    }
    var session: Session?
    func read(_ item: Reading) { session = Session(reading: item) }
    func review(_ item: Reading? = nil) { session = Session(draft: ReadingDraft(item)) }
    var incoming: Reading?
    private(set) var shelf: [Reading] = []
    private(set) var gateway: Gateway?
    private(set) var unavailable = false
    var notice: String?
    // A reply and its originating session must travel together across navigation.
    // Never persist either in the workspace or carry them to a new destination.
    private struct Conversation {
        let text: String
        let thread: UUID?
    }
    private var conversations: [UUID: Conversation] = [:]
    var replies: [UUID: String] { conversations.mapValues(\.text) }
    func thread(for id: UUID) -> UUID? { conversations[id]?.thread }
    func received(_ text: String?, for tile: LensTile, thread: UUID? = nil) {
        guard workspace.tile(tile.id) == tile else { return }
        if let profile = tile.companion, profile.route == .bridge {
            // A route owns one last reply, even if it is pinned under several names.
            for other in workspace.tiles where other.companion?.route == .bridge
                && other.companion?.destination == profile.destination {
                conversations.removeValue(forKey: other.id)
            }
        }
        conversations[tile.id] = text.map { Conversation(text: $0, thread: thread) }
    }
    private(set) var display = BoardSession()
    var resetID = UUID()
    var importID = UUID()
    var voice: Gateway.VoiceSelection?
    private(set) var voiceBusy = false

    enum VoiceAction {
        case start([String], UUID, Int)
        case resume(Gateway.VoiceSelection, UUID, Int)
        case clear
    }

    @discardableResult
    func voiceAction(_ action: VoiceAction, server: Gateway) async throws -> Int? {
        guard !voiceBusy, gateway == server else { throw GatewayError.uncertain }
        voiceBusy = true
        defer { voiceBusy = false }
        let revision = resetID
        guard try await server.probe().voiceReader else { throw GatewayError.noReader }
        try Task.checkCancellation()
        guard revision == resetID else { throw GatewayError.uncertain }
        switch action {
        case .start(let pages, let id, let start):
            let selection = try await server.beginReading(pages, in: id, start: start)
            guard revision == resetID else { throw GatewayError.uncertain }
            voice = selection
        case .resume(let expected, let id, let total):
            let status = try await server.progress()
            guard revision == resetID, voice == expected else { throw GatewayError.changedReading }
            do { return try expected.position(status, in: id, total: total) }
            catch { voice = nil; throw error }
        case .clear:
            try await server.endReading()
            guard revision == resetID else { throw GatewayError.uncertain }
            voice = nil
        }
        return nil
    }

    init() { reload() }

    func reload() {
        do {
            shelf = try Shelf.load()
            workspace = try LayoutFile.load()
            gateway = try Vault.load()
            unavailable = false
        } catch {
            unavailable = true
            notice = "Couldn’t open the local library or Keychain. Unlock this iPhone and try again. Your saved data has been left in place."
        }
    }
    func save(_ reading: Reading) throws {
        guard !unavailable else { throw ReadingError.saveFailed }
        let current = [reading] + shelf.filter { $0.id != reading.id }
        try Shelf.store(current)
        shelf = current
    }
    func addBook(_ reading: Reading) throws -> Reading {
        guard reading.source == .book else { throw ReadingError.unsupported }
        // Downloads are often renamed. Never match by file name, title or author
        // alone, or overwrite the position of a different edition.
        let book = reading.matchingBook(in: shelf)
        try save(book)
        return book
    }
    func forget(_ id: UUID) throws {
        guard !unavailable else { throw ReadingError.saveFailed }
        let remaining = shelf.filter { $0.id != id }
        try Shelf.store(remaining)
        shelf = remaining
    }
    func connect(_ connection: Gateway?) throws {
        if let connection { try Vault.save(connection) } else { try Vault.clear() }
        gateway = connection
        voice = nil
        conversations.removeAll()
        display.reset()
        display = BoardSession()
        resetID = UUID()
    }
    func erase() throws {
        try connect(nil)
        try Shelf.store([])
        shelf = []
        try LayoutFile.erase()
        workspace = Workspace()
        path = []
        unavailable = false
        importID = UUID()
        incoming = nil
        session = nil
        tab = 0
        Alerts.clear()
        readerID = nil
    }
}

@MainActor
enum Alerts {
    // Erase may run while the system permission prompt or an add request is in flight.
    // Keep a single writer for the shared notification identifier.
    private static var generation = UUID()
    private static var adding = false

    static func send(_ text: String) async throws {
        guard !adding else { throw AlertError.busy }
        adding = true
        defer { adding = false }
        let expected = generation
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert]) else { throw AlertError.denied }
        guard expected == generation, !Task.isCancelled else { throw AlertError.cleared }
        let content = UNMutableNotificationContent()
        content.title = "ClawLens"
        content.body = String(text.prefix(140))
        let timer = UNTimeIntervalNotificationTrigger(timeInterval: 8, repeats: false)
        let request = UNNotificationRequest(identifier: "glance", content: content, trigger: timer)
        try await center.add(request)
        if expected != generation || Task.isCancelled {
            center.removePendingNotificationRequests(withIdentifiers: [request.identifier])
            center.removeDeliveredNotifications(withIdentifiers: [request.identifier])
            throw AlertError.cleared
        }
    }
    static func clear() {
        generation = UUID()
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }
    enum AlertError: LocalizedError {
        case denied, busy, cleared
        var errorDescription: String? {
            switch self {
            case .denied: "Enable alerts for ClawLens in iPhone Settings, then try again."
            case .busy: "Finish the previous notification request first."
            case .cleared: "The notification was canceled."
            }
        }
    }
}

@MainActor
func copyLocally(_ text: String) {
    UIPasteboard.general.setItems([["public.utf8-plain-text": text]],
                                  options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
}
