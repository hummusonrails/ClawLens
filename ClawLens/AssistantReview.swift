import SwiftUI
import MessageUI

struct MailDraft: Identifiable, UIViewControllerRepresentable {
    let id = UUID()
    let to: String
    let question: String
    let finished: (MFMailComposeResult) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finished) }
    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setToRecipients([to])
        controller.setSubject("A question")
        controller.setMessageBody(question, isHTML: false)
        return controller
    }
    func updateUIViewController(_ uiViewController: MFMailComposeViewController, context: Context) {}

    @MainActor final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let finished: (MFMailComposeResult) -> Void
        init(_ finished: @escaping (MFMailComposeResult) -> Void) { self.finished = finished }
        nonisolated func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult,
                                               error: (any Error)?) {
            let code = error == nil ? result.rawValue : MFMailComposeResult.failed.rawValue
            Task { @MainActor in finished(MFMailComposeResult(rawValue: code) ?? .failed) }
        }
    }
}

struct AssistantDraft: Identifiable {
    let id = UUID()
    let profile: Companion
    let route: AdvisorListing?
    let server: Gateway
    let revision: UUID
    let thread: UUID
    let previous: String?
    let followUp: Bool
    let text: String
}

struct AssistantReview: View {
    let draft: AssistantDraft
    let send: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var library
    @State private var text: String
    init(draft: AssistantDraft, send: @escaping (String) -> Void) {
        self.draft = draft
        self.send = send
        _text = State(initialValue: draft.text)
    }

    var body: some View {
        let profile = draft.profile
        let tooLong = profile.route == .bridge ? text.cleaned.unicodeScalars.count > 1400 : text.cleaned.utf8.count > 8000
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Assistant", value: profile.name)
                    LabeledContent("Server", value: draft.server.host)
                    LabeledContent(draft.route?.kind ?? "OpenClaw agent", value: profile.destination)
                    if let route = draft.route {
                        LabeledContent("Voice access on G2", value: route.voice ? "On" : "Off")
                    }
                    LabeledContent("Conversation", value: draft.followUp ? "Follow-up" : "New question")
                } header: { Text("Destination") } footer: {
                    Text("Verify the actual recipient on your server. The label is yours. Your server and the recipient may keep messages, use connected tools or take actions.")
                }
                Section {
                    TextField("Question", text: $text, axis: .vertical).lineLimit(5...24)
                        .accessibilityLabel("Review question").autocorrectionDisabled()
                    if tooLong {
                        Text(profile.route == .bridge ? "Shorten to 1,400 characters." : "Shorten to 8 KB.")
                            .foregroundStyle(.red)
                    }
                } header: { Text("Only this text is sent") } footer: {
                    Text("Assistants may use earlier context even for a new question. A new bridge question replaces the last reply on that route.")
                }
                Section {
                    Button("Send to " + profile.name, systemImage: "arrow.up.circle.fill") {
                        guard draft.revision == library.resetID else { return }
                        dismiss()
                        send(text.cleaned)
                    }.disabled(text.cleaned.isEmpty || tooLong || draft.revision != library.resetID)
                }
            }.navigationTitle("Check your question").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
