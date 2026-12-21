import Foundation

/// Loads a Bible translation from a file the church places in the library.
/// Supports the app's own JSON shape plus common projection XML formats
/// (Zefania, OSIS, OpenSong Bible, Beblia). Does not download or ship
/// copyrighted text: the operator supplies a file they are licensed to use.
enum BibleImport {
    struct Problem: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    /// Detects the format and returns a Bible ready for the library.
    static func load(from url: URL) throws -> Bible {
        let data = try Data(contentsOf: url)
        let nameHint = url.deletingPathExtension().lastPathComponent
        return try load(data: data, nameHint: nameHint)
    }

    static func load(data: Data, nameHint: String) throws -> Bible {
        if let bible = try? Bible(data: data) { return bible }
        let xml = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        guard !xml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Problem(message: "That file is empty.")
        }
        let trimmed = xml.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            throw Problem(message: "That JSON isn't a Bible file this app can read. Use {\"translation\",\"abbreviation\",\"books\"}.")
        }
        let doc: XMLDocument
        do {
            doc = try XMLDocument(xmlString: xml, options: [.documentTidyXML])
        } catch {
            throw Problem(message: "I couldn't read that as JSON or XML Bible: \(error.localizedDescription)")
        }
        guard let root = doc.rootElement() else {
            throw Problem(message: "That XML has no root element.")
        }
        let tag = root.name?.lowercased() ?? ""
        let bible: Bible
        if tag == "xmlbible" || root.elements(forName: "BIBLEBOOK").count > 0 {
            bible = try zefania(root, nameHint: nameHint)
        } else if tag == "osis" || root.elements(forName: "osisText").count > 0
                    || root.name?.lowercased() == "osistext" {
            bible = try osis(root, nameHint: nameHint)
        } else if tag == "bible", root.elements(forName: "b").count > 0 {
            bible = try openSong(root, nameHint: nameHint)
        } else if tag == "bible" {
            bible = try beblia(root, nameHint: nameHint)
        } else {
            throw Problem(message: "Unrecognized Bible XML (expected Zefania, OSIS, OpenSong or Beblia). Root was <\(root.name ?? "?")>.")
        }
        guard !bible.books.isEmpty else {
            throw Problem(message: "That file had no books or verses I could use.")
        }
        return bible
    }

    /// Writes the Bible as library JSON under `Bibles/<abbreviation>.json`.
    @MainActor
    static func saveToLibrary(_ bible: Bible, overwrite: Bool = true) throws -> URL {
        let dir = BibleLibrary.folderURL
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var file = dir.appendingPathComponent(safeFileName(bible.abbreviation) + ".json")
        if !overwrite {
            var n = 2
            while FileManager.default.fileExists(atPath: file.path) {
                file = dir.appendingPathComponent(safeFileName(bible.abbreviation) + "-\(n).json")
                n += 1
            }
        }
        let payload = Bible.File(
            translation: bible.translation,
            abbreviation: bible.abbreviation,
            copyright: bible.copyright,
            publicDomain: bible.publicDomain,
            source: bible.source,
            books: bible.books
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(payload).write(to: file, options: .atomic)
        return file
    }

    private static func safeFileName(_ s: String) -> String {
        let kept = s.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" ? Character($0) : "-" }
        let t = String(kept).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return t.isEmpty ? "Bible" : t
    }

    // MARK: Formats

    private static func zefania(_ root: XMLElement, nameHint: String) throws -> Bible {
        let info = root.elements(forName: "INFORMATION").first
        let title = text(info?.elements(forName: "title").first)
            ?? root.attribute(forName: "biblename")?.stringValue
            ?? nameHint
        let rights = text(info?.elements(forName: "rights").first)
            ?? text(info?.elements(forName: "publisher").first)
        var books: [Bible.Book] = []
        for bookEl in root.elements(forName: "BIBLEBOOK") {
            let name = bookEl.attribute(forName: "bname")?.stringValue
                ?? defaultBookName(number: Int(bookEl.attribute(forName: "bnumber")?.stringValue ?? "") ?? books.count + 1)
            var chapters: [[String]] = []
            for chEl in bookEl.elements(forName: "CHAPTER") {
                let cnum = Int(chEl.attribute(forName: "cnumber")?.stringValue ?? "") ?? chapters.count + 1
                while chapters.count < cnum { chapters.append([]) }
                var verses: [(Int, String)] = []
                for vEl in chEl.elements(forName: "VERS") {
                    let n = Int(vEl.attribute(forName: "vnumber")?.stringValue ?? "") ?? verses.count + 1
                    let t = cleanVerse(vEl.stringValue ?? "")
                    if !t.isEmpty { verses.append((n, t)) }
                }
                chapters[cnum - 1] = denseVerses(verses)
            }
            if chapters.contains(where: { !$0.isEmpty }) {
                books.append(Bible.Book(name: name, chapters: chapters))
            }
        }
        let abbr = abbreviation(from: title, hint: nameHint)
        return Bible(translation: title, abbreviation: abbr, copyright: rights, books: books, source: "zefania")
    }

    private static func openSong(_ root: XMLElement, nameHint: String) throws -> Bible {
        var books: [Bible.Book] = []
        for bookEl in root.elements(forName: "b") {
            let name = bookEl.attribute(forName: "n")?.stringValue
                ?? defaultBookName(number: books.count + 1)
            var chapters: [[String]] = []
            for chEl in bookEl.elements(forName: "c") {
                let cnum = Int(chEl.attribute(forName: "n")?.stringValue ?? "") ?? chapters.count + 1
                while chapters.count < cnum { chapters.append([]) }
                var verses: [(Int, String)] = []
                for vEl in chEl.elements(forName: "v") {
                    let n = Int(vEl.attribute(forName: "n")?.stringValue ?? "") ?? verses.count + 1
                    var t = vEl.stringValue ?? ""
                    t = t.replacingOccurrences(of: #"\[\d+\]\s*"#, with: "", options: .regularExpression)
                    t = cleanVerse(t)
                    if !t.isEmpty { verses.append((n, t)) }
                }
                chapters[cnum - 1] = denseVerses(verses)
            }
            if chapters.contains(where: { !$0.isEmpty }) {
                books.append(Bible.Book(name: name, chapters: chapters))
            }
        }
        let title = root.attribute(forName: "name")?.stringValue
            ?? root.attribute(forName: "translation")?.stringValue
            ?? nameHint
        return Bible(translation: title, abbreviation: abbreviation(from: title, hint: nameHint),
                     copyright: root.attribute(forName: "copyright")?.stringValue, books: books, source: "opensong")
    }

    private static func beblia(_ root: XMLElement, nameHint: String) throws -> Bible {
        let title = root.attribute(forName: "name")?.stringValue
            ?? root.attribute(forName: "translation")?.stringValue
            ?? nameHint
        let info = root.attribute(forName: "info")?.stringValue
        var bookEls = root.elements(forName: "book")
        if bookEls.isEmpty {
            for testament in root.elements(forName: "testament") {
                bookEls += testament.elements(forName: "book")
            }
        }
        var books: [Bible.Book] = []
        for bookEl in bookEls {
            let number = Int(bookEl.attribute(forName: "number")?.stringValue ?? "") ?? books.count + 1
            let name = bookEl.attribute(forName: "name")?.stringValue
                ?? defaultBookName(number: number)
            var chapters: [[String]] = []
            for chEl in bookEl.elements(forName: "chapter") {
                let cnum = Int(chEl.attribute(forName: "number")?.stringValue ?? "") ?? chapters.count + 1
                while chapters.count < cnum { chapters.append([]) }
                var verses: [(Int, String)] = []
                for vEl in chEl.elements(forName: "verse") {
                    let n = Int(vEl.attribute(forName: "number")?.stringValue ?? "") ?? verses.count + 1
                    let t = cleanVerse(vEl.stringValue ?? "")
                    if !t.isEmpty { verses.append((n, t)) }
                }
                chapters[cnum - 1] = denseVerses(verses)
            }
            if chapters.contains(where: { !$0.isEmpty }) {
                books.append(Bible.Book(name: name, chapters: chapters))
            }
        }
        return Bible(translation: title, abbreviation: abbreviation(from: title, hint: nameHint),
                     copyright: info, books: books, source: "beblia")
    }

    private static func osis(_ root: XMLElement, nameHint: String) throws -> Bible {
        let osisText = root.name?.lowercased() == "osistext" ? root
            : (root.elements(forName: "osisText").first ?? root)
        let work = osisText.elements(forName: "header").first?
            .elements(forName: "work").first
        let title = text(work?.elements(forName: "title").first)
            ?? text(work?.elements(forName: "description").first)
            ?? osisText.attribute(forName: "osisIDWork")?.stringValue
            ?? nameHint
        let rights = text(work?.elements(forName: "rights").first)
        var books: [Bible.Book] = []
        let divs = osisText.elements(forName: "div").filter {
            ($0.attribute(forName: "type")?.stringValue ?? "").lowercased() == "book"
                || $0.attribute(forName: "osisID") != nil
        }
        let bookNodes = divs.isEmpty ? osisText.elements(forName: "div") : divs
        for bookEl in bookNodes {
            let osisID = bookEl.attribute(forName: "osisID")?.stringValue ?? ""
            let name = bookEl.attribute(forName: "name")?.stringValue
                ?? osisBookName(osisID)
                ?? defaultBookName(number: books.count + 1)
            var chapters: [[String]] = []
            var chapterEls = bookEl.elements(forName: "chapter")
            if chapterEls.isEmpty {
                chapterEls = bookEl.elements(forName: "div").filter {
                    ($0.attribute(forName: "type")?.stringValue ?? "").lowercased() == "chapter"
                }
            }
            for (i, chEl) in chapterEls.enumerated() {
                let cnum = chapterNumber(chEl.attribute(forName: "osisID")?.stringValue) ?? (i + 1)
                while chapters.count < cnum { chapters.append([]) }
                var verses: [(Int, String)] = []
                var verseEls = chEl.elements(forName: "verse")
                if verseEls.isEmpty {
                    // Some OSIS files use milestones; fall back to direct children named verse.
                    verseEls = chEl.children?.compactMap { $0 as? XMLElement }.filter { $0.name == "verse" } ?? []
                }
                for (j, vEl) in verseEls.enumerated() {
                    let n = verseNumber(vEl.attribute(forName: "osisID")?.stringValue) ?? (j + 1)
                    let t = cleanVerse(vEl.stringValue ?? "")
                    if !t.isEmpty { verses.append((n, t)) }
                }
                chapters[cnum - 1] = denseVerses(verses)
            }
            if chapters.contains(where: { !$0.isEmpty }) {
                books.append(Bible.Book(name: name, chapters: chapters))
            }
        }
        return Bible(translation: title, abbreviation: abbreviation(from: title, hint: nameHint),
                     copyright: rights, books: books, source: "osis")
    }

    // MARK: Helpers

    private static func text(_ el: XMLElement?) -> String? {
        guard let s = el?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }

    private static func cleanVerse(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "\n", with: " ")
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        // Strip simple note tags left as text.
        while let a = t.range(of: "<NOTE"), let b = t.range(of: "</NOTE") {
            let end = t[b.upperBound...].firstIndex(of: ">").map { t.index(after: $0) } ?? b.upperBound
            t.removeSubrange(a.lowerBound..<end)
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func denseVerses(_ pairs: [(Int, String)]) -> [String] {
        guard let max = pairs.map(\.0).max(), max > 0 else { return [] }
        var out = Array(repeating: "", count: max)
        for (n, t) in pairs where n >= 1 && n <= max { out[n - 1] = t }
        return out
    }

    private static func abbreviation(from title: String, hint: String) -> String {
        let fromHint = hint.uppercased().filter { $0.isLetter || $0.isNumber }
        if (2...8).contains(fromHint.count) { return fromHint }
        let words = title.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        if words.count >= 2 {
            let initials = String(words.prefix(4).compactMap { $0.first }).uppercased()
            if initials.count >= 2 { return initials }
        }
        let compact = title.uppercased().filter { $0.isLetter || $0.isNumber }
        return String(compact.prefix(8)).isEmpty ? "BIBLE" : String(compact.prefix(8))
    }

    private static func chapterNumber(_ osisID: String?) -> Int? {
        guard let parts = osisID?.split(separator: "."), parts.count >= 2 else { return nil }
        return Int(parts[1])
    }

    private static func verseNumber(_ osisID: String?) -> Int? {
        guard let parts = osisID?.split(separator: "."), parts.count >= 3 else { return nil }
        return Int(parts[2])
    }

    private static func osisBookName(_ id: String) -> String? {
        Self.osisNames[id]
    }

    private static func defaultBookName(number: Int) -> String {
        let names = [
            "Genesis", "Exodus", "Leviticus", "Numbers", "Deuteronomy", "Joshua", "Judges", "Ruth",
            "1 Samuel", "2 Samuel", "1 Kings", "2 Kings", "1 Chronicles", "2 Chronicles", "Ezra", "Nehemiah",
            "Esther", "Job", "Psalms", "Proverbs", "Ecclesiastes", "Song of Solomon", "Isaiah", "Jeremiah",
            "Lamentations", "Ezekiel", "Daniel", "Hosea", "Joel", "Amos", "Obadiah", "Jonah", "Micah",
            "Nahum", "Habakkuk", "Zephaniah", "Haggai", "Zechariah", "Malachi", "Matthew", "Mark", "Luke",
            "John", "Acts", "Romans", "1 Corinthians", "2 Corinthians", "Galatians", "Ephesians", "Philippians",
            "Colossians", "1 Thessalonians", "2 Thessalonians", "1 Timothy", "2 Timothy", "Titus", "Philemon",
            "Hebrews", "James", "1 Peter", "2 Peter", "1 John", "2 John", "3 John", "Jude", "Revelation",
        ]
        guard number >= 1, number <= names.count else { return "Book \(number)" }
        return names[number - 1]
    }

    private static let osisNames: [String: String] = [
        "Gen": "Genesis", "Exod": "Exodus", "Lev": "Leviticus", "Num": "Numbers", "Deut": "Deuteronomy",
        "Josh": "Joshua", "Judg": "Judges", "Ruth": "Ruth", "1Sam": "1 Samuel", "2Sam": "2 Samuel",
        "1Kgs": "1 Kings", "2Kgs": "2 Kings", "1Chr": "1 Chronicles", "2Chr": "2 Chronicles",
        "Ezra": "Ezra", "Neh": "Nehemiah", "Esth": "Esther", "Job": "Job", "Ps": "Psalms", "Prov": "Proverbs",
        "Eccl": "Ecclesiastes", "Song": "Song of Solomon", "Isa": "Isaiah", "Jer": "Jeremiah",
        "Lam": "Lamentations", "Ezek": "Ezekiel", "Dan": "Daniel", "Hos": "Hosea", "Joel": "Joel",
        "Amos": "Amos", "Obad": "Obadiah", "Jonah": "Jonah", "Mic": "Micah", "Nah": "Nahum",
        "Hab": "Habakkuk", "Zeph": "Zephaniah", "Hag": "Haggai", "Zech": "Zechariah", "Mal": "Malachi",
        "Matt": "Matthew", "Mark": "Mark", "Luke": "Luke", "John": "John", "Acts": "Acts", "Rom": "Romans",
        "1Cor": "1 Corinthians", "2Cor": "2 Corinthians", "Gal": "Galatians", "Eph": "Ephesians",
        "Phil": "Philippians", "Col": "Colossians", "1Thess": "1 Thessalonians", "2Thess": "2 Thessalonians",
        "1Tim": "1 Timothy", "2Tim": "2 Timothy", "Titus": "Titus", "Phlm": "Philemon", "Heb": "Hebrews",
        "Jas": "James", "1Pet": "1 Peter", "2Pet": "2 Peter", "1John": "1 John", "2John": "2 John",
        "3John": "3 John", "Jude": "Jude", "Rev": "Revelation",
    ]
}
