import Foundation

enum AssistantChoice: String, Identifiable, CaseIterable, Codable {
    case dot = "Dot", duet = "Claude Duet", muse = "Muse", gemini = "Gemini"
    case copilot = "Copilot", grok = "Grok Bot", custom = "Custom"
    var id: String { rawValue }
    var company: String {
        switch self {
        case .dot: "OpenAI"
        case .duet: "Anthropic"
        case .muse: "Meta"
        case .gemini: "Google"
        case .copilot: "Microsoft"
        case .grok: "xAI"
        case .custom: "Your choice"
        }
    }

    var shortID: String {
        switch self {
        case .duet: "duet"
        case .grok: "grok"
        case .custom: ""
        default: rawValue.lowercased()
        }
    }

    var guidance: [String] {
        switch self {
        case .dot:
            ["Open your personal dot in ChatGPT. You can also use a connected Slack direct message.",
             "For email, open the dot’s profile on desktop. Under contact info, connect Email if available. Copy the exact address assigned to your dot.",
             "Send from the address on your account. Your dot can remember context across its connected channels."]
        case .duet:
            ["Open Claude Duet on iPhone or the web. Sign in and check that Duet is available on your plan.",
             "Choose your main conversation or a channel. Paste the reviewed question, then send it there. Channels share memory.",
             "For replies inside ClawLens, connect your own relay. A Claude model in OpenClaw has a separate conversation."]
        case .muse:
            ["Open your Muse conversation in the app or WhatsApp.",
             "For email, ask Muse to set up its own address. Verify your sending account in Muse and copy the exact muse.ai address.",
             "Choose that verified From account in Mail. Check any follow-up approvals in Muse."]
        case .gemini:
            ["Sign in to Gemini with an eligible personal account. Choose Agent in the sidebar if available.",
             "Review the requested connections and permissions. The agent chat carries context between visits.",
             "Paste your reviewed question there. Check the task and any requested approvals in Gemini."]
        case .copilot:
            ["Open Copilot and sign in with your own account.",
             "Paste the reviewed question in your chat. For longer work, use Tasks if available.",
             "Monitor progress and handle approvals in Copilot. Review before accepting changes."]
        case .grok:
            ["Choose the intended Bot in Grok. Check who else has access before sharing a private question.",
             "If your account supports email, set up the Bot’s address in Connect apps. Verify the address and any rules for incoming mail.",
             "Check the Bot’s conversation for the result. Email delivery alone may not start a task."]
        case .custom:
            ["Choose a name and how to contact the assistant.",
             "You can paste a reviewed question into another app or use an address you have verified.",
             "For in-app answers, use a separate OpenClaw agent or a named route set up on your bridge."]
        }
    }

    var guide: URL? {
        let value: String
        switch self {
        case .dot: value = "https://learn.chatgpt.com/docs/dots/channels"
        case .duet: value = "https://support.claude.com/en/articles/17631495-get-started-with-claude-duet"
        case .muse: value = "https://www.meta.com/help/superintelligence/1149305437517250/"
        case .gemini: value = "https://support.google.com/gemini/answer/19051148?hl=en"
        case .copilot: value = "https://support.microsoft.com/en-us/microsoft-365-copilot/using-copilot-tasks"
        case .grok: value = "https://docs.grok.com/grok-bot/computer-and-apps"
        case .custom: value = "https://docs.openclaw.ai/cli/agents"
        }
        return URL(string: value)
    }

    var emailHost: String? {
        switch self {
        case .dot: "dotmail.com"
        case .muse: "muse.ai"
        case .grok: "mail.grokbot.com"
        default: nil
        }
    }
}

enum AssistantRoute: String, Identifiable, Codable, CaseIterable {
    case copy = "Copy for another app", mail = "Draft in Mail"
    case bridge = "ClawLens bridge", direct = "OpenClaw agent"
    var id: String { rawValue }
    var needsServer: Bool { self == .bridge || self == .direct }
    var explanation: String {
        switch self {
        case .copy: "Review, copy and paste in your assistant’s own app. You can paste its answer here for G2."
        case .mail: "ClawLens opens a draft. Check the From and To addresses before sending in Mail. Bring a reply back by pasting it."
        case .bridge: "Choose a named route on your private bridge. Check the destination with the owner. Replies can also appear on G2 if voice is enabled."
        case .direct: "Talk to a different agent on your OpenClaw server. Its model, tools, memory and costs depend on your server setup."
        }
    }
}

