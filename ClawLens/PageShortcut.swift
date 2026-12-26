import AppIntents
import SwiftUI

/// Accept only the image the person passes from Shortcuts. Never write it to Photos.
struct ScanPageIntent: AppIntent {
    static var title: LocalizedStringResource = "Scan a Page in ClawLens"
    static var description = IntentDescription("Extract text locally from an image and review it before reading.")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static var openAppWhenRun: Bool { true }

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "Page", supportedTypeIdentifiers: ["public.image"])
    var page: IntentFile

    @MainActor
    func perform() async throws -> some IntentResult {
        let library = LibraryStore.shared
        let generation = library.importID
        guard library.incoming == nil else { throw ImportProblem.pending }
        let text = try await Importer.scan(page.data)
        try Task.checkCancellation()
        guard library.importID == generation, library.incoming == nil else { throw ImportProblem.pending }
        library.openBooks()
        library.incoming = try Reading(title: "Page scan", text: text, source: .scan)
        return .result()
    }

    private enum ImportProblem: LocalizedError {
        case pending
        var errorDescription: String? { "Return to Read in ClawLens and finish the previous scan before trying again." }
    }
}

struct ShortcutsGuide: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("From screen to reader").font(.system(.title, design: .rounded, weight: .bold))
                Steps(items: [
                    "In Apple Shortcuts, create a shortcut. Add Take Screenshot, then Scan a Page in ClawLens. Use the screenshot as the Page input.",
                    "Give the shortcut a name. For quick access, assign it to Back Tap in iPhone Settings → Accessibility → Touch.",
                    "On a page you’re allowed to copy, run the shortcut. Review the recognized text in ClawLens, then tap Open reader.",
                    "For several pages at once, use Read → Photos and select the images in reading order."
                ]).roundCard()
                Footnote("Your whole screen can appear in a screenshot. Hide unrelated information first. Some apps block capture. Only scan pages you have permission to use.")
                Text("ClawLens processes the selected image on your iPhone. It keeps the text only while reading unless you save or share it. Other actions in your shortcut can have their own behavior.")
                    .font(.subheadline).foregroundStyle(Color.quiet)
            }.padding(20)
        }.background(Color.canvas.ignoresSafeArea()).navigationTitle("Page shortcut").navigationBarTitleDisplayMode(.inline)
    }
}
