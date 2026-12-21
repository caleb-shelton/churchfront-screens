import SwiftUI

/// The Bible: type a reference, pick a translation, see the verses, make
/// slides. Bundled KJV plus any file the church imported into the library.
struct BibleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var reference = ""
    @State private var verseNumbers = false
    @State private var maxChars = 220.0
    @State private var note: String?
    @State private var selectedAbbr = BibleLibrary.selected.abbreviation
    @State private var translations = BibleLibrary.available()
    @FocusState private var focused: Bool
    var store = Store.shared

    private var bible: Bible {
        translations.first { $0.abbreviation.caseInsensitiveCompare(selectedAbbr) == .orderedSame }
            ?? BibleLibrary.selected
    }

    private var lookup: Result<[Bible.Passage], Error> {
        Result { try bible.passages(reference) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Bible").font(Signal.heading)
                Picker("Translation", selection: $selectedAbbr) {
                    ForEach(translations, id: \.abbreviation) { t in
                        Text(t.abbreviation + " - " + t.translation).tag(t.abbreviation)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 280)
                .onChange(of: selectedAbbr) { _, abbr in
                    BibleLibrary.select(abbr)
                }
                Spacer()
                Button("Import…") { importBible() }
                    .help("Load a licensed Bible file (JSON, Zefania, OSIS, OpenSong or Beblia) into this library's Bibles folder")
            }
            TextField("John 3:16, Psalm 23, 1 Cor 13:4-7; Matthew 11:28-30", text: $reference)
                .textFieldStyle(.roundedBorder).font(Signal.sans(16)).focused($focused)
                .onSubmit { make(addToService: false, show: false) }
            HStack(spacing: 16) {
                Toggle("Verse numbers", isOn: $verseNumbers).toggleStyle(.checkbox)
                HStack(spacing: 6) {
                    Text("Words a slide")
                    Slider(value: $maxChars, in: 100...420, step: 20).frame(width: 140)
                    Text(maxChars < 180 ? "Fewer" : (maxChars > 300 ? "More" : "Standard")).foregroundStyle(Signal.inkMuted)
                }
            }
            .font(Signal.bodySm)

            if let copyright = bible.copyright, !copyright.isEmpty {
                Text("Slides credit \(bible.slideCredit). Full notice in slide notes: \(copyright)")
                    .font(Signal.sans(11)).foregroundStyle(Signal.inkMuted)
            } else if !bible.publicDomain {
                Text("Slides credit \(bible.slideCredit) after each reference, same pattern as KJV. Add a copyright field in the JSON when your license requires a fuller notice.")
                    .font(Signal.sans(11)).foregroundStyle(Signal.inkMuted)
            }

            preview.frame(minHeight: 260, maxHeight: 380)

            if let note { Text(note).font(Signal.bodySm).foregroundStyle(Signal.inkMuted) }
            HStack(spacing: 10) {
                Button("Close") { dismiss() }
                Spacer()
                Button("Show now") { make(addToService: false, show: true) }.disabled(!ok)
                Button("Add to service") { make(addToService: true, show: false) }.disabled(!ok)
                Button("Make slides") { make(addToService: false, show: false) }.keyboardShortcut(.defaultAction).disabled(!ok)
            }
        }
        .padding(20)
        .frame(width: 680)
        .onAppear {
            translations = BibleLibrary.available()
            selectedAbbr = BibleLibrary.selected.abbreviation
            focused = true
        }
    }

    private var ok: Bool { if case .success = lookup, !reference.trimmingCharacters(in: .whitespaces).isEmpty { return true } else { return false } }

    @ViewBuilder private var preview: some View {
        if reference.trimmingCharacters(in: .whitespaces).isEmpty {
            Text("Type a reference. Book names can be short (jn, ps, 1 cor), and several passages go together with a semicolon. Import NIV or another licensed translation into the library's Bibles folder; this app does not ship copyrighted text.")
                .font(Signal.bodySm).foregroundStyle(Signal.inkSubtle)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            switch lookup {
            case .failure(let e):
                Text(e.localizedDescription).font(Signal.bodySm).foregroundStyle(Signal.warning)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            case .success(let passages):
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(passages.enumerated()), id: \.offset) { _, p in
                            let slides = bible.slides(for: p, maxChars: Int(maxChars), verseNumbers: verseNumbers)
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    LabelText(p.reference, size: 11).foregroundStyle(Signal.accent)
                                    Text(bible.slideCredit).font(Signal.sans(11)).foregroundStyle(Signal.inkMuted)
                                    Spacer()
                                    Text("\(p.verses.count) verse\(p.verses.count == 1 ? "" : "s"), \(slides.count) slide\(slides.count == 1 ? "" : "s")")
                                        .font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
                                }
                                ForEach(Array(slides.enumerated()), id: \.offset) { i, s in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text("\(i + 1)").font(Signal.mono(11)).foregroundStyle(Signal.inkSubtle).frame(width: 18, alignment: .trailing)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(s.text).font(Signal.sans(13)).fixedSize(horizontal: false, vertical: true)
                                            // Same credit line the live slide will show.
                                            Text(s.label + " " + bible.slideCredit)
                                                .font(Signal.sans(11)).foregroundStyle(Signal.inkMuted)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(12)
                }
                .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.surfaceSunken))
            }
        }
    }

    private func importBible() {
        if let message = BibleLibrary.pickAndImport() {
            translations = BibleLibrary.available()
            selectedAbbr = BibleLibrary.selected.abbreviation
            note = message
        }
    }

    private func make(addToService: Bool, show: Bool) {
        guard case .success(let passages) = lookup else { return }
        let p = bible.presentation(passages, maxChars: Int(maxChars), verseNumbers: verseNumbers)
        let saved = BibleTools.save(p, addToService: addToService)
        if show { Live.shared.perform(.triggerSlide(presentation: saved.id, index: 0)) }
        UIState.shared.presentationID = saved.id
        note = "\(saved.name): \(saved.groups.reduce(0) { $0 + $1.slides.count }) slides" + (addToService ? ", added to \(store.currentPlaylist?.name ?? "the service")" : "") + (show ? ", on screen" : "") + "."
        if !show { dismiss() }
    }
}

