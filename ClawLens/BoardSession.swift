import Foundation
import Observation

/// The private phone token stays in the gateway. Pairing codes only survive in
/// memory while the display is unpaired. An old poll can never replace a tap.
@MainActor @Observable
final class BoardSession {
    private(set) var state: BoardState?
    private(set) var busy = false
    private(set) var warning: String?
    private var active = true
    private var generation = UUID()
    private var displayUntil = Date.distantPast
    private var audienceUntil = Date.distantPast

    var view: BoardState.View? { state?.view }

    func reset() {
        active = false
        generation = UUID()
        state = nil
        warning = nil
    }

    private func adopt(_ next: BoardState) {
        let now = Date()
        var updated = next
        if next.view?.selection != view?.selection || next.view == nil {
            displayUntil = .distantPast
            audienceUntil = .distantPast
        }
        if next.displayCode != nil { displayUntil = now.addingTimeInterval(295) }
        else if !next.connected && now < displayUntil { updated.displayCode = state?.displayCode }
        if next.audienceCode != nil { audienceUntil = now.addingTimeInterval(295) }
        else if !next.presenting && now < audienceUntil { updated.audienceCode = state?.audienceCode }
        state = updated
        warning = nil
    }

    func monitor(_ server: Gateway) async {
        while active && view != nil && !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(1))
                guard active, view != nil, !busy else { continue }
                let start = generation
                do {
                    let next = try await server.board(check: false)
                    guard !Task.isCancelled, active, start == generation else { return }
                    guard next.view == nil || next.view?.selection == view?.selection else {
                        state = nil
                        warning = "The active board changed. Use Check live board to open it."
                        return
                    }
                    adopt(next)
                } catch {
                    if !Task.isCancelled, active, generation == start {
                        warning = "Can’t refresh the display. Check your connection before using the remote."
                    }
                    return
                }
            } catch { return }
        }
    }

    private func write(_ request: () async throws -> BoardState) async throws {
        guard active, !busy else { throw BoardError.stale }
        busy = true
        generation = UUID()
        defer { busy = false }
        let result = try await request()
        guard active else { throw BoardError.stale }
        adopt(result)
    }

    func check(_ server: Gateway) async throws {
        try await write { try await server.board() }
    }

    func start(_ payload: BoardPayload, server: Gateway) async throws {
        try await write { try await server.startBoard(payload) }
    }

    func perform(_ action: Gateway.DisplayAction, server: Gateway, shown: BoardState.View) async throws {
        guard view?.selection == shown.selection, action == .end || view?.revision == shown.revision
        else { throw GatewayError.changedBoard }
        try await write { try await server.control(action, at: shown) }
    }
}