struct Companion: Codable, Equatable {
    var choice: AssistantChoice = .dot
    var name = "Dot"
    var route: AssistantRoute = .copy
    var destination = ""

    var options: [AssistantRoute] {
        AssistantRoute.allCases.filter { $0 != .mail || choice.emailHost != nil || choice == .custom }
    }

    func validate() throws {
        guard name == name.cleaned, (1...32).contains(name.count), !name.contains(where: \.isNewline),
              options.contains(route) else { throw ConsultError.name }
        switch route {
        case .copy: guard destination.isEmpty else { throw ConsultError.address }
        case .mail:
            let pieces = destination.split(separator: "@", omittingEmptySubsequences: false)
            guard destination.utf8.count <= 254, pieces.count == 2, !pieces[0].isEmpty, pieces[0].count <= 64,
                  !pieces[0].hasPrefix("."), !pieces[0].hasSuffix("."), !destination.contains(".."),
                  pieces[0].utf8.allSatisfy({ Self.validID($0) || $0 == 46 || $0 == 43 })
            else { throw ConsultError.address }
            let host = pieces[1].lowercased()
            let labels = host.split(separator: ".", omittingEmptySubsequences: false)
            guard labels.count >= 2, labels.allSatisfy({ label in
                (1...63).contains(label.count) && !label.hasPrefix("-") && !label.hasSuffix("-")
                    && label.utf8.allSatisfy { Self.validID($0) && $0 != 95 }
            }) else { throw ConsultError.address }
            if let expected = choice.emailHost {
                guard host == expected || (choice == .dot && host.hasSuffix("." + expected)) else {
                    throw ConsultError.domain(expected)
                }
            }
        case .direct, .bridge:
            guard (1...64).contains(destination.utf8.count), destination.utf8.allSatisfy(Self.validID)
            else { throw ConsultError.identifier }
            if route == .bridge && !AdvisorListing(id: destination, voice: false, relay: false).valid {
                throw ConsultError.unknown
            }
        }
    }

    private static func validID(_ c: UInt8) -> Bool {
        (65...90).contains(c) || (97...122).contains(c) || (48...57).contains(c) || c == 45 || c == 95
    }
}

enum ConsultError: LocalizedError {
    case name, address, domain(String), identifier, missing, primary, unknown, conflict, tooLong
    var errorDescription: String? {
        switch self {
        case .name: "Choose a name from 1 to 32 characters and a supported route."
        case .address: "Enter the single, verified email address for your assistant."
        case .domain(let host): "Check your assistant’s address. The expected domain is " + host + "."
        case .identifier: "Enter an agent ID of up to 64 letters, digits, hyphens or underscores."
        case .missing: "Connect a server with a secondary agent route. Check the bridge guide for setup."
        case .primary: "Choose a different agent from your primary one. With the bridge, select a named route instead."
        case .unknown: "This server didn’t report the selected agent. Check the configuration and refresh."
        case .conflict: "The conversation changed or another question is pending. Check Last reply before sending again."
        case .tooLong: "Keep bridge questions to 1,400 characters or less."
        }
    }
}

struct AdvisorListing: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let voice: Bool
    let relay: Bool
    var valid: Bool {
        guard (1...32).contains(id.utf8.count), let first = id.utf8.first, (97...122).contains(first)
        else { return false }
        return id.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 }
    }
    var kind: String { relay ? "Message relay" : "OpenClaw agent" }
}

struct Consultation: Decodable, Equatable, Sendable {
    enum Status: String, Decodable { case empty, sending, waiting, answered, paused, stalled, uncertain }
    let state: Status
    var receipt: String?
    var answer: String?
    var waiting: Bool { state == .sending || state == .waiting }
    var valid: Bool {
        if state == .empty { return receipt == nil && answer == nil }
        guard let receipt, receipt.utf8.count == 64, receipt.allSatisfy(\.isHexDigit) else { return false }
        return state == .answered ? !(answer?.cleaned.isEmpty ?? true) : answer == nil
    }
    var description: String {
        switch state {
        case .sending: "Sending your reviewed question…"
        case .waiting: "Waiting for a reply. You can leave this screen and check later."
        case .answered: "Last reply"
        case .empty: "No recent questions"
        case .paused: "The assistant is paused. Nothing was sent."
        case .stalled, .uncertain: "Delivery is uncertain. Check the original conversation before trying again."
        }
    }
}
