import SwiftUI

struct ToolDetail: View {
    let id: UUID
    @Environment(LibraryStore.self) private var library
    @State private var edit: LensTile?
    @State private var replacement: LensTile?
    @State private var suggestion: String?
    private var tile: LensTile? { library.workspace.tile(id) }
    var body: some View {
        ScrollView {
            if let tile {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) {
                        ToolGlyph(symbol: tile.icon, tone: tile.shade, side: 52)
                        VStack(alignment: .leading, spacing: 3) {
                            Kicker(tile.group.rawValue).foregroundStyle(Color.quiet)
                            Text(tile.title).font(.system(.largeTitle, design: .rounded, weight: .bold))
                                .tracking(-0.9).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                        }
                    }
                    main(tile)
                    if [.focus, .checklist, .scout, .practice, .text, .clock].contains(tile.mode)
                        || (tile.mode == .notes && !tile.notes.isEmpty) {
                        OnBoardButton(tile: tile)
                    }
                    if tile.kind == .secondOpinion {
                        CompanionPanel(tile: tile).id(id)
                    } else if tile.hasRequest {
                        AgentPanel(tile: tile, suggestion: suggestion, useReply: contentAction(tile))
                            .id(id)
                    }
                    if !library.board.visible.contains(id) {
                        Button("Pin to \(library.board.title)", systemImage: "pin") { library.pin(tile) }
                            .buttonStyle(ActionStyle(subtle: true))
                    }
                }.padding(.horizontal, 20).padding(.vertical, 15).padding(.bottom, 20)
            } else { ContentUnavailableView("Tool removed", systemImage: "square.dashed") }
        }.background(Color.canvas.ignoresSafeArea()).scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Customize", systemImage: "slider.horizontal.3") { edit = tile }
                        .accessibilityLabel("Customize tool")
                }
            }.sheet(item: $edit) { item in ToolEditor(tile: item) }
            .sheet(item: $replacement) { copy in ToolEditor(tile: copy, creating: true) }
            .onChange(of: library.resetID) { _, _ in suggestion = nil }
    }

    private func contentAction(_ tile: LensTile) -> ((String) -> Void)? {
        guard tile.usesText && tile.mode != .focus else { return nil }
        return { reply in
            var copy = tile.copy()
            copy.text = reply
            replacement = copy
        }
    }

    @ViewBuilder private func main(_ tile: LensTile) -> some View {
        switch tile.mode {
        case .agent, .feed:
            if tile.showHints && !tile.hint.isEmpty {
                Text(tile.hint).font(.body).foregroundStyle(Color.quiet)
            }
        case .clock:
            TimelineView(.periodic(from: .now, by: 1)) { tick in
                VStack(alignment: .leading, spacing: 12) {
                    Text(tick.date, format: .dateTime.weekday(.wide).day().month(.wide)).font(.headline)
                    Text(tick.date, style: .time).font(.system(size: 54, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.5).lineLimit(1).monospacedDigit()
                }.padding(25).frame(maxWidth: .infinity, minHeight: 195, alignment: .bottomLeading)
                    .foregroundStyle(.white).background { Skyline(style: .dusk) }
                    .clipShape(RoundedRectangle(cornerRadius: 28))
            }
        case .focus: FocusPanel(tile: tile)
        case .notes:
            Notebook(tile: tile) { text in suggestion = text }
        case .scout, .checklist:
            ChecklistPanel(tile: tile)
            if tile.mode == .scout { Notebook(tile: tile, onSuggest: nil) }
        case .cue, .slides: StagePanel(tile: tile)
        case .practice: StudyPanel(tile: tile)
        case .text:
            VStack(alignment: .leading, spacing: 14) {
                Text(tile.text).textSelection(.enabled).font(.system(.title3, design: .serif)).lineSpacing(5)
                G2Button(text: tile.text, title: tile.title)
            }.roundCard()
        case .books: EmptyView()
        }
    }
}

struct G2Button: View {
    let text: String
    let title: String
    @Environment(LibraryStore.self) private var library
    var body: some View {
        Button("View on G2", systemImage: "eyeglasses") { library.show(text, titled: title) }
            .buttonStyle(ActionStyle())
    }
}

