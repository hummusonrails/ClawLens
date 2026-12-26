import SwiftUI
import UserNotifications

@main
struct ClawLensApp: App {
    @State private var library = LibraryStore.shared
    @Environment(\.scenePhase) private var phase
    private let notifier = ForegroundNotifications()

    init() { UNUserNotificationCenter.current().delegate = notifier }

    var body: some Scene {
        WindowGroup {
            MainTabs()
                .environment(library)
                .tint(Color.accentInk)
                .privacySensitive()
                .background(PrivacyCurtain().allowsHitTesting(false))
                .onChange(of: phase) { _, new in
                    if new == .active, library.unavailable { library.reload() }
                }
        }
    }
}

final class ForegroundNotifications: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}

struct MainTabs: View {
    @Environment(LibraryStore.self) private var library
    var body: some View {
        @Bindable var library = library
        GeometryReader { geometry in
            TabView(selection: $library.tab) {
                LensHome().tag(0).tabItem { Label("Lens", systemImage: "square.grid.2x2") }
                ToolGallery().tag(4).tabItem { Label("Tools", systemImage: "square.stack") }
                Ask().tag(1).tabItem { Label("Ask", systemImage: "bubble.left.and.text.bubble.right") }
                Studio().tag(3).tabItem { Label("Studio", systemImage: "slider.horizontal.3") }
                Glasses().tag(2).tabItem { Label("Glasses", systemImage: "eyeglasses") }
            }.environment(\.shortPage, geometry.size.width <= 402 || geometry.size.height < 790)
        }
        .fullScreenCover(item: $library.session) { session in
            ReadingSession(session: session)
        }
        .problem($library.notice)
        #if DEBUG && targetEnvironment(simulator)
        .task {
            guard !SamplePage.didLaunch else { return }
            SamplePage.didLaunch = true
            let flags = ProcessInfo.processInfo.arguments
            if flags.contains("-preview-library") { library.openBooks() }
            if flags.contains("-preview-reader") { library.openBooks(); library.read(.blueHour) }
            if flags.contains("-preview-tools") { library.tab = 4 }
            if flags.contains("-preview-studio") { library.tab = 3 }
            for (name, kind) in [("stage", ToolKind.pitch), ("focus", .focus), ("scout", .scout),
                                 ("practice", .language), ("meeting", .prep), ("mail", .mail), ("second", .secondOpinion),
                                 ("notes", .meetingNotes), ("steps", .steps), ("slides", .slides), ("desk", .desk)] {
                if flags.contains("-preview-" + name), let tile = library.workspace.original(kind) {
                    library.open(tile)
                }
            }
            if flags.contains("-preview-ask") { library.tab = 1 }
            if flags.contains("-preview-glasses") { library.tab = 2 }
            if flags.contains("-preview-batch") {
                library.openBooks()
                let pages = ["A path from the station.", "", "We arrived by the sea."]
                if let draft = try? ReadingDraft(scans: pages) { library.session = .init(draft: draft) }
            }
            if flags.contains("-preview-scan") {
                library.openBooks()
                Task { @MainActor in
                    do { try await SamplePage.review() }
                    catch is CancellationError {}
                    catch { library.notice = error.localizedDescription }
                }
            }
        }
        #endif
    }
}

private struct ReadingSession: View {
    @State var session: LibraryStore.Session

    var body: some View {
        if let item = session.reading {
            Reader(item)
        } else {
            DraftEditor(draft: session.draft ?? ReadingDraft()) { item in
                session.reading = item
                session.draft = nil
            }
        }
    }
}
