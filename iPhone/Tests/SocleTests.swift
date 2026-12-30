import XCTest
@testable import Spectra

/// The shared settings of our apps: five languages, help, contact, log.
final class SocleTests: XCTestCase {
    private struct Catalog: Decodable {
        struct Entry: Decodable {
            struct Localization: Decodable {
                struct Unit: Decodable { let value: String }
                let stringUnit: Unit
            }
            let localizations: [String: Localization]?
        }
        let strings: [String: Entry]
    }

    private static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../Resources").standardized

    private static func catalog(_ name: String) throws -> Catalog {
        try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: resources.appendingPathComponent(name)))
    }

    /// `%@` and `%lld`, without their position (`%1$@`).
    private static func placeholders(_ s: String) -> [String] {
        s.matches(of: #/%(?:\d+\$)?(@|lld)/#).map { String($0.output.1) }.sorted()
    }

    func testEveryLanguageHasEveryTextAndItsVariables() throws {
        let strings = try Self.catalog("Localizable.xcstrings").strings
        XCTAssertGreaterThan(strings.count, 200)
        for (key, entry) in strings {
            for language in ["fr", "nl", "de", "es"] {
                guard let text = entry.localizations?[language]?.stringUnit.value, !text.isEmpty else {
                    XCTFail("\(language): \(key)")
                    continue
                }
                XCTAssertEqual(Self.placeholders(text), Self.placeholders(key), "\(language): \(key)")
            }
        }
        for (key, entry) in try Self.catalog("InfoPlist.xcstrings").strings {
            XCTAssertEqual(Set(entry.localizations?.keys ?? [:].keys), ["en", "fr", "nl", "de", "es"], key)
        }
    }

    func testAppDeclaresFiveLanguages() {
        XCTAssertEqual(Set(Bundle.main.localizations).subtracting(["Base"]), ["en", "fr", "nl", "de", "es"])
    }

    func testHelpIsTranslatedAndComplete() throws {
        let strings = try Self.catalog("Localizable.xcstrings").strings
        for topic in SocleApp.help {
            XCTAssertNotNil(strings[topic.title.key], topic.title.key)
            for entry in topic.entries {
                XCTAssertNotNil(strings[entry.name.key], entry.name.key)
                XCTAssertNotNil(strings[entry.text.key], entry.text.key)
            }
        }
        XCTAssertEqual(SocleApp.help.suffix(3).map(\.title.key), ["Settings", "Privacy", "If Something Goes Wrong"])
        XCTAssertEqual(Set(SocleApp.help.map(\.id)).count, SocleApp.help.count)
    }

    func testContactLink() {
        XCTAssertEqual(AboutView.mail(version: "1.0")?.absoluteString,
                       "mailto:contact@savethemall.eu?subject=Spectra%201.0")
    }

    func testJournalIsBounded() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        for i in 0..<100 { Journal.add("event \(i)", to: file, limit: 1000) }
        let text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertLessThanOrEqual(text.utf8.count, 1000)
        XCTAssertTrue(text.hasSuffix("event 99\n"))
        XCTAssertTrue(text.hasPrefix("20"), "the first line is whole")
    }
}
