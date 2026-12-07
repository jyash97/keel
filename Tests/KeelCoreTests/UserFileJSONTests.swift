// UserFileJSONTests.swift
// How Keel writes a JSON file of the person's after changing its own entries (UserFileJSON): everything Keel did
// not change stays byte for byte (key order, spacing, escapes, number spelling, final newline), what it adds follows
// the file's own layout, and adding something and taking it out again gives the file back to the byte.
import XCTest
@testable import KeelCore

final class UserFileJSONTests: XCTestCase {

    private func layoutText(_ doc: [String: Any], like original: String?) -> String {
        String(decoding: UserFileJSON.data(for: doc, like: original.map { Data($0.utf8) }), as: UTF8.self)
    }

    private func layoutParse(_ text: String) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    /// The way Claude Code writes settings.json: two spaces, `": "`, a final newline.
    private let claudeStyle = "{\n  \"model\": \"opus\",\n  \"permissions\": {\n    \"allow\": [\n      \"Bash(npm test:*)\"\n    ]\n  }\n}\n"

    /// Several layouts a person's file may have.
    private var layouts: [String] {
        [claudeStyle,
         "{\n  \"model\" : \"sonnet\",\n  \"env\" : {\n    \"A\" : \"1\"\n  }\n}",                       // JSONSerialization
         "{\n    \"model\": \"opus\",\n    \"env\": {\n        \"A\": \"1\"\n    }\n}",                // four spaces
         "{\n\t\"model\": \"opus\",\n\t\"env\": {\n\t\t\"A\": \"1\"\n\t}\n}\n\n",                     // tabs
         "{\r\n  \"model\": \"opus\",\r\n  \"env\": {\r\n    \"A\": \"1\"\r\n  }\r\n}\r\n",            // CRLF
         "{ \"model\":\"opus\" ,\"env\":{\"A\":\"1\"} }",                                                // one line, odd
         "\u{FEFF}{\"model\":\"opus\",\"env\":{\"A\":\"1\"}}"]                                           // BOM, compact
    }

    // MARK: - Nothing changed

    func testAnUnchangedDocumentComesBackByteForByte() throws {
        for text in layouts {
            let doc = try layoutParse(text.replacingOccurrences(of: "\u{FEFF}", with: ""))
            XCTAssertEqual(layoutText(doc, like: text), text)
        }
    }

    // MARK: - Keel adds, then takes out

    func testKeysKeelAddsGoAfterTheOthersInTheFilesLayout() throws {
        var doc = try layoutParse(claudeStyle)
        doc["statusLine"] = ["type": "command", "command": "keel.sh"]
        doc["hooks"] = ["Stop": [["hooks": [["type": "command", "command": "k Stop"]]]]]
        let expected = "{\n  \"model\": \"opus\",\n  \"permissions\": {\n    \"allow\": [\n      \"Bash(npm test:*)\"\n    ]\n  },\n"
            + "  \"hooks\": {\n    \"Stop\": [\n      {\n        \"hooks\": [\n          {\n            \"command\": \"k Stop\",\n"
            + "            \"type\": \"command\"\n          }\n        ]\n      }\n    ]\n  },\n"
            + "  \"statusLine\": {\n    \"command\": \"keel.sh\",\n    \"type\": \"command\"\n  }\n}\n"
        XCTAssertEqual(layoutText(doc, like: claudeStyle), expected)
    }

    func testAddingEntriesAndTakingThemOutGivesEveryLayoutBack() throws {
        for text in layouts {
            let original = try layoutParse(text.replacingOccurrences(of: "\u{FEFF}", with: ""))
            var added = original
            var env = (added["env"] as? [String: Any]) ?? [:]
            env["KEEL"] = "1"
            added["env"] = env
            let entry: [String: Any] = ["type": "command", "command": "g.sh", "timeout": 600]
            let group: [String: Any] = ["matcher": "*", "hooks": [entry]]
            added["hooks"] = ["PreToolUse": [group]]
            let on = layoutText(added, like: text)
            XCTAssertTrue(UserFileJSON.same(try layoutParse(on.replacingOccurrences(of: "\u{FEFF}", with: "")), added), on)
            XCTAssertEqual(layoutText(original, like: on), text, "back to the byte: \(text)")
        }
    }

