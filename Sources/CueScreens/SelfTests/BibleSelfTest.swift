// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import Foundation
import AppKit

/// Bible import and on-slide credit: CUESCREENS_BIBLETEST=<report.json> on a
/// throwaway library (CUESCREENS_LIBRARY). Uses only synthetic fixture text
/// (never real NIV verses).
@MainActor
enum BibleSelfTest {
    static func runIfAsked() {
        guard let out = ProcessInfo.processInfo.environment["CUESCREENS_BIBLETEST"] else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            var r: [String: Any] = [:]
            func check(_ name: String, _ ok: Bool) { r[name] = ok }

            // Bundled KJV credit matches the historic on-slide pattern.
            check("kjv.slideCredit", Bible.kjv.slideCredit == "KJV")
            if let p = try? Bible.kjv.passages("John 3:16") {
                let slides = Bible.kjv.presentation(p)
                let body = slides.groups.first?.slides.first?.elements.first?.text ?? ""
                check("kjv.slide.hasReferenceCredit", body.contains("John 3:16 KJV"))
            } else {
                check("kjv.slide.hasReferenceCredit", false)
            }

            // Synthetic translation shaped like NIV for credit rules only:
            // three empty chapters then chapter 3 with 16 placeholder verses.
            // Never real NIV text. Credit must stay on the slide (same pattern
            // as KJV), never weaker / omitted.
            let johnChapters: [[String]] = [
                ["c1v1"],
                ["c2v1"],
                (1...16).map { "Test verse \($0)." },
            ]
            let nivShaped = Bible(
                translation: "Test English Version",
                abbreviation: "NIV",
                copyright: "Copyright notice for the test fixture only. Not Biblica text.",
                books: [Bible.Book(name: "John", chapters: johnChapters)]
            )
            check("nivShaped.slideCredit.trademark", nivShaped.slideCredit == "NIV®")
            do {
                let passages = try nivShaped.passages("John 3:16")
                let pres = nivShaped.presentation(passages)
                let slide = pres.groups.first?.slides.first
                let body = slide?.elements.first?.text ?? ""
                check("nivShaped.slide.hasReferenceCredit", body.contains("John 3:16 NIV®"))
                check("nivShaped.notes.fullCopyright", (slide?.notes ?? "").contains("Copyright notice for the test fixture only"))
            } catch {
                check("nivShaped.slide.hasReferenceCredit", false)
                check("nivShaped.notes.fullCopyright", false)
                r["nivShaped.error"] = error.localizedDescription
            }

            // JSON round-trip into the library Bibles folder.
            let dir = BibleLibrary.folderURL
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let sampleURL = dir.appendingPathComponent("TEV.json")
            let sample = """
            {"translation":"Test English Version","abbreviation":"TEV","slideCredit":"TEV","copyright":"Test copyright line.","books":[{"name":"Jude","chapters":[["Greeting from the test fixture.","Mercy and peace from the test fixture.","Beloved test verse three."]]}]}
            """
            try? sample.data(using: .utf8)?.write(to: sampleURL, options: .atomic)
            BibleLibrary.invalidate()
            let loaded = BibleLibrary.available().first { $0.abbreviation == "TEV" }
            check("library.loadsJSON", loaded != nil && loaded?.books.count == 1)
            if let loaded, let passages = try? loaded.passages("Jude 2") {
                let body = loaded.presentation(passages).groups.first?.slides.first?.elements.first?.text ?? ""
                check("library.slide.credit", body.contains("Jude 2 TEV") || body.contains("\nJude 2 TEV"))
                check("library.notes.copyright", (loaded.presentation(passages).groups.first?.slides.first?.notes ?? "").contains("Test copyright line."))
            } else {
                check("library.slide.credit", false)
                check("library.notes.copyright", false)
            }

            // Zefania XML import (synthetic).
            let zefania = """
            <?xml version="1.0"?>
            <XMLBIBLE biblename="Zefania Test">
              <INFORMATION><title>Zefania Test</title><rights>Zefania test rights.</rights></INFORMATION>
              <BIBLEBOOK bnumber="65" bname="Jude">
                <CHAPTER cnumber="1">
                  <VERS vnumber="1">Zefania verse one.</VERS>
                  <VERS vnumber="2">Zefania verse two.</VERS>
                </CHAPTER>
              </BIBLEBOOK>
            </XMLBIBLE>
            """
            do {
                let bible = try BibleImport.load(data: Data(zefania.utf8), nameHint: "ZEF")
                check("zefania.books", bible.books.count == 1 && bible.books[0].name == "Jude")
                check("zefania.verses", (try? bible.passages("Jude 1-2"))?.first?.verses.count == 2)
                let url = try BibleImport.saveToLibrary(bible, overwrite: true)
                check("zefania.saved", FileManager.default.fileExists(atPath: url.path))
            } catch {
                check("zefania.books", false)
                check("zefania.verses", false)
                check("zefania.saved", false)
                r["zefania.error"] = error.localizedDescription
            }

            // OpenSong Bible XML (synthetic).
            let openSong = """
            <?xml version="1.0"?>
            <bible name="OpenSong Test">
              <b n="Jude">
                <c n="1">
                  <v n="1">OpenSong verse one.</v>
                  <v n="2">OpenSong verse two.</v>
                </c>
              </b>
            </bible>
            """
            do {
                let bible = try BibleImport.load(data: Data(openSong.utf8), nameHint: "OST")
                check("opensong.books", bible.books.first?.name == "Jude")
                check("opensong.lookup", (try? bible.passages("Jude 2"))?.first?.verses.first?.text == "OpenSong verse two.")
            } catch {
                check("opensong.books", false)
                check("opensong.lookup", false)
                r["opensong.error"] = error.localizedDescription
            }

            let failed = r.keys.compactMap { key -> String? in
                if let b = r[key] as? Bool, b == false { return key }
                return nil
            }.sorted()
            r["failed"] = failed
            let path = out == "1" ? Store.shared.root.appendingPathComponent("bible-report.json") : URL(fileURLWithPath: out)
            if let data = try? JSONSerialization.data(withJSONObject: r, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: path, options: .atomic)
            }
            NSApp.terminate(nil)
        }
    }
}
#endif
