#if os(iOS)
import Foundation
import Testing

/// The license notices in Zforge's page of the iOS Settings app, as the built app carries them
/// (`Settings.bundle`, written by `Scripts/generate-mobile-settings-bundle.py`).
@Suite("Acknowledgments in the iOS Settings page")
struct MobileAcknowledgmentsTests {
    private func settings() throws -> Bundle {
        let url = try #require(Bundle.main.url(forResource: "Settings", withExtension: "bundle"))
        return try #require(Bundle(url: url))
    }

    private func page(_ name: String) throws -> [String: Any] {
        let url = try settings().bundleURL.appendingPathComponent("\(name).plist")
        let list = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        return try #require(list as? [String: Any])
    }

    private func specifiers(_ name: String) throws -> [[String: Any]] {
        try #require(page(name)["PreferenceSpecifiers"] as? [[String: Any]])
    }

    @Test("Zforge's page leads to the notices of Zforge and 7-Zip")
    func pageLeadsToTheNotices() throws {
        #expect(try specifiers("Root").contains { $0["File"] as? String == "Acknowledgments" })
        #expect(try specifiers("Acknowledgments").compactMap { $0["File"] as? String } == ["License-Zforge", "License-7-Zip"])
        #expect(try specifiers("License-Zforge").compactMap { $0["FooterText"] as? String }.first?.hasPrefix("MIT License") == true)
    }

    @Test("7-Zip's page opens with the note, then its License, LGPL and unRAR texts")
    func sevenZipPage() throws {
        let texts = try specifiers("License-7-Zip").compactMap { $0["FooterText"] as? String }
        try #require(texts.count == 4)
        #expect(texts[0] == "acknowledgments.7zip.note")
        #expect(texts[1].contains("7-Zip Copyright (C)"))
        #expect(texts[2].contains("GNU LESSER GENERAL PUBLIC LICENSE"))
        #expect(texts[3].contains("unRAR"))
    }

    /// LGPL 2.1, section 6: the same notice and offer of the source as in the Mac's window.
    @Test("The note states 7-Zip's license, the published source and the offer of it, in every language")
    func noteOffersTheSource() throws {
        let table = try #require(page("License-7-Zip")["StringsTable"] as? String)
        let settings = try settings()
        let languages = settings.localizations.filter { $0 != "Base" }
        #expect(languages.count == 21)
        for language in languages {
            let path = try #require(settings.path(forResource: language, ofType: "lproj"))
            let strings = try #require(Bundle(path: path))
            let note = strings.localizedString(forKey: "acknowledgments.7zip.note", value: nil, table: table)
            for text in ["7-Zip", "GNU LGPL 2.1", "github.com/zforge-app/zforge/issues"] {
                #expect(note.contains(text), "\(language): \(text) is missing")
            }
        }
    }
}
#endif
