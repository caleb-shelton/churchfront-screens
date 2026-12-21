import Foundation
import AppKit

/// Bundled KJV plus any translations the church has put in the library's
/// `Bibles/` folder. Selection is remembered in UserDefaults. This never
/// downloads scripture text.
@MainActor
enum BibleLibrary {
    static let selectedKey = "bibleTranslation"
    static let folderName = "Bibles"

    /// Where imported Bibles live: `<library>/Bibles/*.json` (and original XML kept beside them if the operator wants).
    static var folderURL: URL { Store.shared.root.appendingPathComponent(folderName) }

    private static var cache: [Bible]?
    private static var cacheRoot: String?

    /// Every usable translation: bundled KJV first, then library files by abbreviation.
    static func available() -> [Bible] {
        refreshIfNeeded()
        return cache ?? [Bible.kjv]
    }

    /// The translation the Bible sheet, text commands and assistant use.
    static var selected: Bible {
        let list = available()
        let wanted = UserDefaults.standard.string(forKey: selectedKey)
        if let wanted, let match = list.first(where: { $0.abbreviation.caseInsensitiveCompare(wanted) == .orderedSame }) {
            return match
        }
        return list.first ?? Bible.kjv
    }

    static func select(_ abbreviation: String) {
        UserDefaults.standard.set(abbreviation, forKey: selectedKey)
    }

    /// Drop the in-memory list so the next call re-reads the library folder.
    static func invalidate() {
        cache = nil
        cacheRoot = nil
    }

    /// Import a church-supplied file into `Bibles/`, select it, and return it.
    @discardableResult
    static func importFile(from url: URL) throws -> Bible {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let bible = try BibleImport.load(from: url)
        _ = try BibleImport.saveToLibrary(bible, overwrite: true)
        // Keep a copy of the original beside the JSON when it was not already JSON.
        if url.pathExtension.lowercased() != "json" {
            let dest = folderURL.appendingPathComponent(url.lastPathComponent)
            try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: dest)
            try? FileManager.default.copyItem(at: url, to: dest)
        }
        invalidate()
        select(bible.abbreviation)
        return bible
    }

    /// Open-panel helper for the Bible sheet and Settings.
    static func pickAndImport() -> String? {
        let panel = NSOpenPanel()
        panel.message = "Choose a Bible file you are licensed to use (JSON, Zefania, OSIS, OpenSong or Beblia XML)"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.json, .xml, .data]
        panel.allowsOtherFileTypes = true
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            let bible = try importFile(from: url)
            let credit = bible.slideCredit.isEmpty ? bible.abbreviation : bible.slideCredit
            return "Imported \(bible.translation) (\(credit)). It is selected for scripture slides."
        } catch {
            return error.localizedDescription
        }
    }

    private static func refreshIfNeeded() {
        let root = Store.shared.root.path
        if cache != nil, cacheRoot == root { return }
        cacheRoot = root
        var list: [Bible] = [Bible.kjv]
        let dir = folderURL
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        for url in urls where url.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: url), let bible = try? Bible(data: data) else { continue }
            if bible.abbreviation.caseInsensitiveCompare("KJV") == .orderedSame { continue }
            if list.contains(where: { $0.abbreviation.caseInsensitiveCompare(bible.abbreviation) == .orderedSame }) { continue }
            list.append(bible)
        }
        // Also accept a lone XML the church dropped in without converting yet.
        for url in urls where ["xml", "xmm", "osis"].contains(url.pathExtension.lowercased()) {
            guard let bible = try? BibleImport.load(from: url) else { continue }
            if list.contains(where: { $0.abbreviation.caseInsensitiveCompare(bible.abbreviation) == .orderedSame }) { continue }
            if let saved = try? BibleImport.saveToLibrary(bible, overwrite: false) {
                if let data = try? Data(contentsOf: saved), let again = try? Bible(data: data) {
                    list.append(again)
                } else {
                    list.append(bible)
                }
            } else {
                list.append(bible)
            }
        }
        cache = list
    }
}
