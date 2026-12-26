import SwiftUI

struct StagePanel: View {
    let tile: LensTile
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.shortPage) private var short
    @State private var index = 0
    @State private var started: Date?
    @State private var held: TimeInterval = 0
    @State private var finished = false
    @State private var improv: String?
    @State private var enlarged = false
    private static let suggestions = [
        "Sell the audience a ticket to yesterday.\nThey can only take one sound back with them.\nLeave them with one question.",
        "You have to explain the sea to someone who lives in the sky.\nYou cannot use the word water.\nGive them a reason to visit.",
        "Open a museum of things that went missing.\nOne object has just reappeared.\nExplain the empty space it leaves behind."
    ]

    private var rehearsal: LensTile {
        var value = tile
        if let improv { value.text = improv }
        return value
    }
    private var lines: [String] { rehearsal.lines }
    private var location: Int { min(index, lines.count - 1) }
    private var duration: TimeInterval { rehearsal.duration(for: location) }
    private var isSlides: Bool { tile.mode == .slides }
    private var active: Bool { started != nil }
    private var timed: Bool { duration > 0 }
    private var cue: String { isSlides ? lines[location].pair.1 : lines[location] }
    private var next: String? {
        guard location + 1 < lines.count else { return nil }
        return isSlides ? lines[location+1].pair.0 : lines[location+1]
    }
    private func elapsed(at date: Date) -> TimeInterval {
        held + max(0, started.map { date.timeIntervalSince($0) } ?? 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            deck
            if let next {
                VStack(alignment: .leading, spacing: 8) {
                    Kicker("Up next").foregroundStyle(Color.accentInk)
                    Text(next).font(.headline).lineLimit(3)
                }.roundCard()
            }
            if tile.kind == .improv {
                Button("New prompt", systemImage: "shuffle") {
                    improv = (Self.suggestions + [tile.text]).filter { $0 != rehearsal.text }.randomElement()
                    reset()
                }.buttonStyle(ActionStyle(subtle: true))
            }
            OnBoardButton(tile: rehearsal)
            G2Button(text: isSlides ? lines.map { $0.pair.1 }.joined(separator: "\n\n") :
                        lines.joined(separator: "\n\n"), title: tile.title)
            Footnote(isSlides ? "Titles are for your audience. Only your speaker cues go to the reader." :
                        "Practice here or use the G2 menu to export your cues to Teleprompt. Timing is independent.",
                     symbol: "info.circle")
        }
        .onChange(of: tile.text) { _, _ in improv = nil; reset() }
        .onChange(of: tile.pace) { _, _ in reset() }
        .onChange(of: tile.minutes) { _, _ in reset() }
        .onChange(of: tile.wpm) { _, _ in reset() }
        .onChange(of: phase) { _, state in if state != .active { pause() } }
        .onDisappear { pause() }
        .task(id: started) {
            guard let anchor = started else { return }
            do { try await Task.sleep(for: .seconds(max(0, duration - elapsed(at: .now)))) }
            catch { return }
            guard !Task.isCancelled, started == anchor else { return }
            if location + 1 < lines.count { advance(1) }
            else { started = nil; finished = true; held = duration }
        }
    }

    private var deck: some View {
        VStack(alignment: .leading, spacing: 23) {
            HStack {
                Kicker("\(isSlides ? "Slide" : "Cue") \(location+1) / \(lines.count)")
                Spacer()
                Button(enlarged ? "Standard text" : "Larger text", systemImage: enlarged ? "textformat.size.smaller" : "textformat.size.larger") {
                    enlarged.toggle()
                }.labelStyle(.iconOnly).dynamicTypeSize(...DynamicTypeSize.xxxLarge).frame(width: 44, height: 44)
                    .background(.white.opacity(0.10), in: Circle())
            }.foregroundStyle(Color.dew)
            if isSlides {
                Text(lines[location].pair.0).font(.headline).foregroundStyle(Color.dew)
            }
            Text(cue).font(.system(enlarged ? .largeTitle : .title, design: .rounded, weight: .semibold))
                .tracking(-0.6).lineSpacing(3).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: short ? 92 : 113, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            if timed {
                TimelineView(.periodic(from: .now, by: 0.25)) { tick in
                    let remaining = max(0, duration - elapsed(at: tick.date))
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(finished ? "Complete" : FocusClock.label(Int(ceil(remaining))))
                                .font(.system(.title2, design: .rounded, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                            Spacer()
                            Text(tile.pace == .timed ? "\(tile.minutes) min total" : "\(tile.wpm) wpm")
                                .font(.subheadline).foregroundStyle(.white.opacity(0.82))
                        }
                        ProgressView(value: min(remaining, duration), total: max(0.1, duration))
                            .tint(remaining < 4 ? Color.apricot : Color.dew)
                            .background(.white.opacity(0.16), in: Capsule())
                    }
                }
            }
            HStack(spacing: type.isAccessibilitySize ? 4 : 22) {
                transport("Previous", "chevron.left", disabled: location == 0) { advance(-1) }
                Spacer(minLength: 1)
                if timed {
                    Button {
                        if active { pause() }
                        else {
                            if finished { reset() }
                            started = .now
                        }
                    } label: {
                        Image(systemName: active ? "pause.fill" : finished ? "arrow.counterclockwise" : "play.fill")
                            .foregroundStyle(Color.pine).font(.title2).frame(width: 66, height: 66)
                            .background(Color.dew, in: Circle())
                    }.accessibilityLabel(active ? "Pause" : finished ? "Start over" : held > 0 ? "Resume" : "Start rehearsal")
                } else if type.isAccessibilitySize {
                    transport("Restart", "arrow.counterclockwise", disabled: false) { reset() }
                } else {
                    Button("Restart") { reset() }.font(.headline).foregroundStyle(Color.dew).frame(minHeight: 44)
                }
                Spacer(minLength: 1)
                transport("Next", "chevron.right", disabled: location + 1 == lines.count) { advance(1) }
            }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }.padding(23).frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [Color(hex: 0x263852), Color(hex: 0x101e26), .pine],
                                       startPoint: .topTrailing, endPoint: .bottomLeading),
                        in: RoundedRectangle(cornerRadius: 31))
            .gesture(DragGesture(minimumDistance: 35).onEnded { value in
                let delta = value.translation
                if abs(delta.width) > abs(delta.height) * 1.7 { advance(delta.width < 0 ? 1 : -1) }
            })
    }

    private func transport(_ label: String, _ symbol: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.headline).foregroundStyle(.white)
                .frame(width: 52, height: 52).background(.white.opacity(0.12), in: Circle())
        }.accessibilityLabel(label).disabled(disabled).opacity(disabled ? 0.45 : 1)
    }
    private func pause() {
        if started != nil { held = elapsed(at: .now); started = nil }
    }
    private func advance(_ delta: Int) {
        guard lines.indices.contains(location + delta) else { return }
        let move = location + delta
        held = 0
        finished = false
        index = move
        if active { started = .now }
    }
    private func reset() { index = 0; held = 0; started = nil; finished = false }
}