    func testAnObjectOnOneLineStaysOnOneLine() {
        XCTAssertEqual(layoutText(["a": ["x": 1, "y": 2], "b": 2], like: "{\"a\": {\"x\": 1}, \"b\": 2}"),
                       "{\"a\": {\"x\": 1, \"y\": 2}, \"b\": 2}")
    }

    func testAListGrowsInItsOwnLayout() {
        let text = "\u{FEFF}{\r\n\t\"a\": [\r\n\t\t1\r\n\t]\r\n}\r\n"
        XCTAssertEqual(layoutText(["a": [1, 2]], like: text), "\u{FEFF}{\r\n\t\"a\": [\r\n\t\t1,\r\n\t\t2\r\n\t]\r\n}\r\n")
    }

    func testTheColonOfTheFileIsKept() {
        XCTAssertEqual(layoutText(["model": "sonnet", "hooks": ["Stop": [Any]()]], like: "{\n  \"model\" : \"sonnet\"\n}"),
                       "{\n  \"model\" : \"sonnet\",\n  \"hooks\" : {\n    \"Stop\" : []\n  }\n}")
    }

    // MARK: - What stays as it was written

    func testUnchangedNumbersAndEscapesKeepTheirSpelling() {
        let text = "{\n  \"n\": 1.50,\n  \"s\": \"caf\\u00e9 \\/\",\n  \"m\": 1\n}"
        XCTAssertEqual(layoutText(["n": 1.5, "s": "café /", "m": 2], like: text),
                       "{\n  \"n\": 1.50,\n  \"s\": \"caf\\u00e9 \\/\",\n  \"m\": 2\n}")
    }

    func testANewFileGetsTwoSpacesKeysInNameOrderAndAFinalNewline() {
        XCTAssertEqual(layoutText(["b": 1, "a": ["x"]], like: nil), "{\n  \"a\": [\n    \"x\"\n  ],\n  \"b\": 1\n}\n")
        XCTAssertEqual(layoutText(["a": true], like: "   \n"), "{\n  \"a\": true\n}\n", "a blank file is a new one")
    }

    func testAKeyWrittenTwiceIsNotFollowed() {
        XCTAssertEqual(layoutText(["a": 2], like: "{\"a\":1,\"a\":2}"), "{\n  \"a\": 2\n}\n")
    }

    // MARK: - Small rules

    func testStringsAreEscapedLikeJSONStringify() {
        XCTAssertEqual(UserFileJSON.quoted("a\"b\\c\n\u{01}/é"), "\"a\\\"b\\\\c\\n\\u0001/é\"")
    }

    func testNumbersBooleansAndNullAreWrittenPlainly() {
        XCTAssertEqual(UserFileJSON.leafText(600), "600")
        XCTAssertEqual(UserFileJSON.leafText(2.5), "2.5")
        XCTAssertEqual(UserFileJSON.leafText(true), "true")
        XCTAssertEqual(UserFileJSON.leafText(NSNumber(value: false)), "false")
        XCTAssertEqual(UserFileJSON.leafText(NSNull()), "null")
    }

    func testTrueIsNeverTheSameAsOne() {
        XCTAssertFalse(UserFileJSON.same(true, 1))
        XCTAssertFalse(UserFileJSON.same(NSNumber(value: 0), false))
        XCTAssertTrue(UserFileJSON.same(1, 1.0))
        let list: [Any] = [1, "x", NSNull()]
        XCTAssertTrue(UserFileJSON.same(["a": list], ["a": list]))
        XCTAssertFalse(UserFileJSON.same(["a": 1], ["a": 1, "b": 2]))
        XCTAssertFalse(UserFileJSON.same("1", 1))
    }

    func testWhatIsWrittenAlwaysReadsBackAsTheDocument() throws {
        let inner: [Any] = [1, 2, ["c": "\u{2028}"]]
        let docs: [[String: Any]] = [
            [:],
            ["e": [String: Any](), "l": [Any](), "z": NSNull(), "t": "tab\there"],
            ["deep": ["a": [["b": inner]]]]
        ]
        for original in layouts {
            for doc in docs {
                let text = layoutText(doc, like: original).replacingOccurrences(of: "\u{FEFF}", with: "")
                XCTAssertTrue(UserFileJSON.same(try layoutParse(text), doc), text)
            }
        }
    }
}
