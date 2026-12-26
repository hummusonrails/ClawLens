import Foundation
import Security

enum GatewayError: LocalizedError {
    case address, token, agent, authentication, offline, unavailable, storage, shape, limit, redirect, timeout, rate, noReader, uncertain
    case changedReading, changedBoard
    var errorDescription: String? {
        switch self {
        case .address: return "Use a trusted HTTPS base address, with no credentials, query or fragment."
        case .token: return "Enter the access token for this server. Don’t include “Bearer” or spaces."
        case .agent: return "Use an agent ID with letters, numbers, hyphens or underscores."
        case .authentication: return "Access refused. Check your token and allowed agent."
        case .offline: return "Can’t reach this server. Check the address, private network and HTTPS certificate."
        case .unavailable: return "Check that the server supports the models list and Chat Completions."
        case .storage: return "Unlock your iPhone and try again. Keychain is unavailable."
        case .shape: return "The server didn’t return a readable response."
        case .limit: return "The response was too long. Try a shorter request."
        case .redirect: return "For your privacy, ClawLens won’t follow redirects. Use the final HTTPS address."
        case .timeout: return "The server took too long. Your request may still have run."
        case .rate: return "The server is busy. Wait a moment before trying again."
        case .noReader: return "Voice reading requires the optional ClawLens bridge and a phone token."
        case .changedReading: return "The voice reading expired, ended or changed. Your place on this iPhone hasn’t moved."
        case .changedBoard: return "This board changed or expired. Refresh before trying again."
        case .uncertain: return "The connection stopped. Check the server before repeating an action."
        }
    }
}

struct Gateway: Codable, Sendable, Equatable {
    let base: URL
    let token: String
    let agent: String
    var host: String { (base.host ?? "") + (base.port.map { ":\($0)" } ?? "") }
    var model: String { agent.isEmpty ? "openclaw" : "openclaw/" + agent }
    var chatURL: URL { base.appending(path: "v1/chat/completions") }

    init(address: String, token: String, agent: String = "") throws {
        let value = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.utf8.count < 2048, value.utf8.allSatisfy({ $0 > 32 && $0 < 127 }),
              !value.contains("\\"), !value.contains("%"),
              let url = URL(string: value, encodingInvalidCharacters: false),
              url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty, host != ".",
              !value.dropFirst("https://".count).prefix(while: { $0 != "/" }).hasSuffix(":"),
              !url.absoluteString.contains("@"), url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil, (1...65535).contains(url.port ?? 443),
              !url.pathComponents.contains(".."), !url.pathComponents.contains("."),
              !url.path.contains("//"),
              url.path.utf8.allSatisfy({ Self.safe($0) || $0 == 47 || $0 == 46 })
        else { throw GatewayError.address }
        let key = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.utf8.count <= 2048,
              key.utf8.allSatisfy({ $0 > 32 && $0 < 127 }) else { throw GatewayError.token }
        let target = agent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard target.utf8.count <= 64, target.utf8.allSatisfy(Self.safe) else { throw GatewayError.agent }
        var normalized = url
        let path = normalized.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if path == "v1/chat/completions" || path.hasSuffix("/v1/chat/completions") {
            normalized = normalized.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        } else if path == "v1" || path.hasSuffix("/v1") {
            normalized = normalized.deletingLastPathComponent()
        }
        // Normalization must be stable when the Keychain entry is revalidated.
        let prefix = normalized.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard prefix != "v1", !prefix.hasSuffix("/v1"), prefix != "v1/chat/completions",
              !prefix.hasSuffix("/v1/chat/completions") else { throw GatewayError.address }
        base = normalized
        self.token = key
        self.agent = target
    }

    private static func safe(_ c: UInt8) -> Bool {
        (65...90).contains(c) || (97...122).contains(c) || (48...57).contains(c) || c == 45 || c == 95
    }

