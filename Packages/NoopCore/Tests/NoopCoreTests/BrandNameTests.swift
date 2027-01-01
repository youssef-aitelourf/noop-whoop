import Foundation
import XCTest

/// The app is called « Vigie » on screen. The old name stays only where it is an identifier or a file name.
final class BrandNameTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().appending(path: "../../../..").standardizedFileURL

    /// The old name as a word: not `noop.example.com`, `NOOP_AI_MODEL`, `NoopCore` or `NOOPRAW1`.
    private let oldName = try! NSRegularExpression(pattern: "(?<![A-Za-z0-9_])(Noop|NOOP)(?![A-Za-z0-9_])")

    /// File names, kept so that nothing is lost on update (decided on 01/01/2027).
    private let keptFileNames = [
        "Noop - copie automatique.json", "Noop - automatic copy.json",
        "Noop - copie du \\(LocalDay.today).json", "Noop - copie du %@.json", "Noop - copy of %@.json",
    ]

    private func saysOldName(_ text: String) -> Bool {
        var rest = text
        for name in keptFileNames { rest = rest.replacingOccurrences(of: name, with: "") }
        return oldName.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)) != nil
    }

    func testNoSwiftStringSaysTheOldName() throws {
        let literal = try NSRegularExpression(pattern: #""(?:\\.|[^"\\])*""#)
        var found: [String] = []
        var files = 0
        for folder in ["Noop", "NoopWidgets", "Shared", "Packages/NoopCore/Sources"] {
            let enumerator = try XCTUnwrap(FileManager.default.enumerator(
                at: root.appending(path: folder), includingPropertiesForKeys: nil
            ))
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                files += 1
                var isBlock = false
                for (index, line) in try String(contentsOf: url, encoding: .utf8)
                    .split(separator: "\n", omittingEmptySubsequences: false).map(String.init).enumerated() {
                    let code = line.trimmingCharacters(in: .whitespaces)
                    // The app's data folder.
                    if code.contains(#"appendingPathComponent("Noop", isDirectory: true)"#) { continue }
                    let texts: [String]
                    if code.components(separatedBy: #"""""#).count % 2 == 0 {
                        isBlock.toggle()
                        texts = []
                    } else if isBlock {
                        texts = [code]
                    } else if code.hasPrefix("//") {
                        texts = []
                    } else {
                        texts = literal.matches(in: code, range: NSRange(code.startIndex..., in: code))
                            .compactMap { Range($0.range, in: code).map { String(code[$0]) } }
                    }
                    if texts.contains(where: saysOldName) {
                        found.append("\(url.lastPathComponent):\(index + 1)")
                    }
                }
            }
        }
        XCTAssertGreaterThan(files, 100)
        XCTAssertEqual(found.sorted(), [])
    }

    func testNoTranslationSaysTheOldName() throws {
        for path in [
            "Noop/Resources/Localizable.xcstrings",
            "Noop/Resources/InfoPlist.xcstrings",
            "Packages/NoopCore/Sources/NoopCore/Resources/Localizable.xcstrings",
        ] {
            let catalog = try XCTUnwrap(JSONSerialization.jsonObject(
                with: Data(contentsOf: root.appending(path: path))
            ) as? [String: Any])
            let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])
            let found = strings.filter { key, value in
                saysOldName(key) || values(of: value).contains(where: saysOldName)
            }
            XCTAssertEqual(found.keys.sorted(), [], path)
        }
    }

    /// The names under the icon and the permission requests, and what generates them.
    func testIosShowsTheNewName() throws {
        for (path, name) in [("Noop/Resources/Info.plist", "Vigie"), ("NoopWidgets/Info.plist", "Vigie Widgets")] {
            let plist = try XCTUnwrap(PropertyListSerialization.propertyList(
                from: Data(contentsOf: root.appending(path: path)), format: nil
            ) as? [String: Any])
            XCTAssertEqual(plist["CFBundleDisplayName"] as? String, name, path)
            let shown = plist.filter { $0.key.hasSuffix("UsageDescription") }.compactMap { $0.value as? String }
            XCTAssertEqual(shown.filter(saysOldName), [], path)
        }
        let shownLines = try ["project.yml", "scripts/generate-source.py"].flatMap { path in
            try String(contentsOf: root.appending(path: path), encoding: .utf8)
                .split(separator: "\n").map(String.init)
                .filter { $0.contains("UsageDescription") || $0.contains("CFBundleDisplayName") }
        }
        XCTAssertGreaterThan(shownLines.count, 14)
        XCTAssertEqual(shownLines.filter(saysOldName), [])
    }

    private func values(of node: Any) -> [String] {
        guard let node = node as? [String: Any] else { return [] }
        return node.flatMap { key, value in
            key == "value" ? [value as? String].compactMap { $0 } : values(of: value)
        }
    }
}
