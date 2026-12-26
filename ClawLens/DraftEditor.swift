import SwiftUI

struct DraftEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State var draft: ReadingDraft
    let open: (Reading) -> Void
    @State private var problem: String?
    @State private var confirm = false
    @State private var page = 0
    @State private var omissions: [Int] = []
    private enum Focus { case title, body }
    @FocusState private var focus: Focus?

    private var multiple: Bool { draft.pages.count > 1 }
    private var empty: Bool { draft.pages.allSatisfy(\.isEmpty) }
    private var placeholder: String {
        multiple ? "No text on this page. Type or paste the missing passage." : "Paste or type your text here"
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: size.isAccessibilitySize ? 10 : 18) {
                if focus != .body {
                    TextField("Title", text: $draft.title).font(.title2.bold()).padding(.horizontal, 6)
                        .focused($focus, equals: .title).submitLabel(.done)
                }
                if multiple && focus == nil { navigation }
                TextEditor(text: $draft.pages[page]).font(.system(.body, design: .serif)).lineSpacing(5)
                    .focused($focus, equals: .body)
                    .scrollContentBackground(.hidden).padding(12).background(Color.card, in: RoundedRectangle(cornerRadius: 22))
                    .overlay(alignment: .topLeading) {
                        if draft.pages[page].isEmpty && focus != .body {
                            Text(placeholder).foregroundStyle(Color.quiet).padding(18).allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .accessibilityLabel(multiple ? "Reading text, page \(page + 1)" : "Reading text")
                    .accessibilityHint(draft.pages[page].isEmpty ? placeholder : "")
                    .autocorrectionDisabled().id(page)
                if focus == nil {
                    if !size.isAccessibilitySize || !multiple {
                        Footnote(draft.source == .scan ? "Check the scan for errors or page numbers before reading." :
                                    "Use text you have permission to read. Save to your shelf from the reader.")
                    }
                    Button("Open reader", systemImage: "book") { review() }
                        .buttonStyle(ActionStyle()).disabled(empty)
                }
            }.padding(20).background(Color.canvas.ignoresSafeArea())
            .navigationTitle(draft.source == .scan ? "Review scan" : "New reading")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if empty { dismiss() } else { confirm = true } }.tint(Color.ink)
                }
                if focus != nil {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { focus = nil } }
                }
            }
            .interactiveDismissDisabled(!empty)
            .confirmationDialog("Discard this reading?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
            }
            .alert("Skip blank pages?", isPresented: .init(get: { !omissions.isEmpty }, set: {
                if !$0 { omissions = [] }
            }), presenting: omissions) { blank in
                Button("Skip and open reader") { finish(skipping: blank) }
                Button("Review pages", role: .cancel) {}
            } message: { blank in
                let pages = blank.map(String.init).joined(separator: ", ")
                let whereMissing = blank.count == 1 ? "page \(pages)" : "pages \(pages)"
                Text("No text on \(whereMissing). You can paste missing text before continuing.")
            }
            .problem($problem)
        }
    }

    private var navigation: some View {
        HStack(spacing: 8) {
            Button { page -= 1 } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44).contentShape(Rectangle())
            }.disabled(page == 0).accessibilityLabel("Previous scan")
            Text("Page \(page+1) of \(draft.pages.count)").font(.subheadline.bold())
                .multilineTextAlignment(.center).frame(maxWidth: .infinity)
            Button { page += 1 } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44).contentShape(Rectangle())
            }.disabled(page == draft.pages.count - 1).accessibilityLabel("Next scan")
        }
    }

    private func review() {
        let missing = draft.missing
        if let first = missing.first, missing.count < draft.pages.count {
            page = first - 1
            omissions = missing
        } else { finish(skipping: []) }
    }

    private func finish(skipping pages: [Int]) {
        do { open(try draft.reading(omitting: pages)) }
        catch { problem = error.localizedDescription }
    }
}