    struct Discovery: Decodable {
        struct Model: Decodable { let id: String }
        struct Features: Decodable {
            let voiceReader: Int?
            let board: Int?
            let advisors: Int?
        }
        let data: [Model]
        let clawlens: Features?
        var voiceReader: Bool { clawlens?.voiceReader == 1 }
        var board: Bool { clawlens?.board == 1 }
        var advisors: Bool { clawlens?.advisors == 1 }
    }
    private struct Completion: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String }
            let message: Message
        }
        let choices: [Choice]
    }

    func probe() async throws -> Discovery {
        let data = try await exchange(request("v1/models"))
        guard let discovery = try? JSONDecoder().decode(Discovery.self, from: data),
              !discovery.data.isEmpty, discovery.data.allSatisfy({ !$0.id.isEmpty }) else { throw GatewayError.shape }
        return discovery
    }

    func question(_ question: String, thread: UUID) throws -> URLRequest {
        let prompt = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, prompt.utf8.count <= 8_000 else { throw GatewayError.limit }
        return try request("v1/chat/completions", method: "POST", body: [
            "model": model, "user": "clawlens-" + thread.uuidString,
            "messages": [["role": "user", "content": prompt]], "stream": false
        ])
    }

    func ask(_ prompt: String, thread: UUID) async throws -> String {
        let data = try await exchange(question(prompt, thread: thread))
        guard let raw = try? JSONDecoder().decode(Completion.self, from: data).choices.first?.message.content,
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw GatewayError.shape }
        return raw
    }

    struct Progress: Decodable, Sendable {
        let selection: String?
        let pages: Int
        let index: Int
    }

    /// An ephemeral link to a specific reading, never saved alongside the document.
    struct VoiceSelection: Sendable, Equatable {
        let reading: UUID
        let selection: String
        let start: Int
        let count: Int

        func position(_ progress: Progress, in item: UUID, total: Int) throws -> Int {
            guard reading == item, progress.selection == selection, progress.pages == count,
                  start >= 0, (1...500).contains(count), start <= total, total - start >= count,
                  (0..<count).contains(progress.index) else { throw GatewayError.changedReading }
            return start + progress.index
        }
    }

    /// The reading endpoint is only available on an explicitly selected personal bridge.
    func beginReading(_ pages: [String], in reading: UUID, start: Int) async throws -> VoiceSelection {
        guard !pages.isEmpty, pages.count <= 500 else { throw GatewayError.limit }
        let update = try request("v1/reading", method: "PUT", body: ["pages": pages])
        guard let body = update.httpBody, body.count <= 512 * 1024 else { throw GatewayError.limit }
        let data = try await exchange(update)
        guard let result = try? JSONDecoder().decode(Progress.self, from: data),
              result.pages == pages.count, result.index == 0, let selection = result.selection,
              selection.utf8.count == 64, selection.allSatisfy(\.isHexDigit)
        else { throw GatewayError.noReader }
        return VoiceSelection(reading: reading, selection: selection, start: start, count: pages.count)
    }

    func progress() async throws -> Progress {
        let data = try await exchange(request("v1/reading"))
        guard let result = try? JSONDecoder().decode(Progress.self, from: data) else { throw GatewayError.noReader }
        return result
    }

    func endReading() async throws {
        let data = try await exchange(request("v1/reading", method: "DELETE"))
        guard (try? JSONDecoder().decode([String: Int].self, from: data))?["pages"] == 0
        else { throw GatewayError.noReader }
    }

    private func request(_ path: String, method: String = "GET", body: [String: Any]? = nil) throws -> URLRequest {
        var request = URLRequest(url: base.appending(path: path))
        request.httpMethod = method
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return request
    }

    private func exchange(_ request: URLRequest) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 75
        let session = URLSession(configuration: config, delegate: DirectConnection(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { throw GatewayError.shape }
            switch http.statusCode {
            case 200...299: break
            case 300...399: throw GatewayError.redirect
            case 401, 403: throw GatewayError.authentication
            case 409:
                if request.url?.path.contains("/v1/advisors/") == true { throw ConsultError.conflict }
                throw GatewayError.changedBoard
            case 429: throw GatewayError.rate
            default: throw GatewayError.unavailable
            }
            let maximum = 512 * 1024
            guard http.expectedContentLength <= maximum else { throw GatewayError.limit }
            var data = Data()
            for try await byte in bytes {
                guard data.count < maximum else { throw GatewayError.limit }
                data.append(byte)
            }
            return data
        } catch let error as GatewayError { throw error }
        catch let error as ConsultError { throw error }
        catch let error as URLError where error.code == .timedOut { throw GatewayError.timeout }
        catch let error as URLError where [.cannotFindHost, .cannotConnectToHost, .notConnectedToInternet,
                                            .serverCertificateUntrusted, .secureConnectionFailed].contains(error.code) {
            throw GatewayError.offline
        } catch { throw GatewayError.uncertain }
    }
}

extension Gateway {
    private struct Roster: Decodable { let items: [AdvisorListing] }
    enum ConsultAction: String { case ask, reply, clear }