/// Scripture for the assistant, text commands and the sheet.
@MainActor
enum BibleTools {
    typealias Outcome = AssistantTools.Outcome

    /// Saves a scripture presentation, reusing one with the same name.
    static func save(_ p: Presentation, addToService: Bool) -> Presentation {
        let store = Store.shared
        var p = p
        if let existing = store.presentations.first(where: { $0.name == p.name }) { p.id = existing.id }
        store.update(p)
        if addToService, let pl = store.currentPlaylist,
           !pl.items.contains(where: { if case .presentation(let id) = $0.kind { return id == p.id } else { return false } }) {
            store.editShow { s in
                if let i = s.playlists.firstIndex(where: { $0.id == pl.id }) { s.playlists[i].items.append(PlaylistItem(kind: .presentation(p.id))) }
            }
        }
        return p
    }

    nonisolated(unsafe) static let definitions: [[String: Any]] = [[
        "name": "bible", "eager_input_streaming": true,
        "description": """
            Look up scripture and make slides. The King James Version is built in (public domain in most countries). \
            Other translations (including NIV) are available only when the church has imported a licensed file into \
            the library Bibles folder. lookup returns the verses for a reference \
            ("John 3:16", "Psalm 23", "1 Cor 13:4-7; Matthew 11:28-30"). slides makes a scripture presentation \
            (a slide per screenful, the reference and translation credit on each, matching the KJV on-slide pattern; \
            full copyright in the first slide's notes when the file supplies one), optionally added to the upcoming \
            service or shown now. Optional translation is an abbreviation such as KJV or NIV.
            """,
        "input_schema": ["type": "object", "properties": [
            "action": ["type": "string", "enum": ["lookup", "slides"]],
            "reference": ["type": "string"],
            "translation": ["type": "string", "description": "Abbreviation such as KJV or NIV; defaults to the operator's selected translation"],
            "name": ["type": "string", "description": "Presentation name; defaults to the reference"],
            "verse_numbers": ["type": "boolean"],
            "max_chars": ["type": "integer", "description": "About how many characters a slide holds; 220 by default"],
            "add_to_service": ["type": "boolean"],
            "show": ["type": "boolean"],
        ], "required": ["action", "reference"]],
    ]]

    static func run(_ input: [String: Any]) throws -> Outcome {
        let ref = input["reference"] as? String ?? ""
        let bible: Bible = {
            if let abbr = input["translation"] as? String,
               let match = BibleLibrary.available().first(where: { $0.abbreviation.caseInsensitiveCompare(abbr) == .orderedSame }) {
                return match
            }
            return BibleLibrary.selected
        }()
        let passages = try bible.passages(ref)
        if input["action"] as? String == "slides" {
            let p = bible.presentation(passages, name: input["name"] as? String, maxChars: input["max_chars"] as? Int ?? 220,
                                       verseNumbers: input["verse_numbers"] as? Bool ?? false)
            let saved = save(p, addToService: input["add_to_service"] as? Bool ?? false)
            if input["show"] as? Bool ?? false { Live.shared.perform(.triggerSlide(presentation: saved.id, index: 0), source: "assistant") }
            let n = saved.groups.reduce(0) { $0 + $1.slides.count }
            return Outcome(text: "Made \(saved.name), \(n) slides (credit \(bible.slideCredit)).", summary: "Scripture: \(passages.map(\.reference).joined(separator: "; "))")
        }
        let text = passages.map { p in
            p.reference + " (\(bible.slideCredit))\n" + p.verses.map { "\($0.verse) \($0.text)" }.joined(separator: " ")
        }
        return Outcome(text: text.joined(separator: "\n\n"))
    }
}
