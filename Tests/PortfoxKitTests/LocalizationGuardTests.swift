import Foundation
import Testing

/// Whole-catalog invariants for `App/Portfox/Resources/Localizable.xcstrings`.
/// Catches missing languages, untranslated keys, broken placeholders, stale
/// entries, and incomplete CLDR plural forms before a build ships.
@Suite("localization guards")
struct LocalizationGuardTests {
    private static let requiredLanguages: [String: Set<String>] = [
        "cs": ["one", "few", "many", "other"],
        "de": ["one", "other"],
        "es": ["one", "many", "other"],
        "fr": ["one", "many", "other"]
    ]

    private static let englishPlurals: Set<String> = ["one", "other"]

    @Test("catalog has no stale entries")
    func noStaleEntries() throws {
        let catalog = try Self.loadCatalog()
        let stale = catalog.strings.filter { $0.value.extractionState == "stale" }.map(\.key).sorted()
        #expect(stale.isEmpty, "stale catalog keys: \(stale)")
    }

    @Test("every translatable key is translated into cs, de, es and fr")
    func everyKeyTranslated() throws {
        let catalog = try Self.loadCatalog()
        let languages = Self.requiredLanguages.keys.sorted()

        for (key, entry) in catalog.strings.sorted(by: { $0.key < $1.key }) where entry.shouldTranslate != false {
            let localizations = entry.localizations ?? [:]
            for language in languages {
                let localization = try #require(
                    localizations[language],
                    "key \"\(key)\" is missing language \(language)"
                )
                Self.verifyTranslated(localization, key: key, language: language)
            }
        }
    }

    @Test("every translation preserves source placeholders and required plural categories")
    func placeholdersAndPlurals() throws {
        let catalog = try Self.loadCatalog()
        let languages = Self.requiredLanguages.keys.sorted()

        for (key, entry) in catalog.strings.sorted(by: { $0.key < $1.key }) where entry.shouldTranslate != false {
            let expectedPlaceholders = Self.placeholders(in: key)
            let english = entry.localizations?["en"]
            let englishHasPlural = english?.variations?.plural != nil
            let englishHasSubstitutions = english?.substitutions != nil

            if let plural = english?.variations?.plural {
                #expect(Set(plural.keys) == Self.englishPlurals, "key \"\(key)\" en plural categories mismatch")
            }

            for language in languages {
                guard let localization = entry.localizations?[language] else { continue }
                let categories = Self.requiredLanguages[language] ?? []

                if englishHasPlural {
                    #expect(localization.variations?.plural != nil, "key \"\(key)\" [\(language)] missing plural variations")
                }
                if englishHasSubstitutions {
                    #expect(localization.substitutions != nil, "key \"\(key)\" [\(language)] missing plural substitutions")
                }

                Self.verifyStructure(
                    localization,
                    expectedPlaceholders: expectedPlaceholders,
                    requiredPlurals: categories,
                    key: key,
                    language: language
                )
            }
        }
    }

    // MARK: - Verification

    private static func verifyTranslated(_ localization: Localization, key: String, language: String) {
        var foundLeaf = false
        if let unit = localization.stringUnit {
            foundLeaf = true
            #expect(unit.state == "translated", "key \"\(key)\" [\(language)] state is \(unit.state)")
            #expect(!unit.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "key \"\(key)\" [\(language)] is empty")
        }
        if let plural = localization.variations?.plural {
            for (category, variant) in plural {
                foundLeaf = true
                let unit = variant.stringUnit
                #expect(unit?.state == "translated", "key \"\(key)\" [\(language).\(category)] state is not translated")
                #expect(
                    !(unit?.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true),
                    "key \"\(key)\" [\(language).\(category)] is empty"
                )
            }
        }
        if let substitutions = localization.substitutions {
            for (name, substitution) in substitutions {
                for (category, variant) in substitution.variations?.plural ?? [:] {
                    foundLeaf = true
                    let unit = variant.stringUnit
                    #expect(unit?.state == "translated", "key \"\(key)\" [\(language).\(name).\(category)] state is not translated")
                    #expect(
                        !(unit?.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true),
                        "key \"\(key)\" [\(language).\(name).\(category)] is empty"
                    )
                }
            }
        }
        #expect(foundLeaf, "key \"\(key)\" [\(language)] has no stringUnit or plural variations")
    }

    private static func verifyStructure(
        _ localization: Localization,
        expectedPlaceholders: [Placeholder],
        requiredPlurals: Set<String>,
        key: String,
        language: String
    ) {
        if let substitutions = localization.substitutions {
            let template = localization.stringUnit?.value ?? ""
            var actual = placeholders(in: template)
            for (name, substitution) in substitutions {
                #expect(template.contains("%#@\(name)@"), "key \"\(key)\" [\(language)] template missing %#@\(name)@")
                actual.append(Placeholder(position: substitution.argNum, specifier: substitution.formatSpecifier))
                let plural = substitution.variations?.plural ?? [:]
                #expect(Set(plural.keys) == requiredPlurals, "key \"\(key)\" [\(language).\(name)] plural categories mismatch")
                for (category, variant) in plural {
                    let text = variant.stringUnit?.value ?? ""
                    #expect(text.contains("%arg"), "key \"\(key)\" [\(language).\(name).\(category)] missing %arg")
                }
            }
            #expect(
                actual.sorted() == expectedPlaceholders.sorted(),
                "key \"\(key)\" [\(language)] placeholders mismatch: \(actual) vs \(expectedPlaceholders)"
            )
            return
        }

        if let plural = localization.variations?.plural {
            #expect(Set(plural.keys) == requiredPlurals, "key \"\(key)\" [\(language)] plural categories mismatch")
            for (category, variant) in plural {
                let actual = placeholders(in: variant.stringUnit?.value ?? "")
                #expect(
                    actual.sorted() == expectedPlaceholders.sorted(),
                    "key \"\(key)\" [\(language).\(category)] placeholders mismatch: \(actual) vs \(expectedPlaceholders)"
                )
            }
            return
        }

        if let unit = localization.stringUnit {
            let actual = placeholders(in: unit.value)
            #expect(
                actual.sorted() == expectedPlaceholders.sorted(),
                "key \"\(key)\" [\(language)] placeholders mismatch: \(actual) vs \(expectedPlaceholders)"
            )
        }
    }

    // MARK: - Placeholders

    private struct Placeholder: Equatable, Comparable, CustomStringConvertible {
        let position: Int
        let specifier: String

        var description: String { "%\(position)$\(specifier)" }

        static func < (lhs: Placeholder, rhs: Placeholder) -> Bool {
            lhs.position != rhs.position ? lhs.position < rhs.position : lhs.specifier < rhs.specifier
        }
    }

    private static func placeholders(in text: String) -> [Placeholder] {
        let pattern = /%(?:(\d+)\$)?(lld|lu|ld|[@dfu])/
        var result: [Placeholder] = []
        var implicitPosition = 1
        for match in text.matches(of: pattern) {
            let position = match.output.1.flatMap { Int($0) } ?? implicitPosition
            implicitPosition += 1
            result.append(Placeholder(position: position, specifier: String(match.output.2)))
        }
        return result
    }

    // MARK: - Catalog decoding

    private struct Catalog: Decodable {
        let sourceLanguage: String
        let strings: [String: Entry]
    }

    private struct Entry: Decodable {
        let extractionState: String?
        let shouldTranslate: Bool?
        let localizations: [String: Localization]?
    }

    private struct Localization: Decodable {
        let stringUnit: StringUnit?
        let variations: Variations?
        let substitutions: [String: Substitution]?
    }

    private struct StringUnit: Decodable {
        let state: String
        let value: String
    }

    private struct Variations: Decodable {
        let plural: [String: Localization]?
    }

    private struct Substitution: Decodable {
        let argNum: Int
        let formatSpecifier: String
        let variations: Variations?
    }

    private static func loadCatalog() throws -> Catalog {
        let url = repositoryRoot().appending(path: "App/Portfox/Resources/Localizable.xcstrings")
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(Catalog.self, from: data)
    }

    private static func repositoryRoot() -> URL {
        var directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while directory.path != "/" {
            if FileManager.default.fileExists(atPath: directory.appending(path: "Package.swift").path) {
                return directory
            }
            directory = directory.deletingLastPathComponent()
        }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    }
}