    func advisors() async throws -> [AdvisorListing] {
        guard try await probe().advisors else { throw ConsultError.missing }
        try Task.checkCancellation()
        let data = try await exchange(request("v1/advisors"))
        guard let list = try? JSONDecoder().decode(Roster.self, from: data).items,
              list.count <= 12, Set(list.map(\.id)).count == list.count, list.allSatisfy({ $0.valid })
        else { throw GatewayError.shape }
        return list
    }

    func otherAgent(_ id: String) async throws -> Gateway {
        let primary = agent.isEmpty ? "main" : agent
        guard !id.isEmpty, primary.lowercased() != id.lowercased(), try await probe().clawlens == nil
        else { throw ConsultError.primary }
        return try Gateway(address: base.absoluteString, token: token, agent: id)
    }

    func consult(_ action: ConsultAction, route: AdvisorListing, previous: String? = nil,
                 question: String = "", followUp: Bool = false) async throws -> Consultation {
        guard route.valid else { throw ConsultError.identifier }
        if action == .ask {
            guard !question.cleaned.isEmpty, question.unicodeScalars.count <= 1400 else { throw ConsultError.tooLong }
            guard try await advisors().contains(route) else { throw ConsultError.unknown }
        }
        try Task.checkCancellation()
        let input = try request("v1/advisors/" + action.rawValue, method: "POST", body: [
            "id": route.id, "previous": previous ?? "", "question": question, "followUp": followUp
        ])
        let data = try await exchange(input)
        guard let result = try? JSONDecoder().decode(Consultation.self, from: data),
              result.valid, action != .clear || result.state == .empty else { throw GatewayError.shape }
        return result
    }
}

extension Gateway {
    enum DisplayAction: String {
        case home, previous, next, tap, extend, finish, display, audience, end
    }
    var displayURL: URL { base.appending(path: "lens", directoryHint: .isDirectory) }
    var audienceURL: URL { base.appending(path: "slides", directoryHint: .isDirectory) }

    private func boardRequest(_ request: URLRequest) async throws -> BoardState {
        let bytes = try await exchange(request)
        guard let state = try? JSONDecoder().decode(BoardState.self, from: bytes), state.valid
        else { throw GatewayError.shape }
        return state
    }

    func board(check: Bool = true) async throws -> BoardState {
        if check {
            guard try await probe().board else { throw BoardError.missing }
            try Task.checkCancellation()
        }
        return try await boardRequest(request("v1/board"))
    }

    func startBoard(_ payload: BoardPayload) async throws -> BoardState {
        let data = try payload.encoded()
        guard try await board().view == nil else { throw BoardError.active }
        try Task.checkCancellation()
        var update = try request("v1/board", method: "PUT")
        update.setValue("application/json", forHTTPHeaderField: "Content-Type")
        update.httpBody = data
        let result = try await boardRequest(update)
        guard result.view != nil, result.displayCode != nil, result.voice == payload.voice,
              result.audience == payload.audience, payload.audience == (result.audienceCode != nil)
        else { throw GatewayError.shape }
        return result
    }

    func control(_ action: DisplayAction, at view: BoardState.View) async throws -> BoardState {
        if action == .end {
            var end = try request("v1/board", method: "DELETE")
            end.setValue("\"\(view.selection)\"", forHTTPHeaderField: "If-Match")
            let result = try await boardRequest(end)
            guard result.view == nil else { throw GatewayError.changedBoard }
            return result
        }
        let route = action == .display || action == .audience ? "relink" : "control"
        let change = try request("v1/board/" + route, method: "POST", body: [
            "selection": view.selection, "revision": view.revision, "action": action.rawValue
        ])
        let result = try await boardRequest(change)
        guard let updated = result.view, updated.selection == view.selection, updated.revision > view.revision
        else { throw GatewayError.changedBoard }
        return result
    }
}

private final class DirectConnection: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum Vault {
    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: Bundle.main.bundleIdentifier ?? "ClawLens",
         kSecAttrAccount: "connection", kSecAttrSynchronizable: false]
    }
    static func load() throws -> Gateway? {
        var request = query
        request[kSecReturnData] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data,
              let saved = try? JSONDecoder().decode(Gateway.self, from: data) else { throw GatewayError.storage }
        return try Gateway(address: saved.base.absoluteString, token: saved.token, agent: saved.agent)
    }
    static func save(_ gateway: Gateway) throws {
        let fields: [CFString: Any] = [kSecValueData: try JSONEncoder().encode(gateway),
                                        kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemUpdate(query as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            guard SecItemAdd(query.merging(fields) { _, new in new } as CFDictionary, nil) == errSecSuccess
            else { throw GatewayError.storage }
        } else if status != errSecSuccess { throw GatewayError.storage }
    }
    static func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw GatewayError.storage }
    }
}
