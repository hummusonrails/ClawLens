import Foundation

/// Source templates are ordinary, editable requests. The app does not assume
/// that any particular accounts, skills or devices are connected to a server.
enum ToolGroup: String, CaseIterable, Codable {
    case day = "My day", assistants = "Assistants", inbox = "News & mail", work = "Get things done"
    case meetings = "Meetings", stage = "On stage", field = "Offscreen"
    case learn = "Read & learn", create = "Make your own"
}

enum ToolMode: String, Codable {
    case agent, feed, notes, checklist, focus, cue, practice, scout, books, clock, text, slides
}

struct ToolTemplate {
    let group: ToolGroup
    let mode: ToolMode
    let title: String
    let icon: String
    let hint: String
    var prompt: String
    let content: String
    let minutes: Int

    init(_ group: ToolGroup, _ mode: ToolMode, _ title: String, _ icon: String, _ hint: String,
         request: String = "", text: String = "", minutes: Int = 1) {
        self.group = group
        self.mode = mode
        self.title = title
        self.icon = icon
        self.hint = hint
        self.prompt = request
        self.content = text
        self.minutes = minutes
    }
}

enum ToolKind: String, CaseIterable, Codable, Identifiable {
    case ask, briefing, agenda, attention, weather, rightNow, tonight, wellness
    case news, mail, updates, secondOpinion
    case focus, quickNote, steps, deadlines, capture
    case prep, lastMeeting, related, meetingNotes
    case pitch, improv, cues, script, slides
    case desk, room, home, scout, ring
    case books, language, flashcards
    case custom, prompt