private struct FocusPanel: View {
    let tile: LensTile
    @Environment(LibraryStore.self) private var library
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.shortPage) private var short
    @State private var finish = false
    @State private var message: String?
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tick in
            let clock = tile.focus
            let seconds = clock?.remaining(at: tick.date) ?? tile.minutes * 60
            let total = clock?.allocated ?? tile.minutes * 60
            let running = clock?.end != nil && seconds > 0
            let state = seconds == 0 ? "Time’s up" : running ? "In focus" : clock != nil ? "Paused" : "Ready"
            VStack(spacing: 17) {
                VStack(spacing: 20) {
                    HStack {
                        Kicker(state).foregroundStyle(Color.dew)
                        Spacer()
                        Label("\(total / 60) min", systemImage: "timer")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    }
                    ZStack {
                        Circle().stroke(.white.opacity(0.12), lineWidth: 12)
                        Circle().trim(from: 0, to: CGFloat(seconds) / CGFloat(total))
                            .stroke(AngularGradient(colors: [.dew, .glow, .dew], center: .center),
                                    style: StrokeStyle(lineWidth: 12, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Circle().fill(Color.apricot).frame(width: 12, height: 12)
                            .frame(maxHeight: .infinity, alignment: .top).padding(.top, -6)
                            .rotationEffect(.degrees(360 * Double(seconds) / Double(total)))
                        Text(FocusClock.label(seconds)).monospacedDigit().foregroundStyle(.white)
                            .font(.system(size: 54, weight: .semibold, design: .rounded))
                            .lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 19)
                            .accessibilityLabel("\(seconds / 60) minutes \(seconds % 60) seconds")
                    }.aspectRatio(1, contentMode: .fit).frame(height: short ? 173 : 209).padding(.vertical, 8)
                    Text(tile.text).foregroundStyle(.white).font(.system(.title2, design: .rounded, weight: .semibold))
                        .multilineTextAlignment(.center)
                }.padding(24).frame(maxWidth: .infinity)
                    .background(RadialGradient(colors: [Color(hex: 0x1d5a4c), Color.pine],
                                               center: .center, startRadius: 15, endRadius: 248),
                                in: RoundedRectangle(cornerRadius: 32))
                if clock == nil {
                    Button("Start focus", systemImage: "play.fill") {
                        update { $0 = FocusClock(minutes: tile.minutes, now: .now) }
                    }.buttonStyle(ActionStyle(lit: true))
                } else {
                    let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        if seconds > 0 {
                            Button(running ? "Pause" : "Resume", systemImage: running ? "pause.fill" : "play.fill") {
                                update { $0?.toggle(at: .now) }
                            }.buttonStyle(ActionStyle(lit: true))
                        }
                        if total < 86_400 {
                            Button("+5 min") { update { $0?.extend(by: 300, at: .now) } }
                                .buttonStyle(ActionStyle(subtle: true))
                        }
                    }
                    Button("Finish session", systemImage: "checkmark") {
                        if seconds > 0 { finish = true } else { update { $0 = nil } }
                    }.frame(minHeight: 44).font(.headline)
                }
                G2Button(text: "\(tile.text)\n\(status(clock, seconds: seconds))", title: tile.title)
                Footnote("The timer keeps time when you leave. A shared card is a snapshot. Return here to see the current time.", symbol: "timer")
            }
        }.alert("End this focus session?", isPresented: $finish) {
            Button("Finish", role: .destructive) { update { $0 = nil } }
            Button("Keep going", role: .cancel) {}
        }.problem($message)
    }
    private func status(_ clock: FocusClock?, seconds: Int) -> String {
        if let end = clock?.end { return "Ends \(end.formatted(date: .omitted, time: .shortened))" }
        return FocusClock.label(seconds) + (clock == nil ? " · Ready" : " · Paused")
    }
    private func update(_ change: (inout FocusClock?) -> Void) {
        do { try library.update(tile) { change(&$0.focus) } }
        catch { message = error.localizedDescription }
    }
}

private struct ChecklistPanel: View {
    let tile: LensTile
    @Environment(LibraryStore.self) private var library
    @State private var message: String?
    @State private var reset = false
    var body: some View {
        let scout = tile.mode == .scout
        let lines = tile.lines
        let done = tile.completed.count
        VStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    Kicker(scout ? "Field walk" : "Progress")
                    Spacer()
                    Text("\(done) / \(lines.count)").monospacedDigit().bold()
                }
                if scout {
                    Text(done == lines.count ? "Walk complete" : "Look a little closer.")
                        .font(.system(.title, design: .rounded, weight: .bold))
                }
                ProgressView(value: Double(done), total: Double(lines.count)).tint(.dew)
                    .background(.white.opacity(0.15), in: Capsule())
            }.foregroundStyle(.white).padding(21)
                .frame(maxWidth: .infinity, minHeight: scout ? 150 : 98, alignment: .bottomLeading)
                .background { Skyline(style: scout ? .summit : .plain) }
                .clipShape(RoundedRectangle(cornerRadius: 26))
            LazyVStack(spacing: 9) {
                ForEach(lines.indices, id: \.self) { index in
                    let checked = tile.completed.contains(index)
                    Button {
                        do {
                            try library.update(tile) { item in
                                if checked { item.completed.remove(index) } else { item.completed.insert(index) }
                            }
                        } catch { message = error.localizedDescription }
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                                .font(.title2).foregroundStyle(Color.accentInk)
                            Text(lines[index]).strikethrough(checked).font(.headline)
                                .foregroundStyle(checked ? Color.quiet : Color.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }.multilineTextAlignment(.leading).roundCard(20)
                    }.buttonStyle(.plain).accessibilityValue(checked ? "Complete" : "Open")
                }
            }
            G2Button(text: lines.indices.map { (tile.completed.contains($0) ? "✓ " : "○ ") + lines[$0] }
                .joined(separator: "\n\n"), title: tile.title)
            if done > 0 {
                Button("Start over", systemImage: "arrow.counterclockwise") { reset = true }
                    .frame(minHeight: 44)
            }
        }.alert("Clear all checkmarks?", isPresented: $reset) {
            Button("Clear marks", role: .destructive) {
                do { try library.update(tile) { $0.completed = [] } }
                catch { message = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        }.problem($message)
    }
}