    var id: String { rawValue }
    var mode: ToolMode { template.mode }
    var template: ToolTemplate {
        switch self {
        case .ask:
            return .init(.assistants, .agent, "Ask OpenClaw", "waveform", "Start a conversation")
        case .briefing:
            return .init(.day, .agent, "Day brief", "sun.horizon", "Your day at a glance",
                         request: "Give me a short daily brief from my connected calendar, tasks and weather. Include the next event and one thing to prioritize. Say which sources are unavailable.")
        case .agenda:
            return .init(.day, .feed, "Agenda", "calendar", "Upcoming events and free time",
                         request: "List my upcoming events through tomorrow with local times. Show free time only if you have calendar coverage. Keep each event short.")
        case .attention:
            return .init(.day, .feed, "Needs you", "bell.badge", "Decisions and replies",
                         request: "List decisions, tasks and messages that need my attention today. State the source and deadline for each. Leave everything unchanged.")
        case .weather:
            return .init(.day, .agent, "Weather", "cloud.sun", "Conditions and forecast",
                         request: "Check my configured weather source for today's forecast, rain and what to take outside. Say if no location is set.")
        case .rightNow:
            return .init(.day, .clock, "Right now", "clock", "Time and the next commitment",
                         request: "Check my calendar for the next commitment and how much time I have before it.")
        case .tonight:
            return .init(.day, .agent, "Tonight", "moon.stars", "Wrap up and look ahead",
                         request: "Summarize what is still open today and what I should prepare for tomorrow morning. Do not change anything.")
        case .wellness:
            return .init(.day, .agent, "Daily activity", "figure.walk", "Your connected activity log",
                         request: "Summarize activity totals from my connected personal log. Cite the day and source. Do not infer missing measurements or give medical advice.")
        case .news:
            return .init(.inbox, .feed, "News", "newspaper", "Top stories from your sources",
                         request: "Choose current stories from my news sources. For each give a title, original summary, date and source link. Do not reproduce full articles.")
        case .mail:
            return .init(.inbox, .feed, "Mail", "envelope", "Browse, snooze or mark done",
                         request: "Show my most recent open messages. Include sender, date, subject and a short summary for each. Keep their status unchanged.")
        case .updates:
            return .init(.inbox, .feed, "What’s new", "sparkle", "Changes since your last check",
                         request: "What changed since my last update? List significant new items from my connected sources and what each one needs. Do not change anything.")
        case .secondOpinion:
            return .init(.assistants, .agent, "Second opinion", "bubble.left.and.bubble.right", "Ask another assistant")
        case .focus:
            return .init(.work, .focus, "Focus", "timer", "Protect a block of time",
                         request: "Find a single task from my active plan and suggest the next small step. Do not change any tasks.",
                         text: "One thing at a time", minutes: 25)
        case .quickNote:
            return .init(.work, .notes, "Quick note", "square.and.pencil", "Dictate or type a thought",
                         request: "Save this note in my connected notes app and tell me where it was saved.")
        case .steps:
            return .init(.work, .checklist, "Checklist", "checklist", "Check off one step at a time",
                         text: "Open the outline\nTest the microphone\nCheck the framing\nRecord a short take\nListen back")
        case .deadlines:
            return .init(.work, .feed, "Deadlines", "flag", "Upcoming work by due date",
                         request: "List unfinished tasks with due dates over the next seven days, earliest first. Include the project and status.")
        case .capture:
            return .init(.work, .checklist, "Talk prep", "checkmark.circle", "A preflight for the stage",
                         text: "Check the room\nLoad the slides\nTest the clicker\nSilence notifications\nTake a breath")
        case .prep:
            return .init(.meetings, .agent, "Meeting prep", "person.2", "Context before a call",
                         request: "Prepare a brief for my next meeting. Use the invite and related notes to list attendees, decisions needed and two questions to ask.")
        case .lastMeeting:
            return .init(.meetings, .agent, "Last meeting", "clock.arrow.circlepath", "Decisions and action items",
                         request: "From my latest meeting notes, summarize decisions, owners and next steps. Say if no notes are available.")
        case .related:
            return .init(.meetings, .agent, "Last time", "link", "Search past conversations",
                         request: "Search my existing notes for the previous meeting related to my next call. Surface unresolved questions and include the source date.")
        case .meetingNotes:
            return .init(.meetings, .notes, "Meeting notes", "text.quote", "Capture a highlight with consent",
                         request: "Turn these meeting highlights into decisions and next steps. Do not send messages or create tasks.")
        case .pitch:
            return .init(.stage, .cue, "Quick pitch", "megaphone", "Practice a timed pitch",
                         text: "Start with the problem. Who feels it?\nShow how it works. Give one example.\nClose with one clear invitation.")
        case .improv:
            return .init(.stage, .cue, "Improv", "theatermasks", "A prompt, a twist and a finish",
                         text: "Introduce a familiar object as a new invention.\nIt only works on rainy days. Make that a benefit.\nInvite the audience to try it.")
        case .cues:
            return .init(.stage, .cue, "My cues", "list.bullet.rectangle", "Speaker notes and pacing",
                         text: "Open with the question\nTell the story\nShare the result\nLeave one takeaway", minutes: 3)
        case .script:
            return .init(.stage, .cue, "Scripts", "video", "Read a video or talk script",
                         request: "Find my newest saved video script. Format it as short spoken cues with one per line. Do not edit the source.",
                         text: "The best view in this city is easy to miss.\nStart at the river, just before sunrise.\nWatch the lights go out one by one.", minutes: 2)
        case .slides:
            return .init(.stage, .slides, "Slide remote", "rectangle.on.rectangle", "Present with private cues",
                         text: "Our starting point | Open with a story\nWhat changed | Show the before and after\nWhat comes next | End with one question", minutes: 5)
        case .desk:
            return .init(.field, .feed, "Desk watch", "desktopcomputer", "Check jobs and waiting requests",
                         request: "Check my connected work sessions. List running jobs and pending decisions with a short source label. Do not execute, approve or reject anything.")
        case .room:
            return .init(.field, .agent, "Office check", "web.camera", "Ask your own remote device",
                         request: "Report the current status of my configured office device using its existing status feed. Do not activate a camera or microphone, move hardware or contact anyone.")
        case .home:
            return .init(.field, .agent, "At home", "house", "Connected home status",
                         request: "Summarize the state of my connected home devices. Report missing data and leave all devices unchanged.")
        case .scout:
            return .init(.field, .scout, "Scout", "binoculars", "Look for three details outside",
                         text: "A reflection in motion\nSomething older than the street\nA sound you almost missed")
        case .ring:
            return .init(.field, .feed, "Wearable log", "circle.circle", "Recall your saved observations",
                         request: "Find the latest entries I saved from my glasses or ring to my own archive. Include dates and sources. Say if there is no connected archive.")
        case .books:
            return .init(.learn, .books, "Books", "books.vertical", "Add a DRM-free EPUB, scan or write")
        case .language:
            return .init(.learn, .practice, "Language", "character.bubble", "Turn over a phrase to practice",
                         request: "Make six useful phrases for my next trip. Use my target language and include a translation for each. Return one pair per line separated by |.",
                         text: "Bonjour | Good morning\nOù est la gare ? | Where is the station?\nMerci beaucoup | Thank you very much\nÀ demain | See you tomorrow")
        case .flashcards:
            return .init(.learn, .practice, "Flashcards", "rectangle.stack", "Quiz yourself on anything",
                         text: "What marks true north in the night sky? | Polaris, the North Star\nWhen is the blue hour? | Shortly before sunrise or after sunset")
        case .custom:
            return .init(.create, .text, "Text card", "text.alignleft", "Pin text you want to keep close",
                         text: "Make this card your own.")
        case .prompt:
            return .init(.create, .agent, "Custom request", "slider.horizontal.3", "Create a reusable prompt",
                         request: "Summarize the latest updates on my project. Include links to the sources.")
        }
    }
}
