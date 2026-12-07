// LibraryTests.swift
// Unit tests for the Library feature's readers: frontmatter, the TOML subset, MCP config files,
// command masking, path rewriting and the saved-inventory models.
// The other Library tests: LibraryHashTests (hasher), LibraryLockfileTests, LibrarySecurityTests,
// LibraryRulesTests (suggestions and instruction files) and LibraryScannerTests (a fake home folder).
import XCTest
@testable import KeelCore

// MARK: - Frontmatter

final class LibraryFrontmatterTests: XCTestCase {
    private func lines(_ parts: [String]) -> String {
        parts.joined(separator: "\n")
    }

    func testPlainValues() {
        let text = lines(["---", "name: pdf", "description: Use when working with PDF files", "---", "# Body"])
        let fm = Frontmatter.parse(text)
        XCTAssertTrue(fm.hasBlock)
        XCTAssertEqual(fm.name, "pdf")
        XCTAssertEqual(fm.description, "Use when working with PDF files")
        XCTAssertTrue(fm.allowedTools.isEmpty)
    }

    func testQuotedValues() {
        let text = lines(["---",
                          "name: \"pdf tools\"",
                          "description: 'Use it when it''s a PDF'",
                          "---"])
        let fm = Frontmatter.parse(text)
        XCTAssertEqual(fm.name, "pdf tools")
        XCTAssertEqual(fm.description, "Use it when it's a PDF")
    }

    func testEscapesInDoubleQuotes() {
        let text = lines(["---", "description: \"say \\\"hi\\\" now\"", "---"])
        XCTAssertEqual(Frontmatter.parse(text).description, "say \"hi\" now")
    }

    func testPlainValueEndsAtComment() {
        let text = lines(["---", "name: pdf # the short name", "---"])
        XCTAssertEqual(Frontmatter.parse(text).name, "pdf")
    }

    func testMultilineLiteralBlock() {
        let text = lines(["---",
                          "name: review",
                          "description: |",
                          "  First line",
                          "  second line",
                          "allowed-tools: Read, Grep",
                          "---"])
        let fm = Frontmatter.parse(text)
        XCTAssertEqual(fm.name, "review")
        XCTAssertEqual(fm.description, "First line\nsecond line")
        XCTAssertEqual(fm.allowedTools, ["Read", "Grep"])
        // Line 1 is the opening ---, so the key sits on line 6.
        XCTAssertEqual(fm.allowedToolsLine, 6)
    }

    func testFoldedBlockJoinsLines() {
        let text = lines(["---", "description: >", "  one", "  two", "---"])
        XCTAssertEqual(Frontmatter.parse(text).description, "one two")
    }

    func testPlainValueContinuesOnIndentedLines() {
        let text = lines(["---", "description: This is long", "  and goes on", "name: x", "---"])
        let fm = Frontmatter.parse(text)
        XCTAssertEqual(fm.description, "This is long and goes on")
        XCTAssertEqual(fm.name, "x")
    }

    func testMissingBlockGivesEmptyResult() {
        let fm = Frontmatter.parse("# Just a heading\nno block here\n")
        XCTAssertFalse(fm.hasBlock)
        XCTAssertNil(fm.name)
        XCTAssertNil(fm.description)
        XCTAssertEqual(fm, SkillFrontmatter.empty)
    }

    func testUnclosedBlockIsIgnored() {
        let fm = Frontmatter.parse("---\nname: x\nno closing line\n")
        XCTAssertFalse(fm.hasBlock)
        XCTAssertNil(fm.name)
    }

    func testByteOrderMarkAndWindowsLineEndings() {
        let fm = Frontmatter.parse("\u{FEFF}---\r\nname: x\r\ndescription: y\r\n---\r\n")
        XCTAssertTrue(fm.hasBlock)
        XCTAssertEqual(fm.name, "x")
        XCTAssertEqual(fm.description, "y")
    }

    func testAllowedToolsForms() {
        XCTAssertEqual(Frontmatter.splitTools("Read, Grep, Bash(git:*)"), ["Read", "Grep", "Bash(git:*)"])
        XCTAssertEqual(Frontmatter.splitTools("[Read, \"Bash(git log:*)\"]"), ["Read", "Bash(git log:*)"])
        XCTAssertEqual(Frontmatter.splitTools("Read Grep"), ["Read", "Grep"])
        XCTAssertEqual(Frontmatter.splitTools(""), [])
    }

    func testAllowedToolsAsYamlList() {
        let text = lines(["---", "allowed-tools:", "  - Read", "  - Bash", "---"])
        XCTAssertEqual(Frontmatter.parse(text).allowedTools, ["Read", "Bash"])
    }

    func testEmptyValuesBecomeNil() {
        let fm = Frontmatter.parse(lines(["---", "name:", "description: ''", "---"]))
        XCTAssertTrue(fm.hasBlock)
        XCTAssertNil(fm.name)
        XCTAssertNil(fm.description)
    }
}

// MARK: - TomlLite

final class LibraryTomlTests: XCTestCase {
    func testTablesAndStrings() {
        let doc = TomlLite.parse("""
        model = "gpt-5"

        [mcp_servers.github]
        command = "npx"
        args = ["-y", "@modelcontextprotocol/server-github"]
        """)
        XCTAssertEqual(doc.table([])?["model"], TomlValue.string("gpt-5"))
        let table = doc.table(["mcp_servers", "github"])
        XCTAssertEqual(table?["command"], TomlValue.string("npx"))
        XCTAssertEqual(table?["args"], TomlValue.array(["-y", "@modelcontextprotocol/server-github"]))
        XCTAssertEqual(doc.childNames(of: ["mcp_servers"]), ["github"])
    }

    func testInlineTableAndSeparateEnvTable() {
        let doc = TomlLite.parse("""
        [mcp_servers.a]
        command = "a"
        env = { TOKEN_A = "secret-aaa", OTHER = 'secret-bbb' }

        [mcp_servers.b]
        command = "b"

        [mcp_servers.b.env]
        TOKEN_B = "secret-ccc"
        """)
        XCTAssertEqual(doc.childNames(of: ["mcp_servers"]), ["a", "b"])
        let servers = McpConfigParser.servers(inToml: doc)
        XCTAssertEqual(servers.count, 2)
        XCTAssertEqual(servers[0].name, "a")
        XCTAssertEqual(servers[0].envKeys, ["OTHER", "TOKEN_A"])
        XCTAssertEqual(servers[1].name, "b")
        XCTAssertEqual(servers[1].envKeys, ["TOKEN_B"])
        // The values are not part of the result at all.
        XCTAssertFalse(String(describing: servers).contains("secret-"))
    }

    func testMultilineArrayCommentsAndQuotedNames() {
        let doc = TomlLite.parse("""
        # a comment
        [mcp_servers."my server"]   # trailing comment
        command = "node"            # another
        args = [
          "one",   # first
          "two",
        ]
        """)
        let table = doc.table(["mcp_servers", "my server"])
        XCTAssertEqual(table?["command"], TomlValue.string("node"))
        XCTAssertEqual(table?["args"], TomlValue.array(["one", "two"]))
    }

    func testEscapesLiteralAndMultilineStrings() {
        let doc = TomlLite.parse("""
        a = "tab\\there \\"quoted\\" \\u00e9"
        b = 'C:\\path\\no\\escapes'
        c = \"\"\"
        line one
        line two\"\"\"
        """)
        let top = doc.table([])
        XCTAssertEqual(top?["a"], TomlValue.string("tab\there \"quoted\" \u{00E9}"))
        XCTAssertEqual(top?["b"], TomlValue.string("C:\\path\\no\\escapes"))
        XCTAssertEqual(top?["c"], TomlValue.string("line one\nline two"))
    }

    func testUnsupportedPartsAreIgnored() {
        let doc = TomlLite.parse("""
        count = 3
        enabled = true
        when = 2026-10-20T09:30:00Z
        [[profiles]]
        name = "ignored"
        [mcp_servers.x]
        command = "x"
        timeout = 30
        """)
        XCTAssertNil(doc.table([])?["count"])
        XCTAssertNil(doc.table(["profiles"]))
        XCTAssertEqual(doc.table(["mcp_servers", "x"])?["command"], TomlValue.string("x"))
        XCTAssertNil(doc.table(["mcp_servers", "x"])?["timeout"])
    }

    func testDottedKeysLandInTheTablesTheyName() {
        let doc = TomlLite.parse("""
        mcp_servers.github.command = "npx"
        mcp_servers.github.args = ["-y", "x"]

        [mcp_servers]
        docs.command = "docs"
        docs.env.DOCS_KEY = "secret-1"

        [mcp_servers.b]
        command = "b"
        env.TOKEN = "secret-2"
        """)
        XCTAssertEqual(doc.childNames(of: ["mcp_servers"]), ["b", "docs", "github"])
        XCTAssertEqual(doc.table(["mcp_servers", "github"])?["command"], TomlValue.string("npx"))
        XCTAssertEqual(doc.table(["mcp_servers", "github"])?["args"], TomlValue.array(["-y", "x"]))
        XCTAssertEqual(doc.table(["mcp_servers", "docs"])?["command"], TomlValue.string("docs"))
        let servers = McpConfigParser.servers(inToml: doc)
        XCTAssertEqual(servers.map { $0.name }, ["b", "docs", "github"])
        XCTAssertEqual(servers[0].envKeys, ["TOKEN"])
        XCTAssertEqual(servers[1].envKeys, ["DOCS_KEY"])
        XCTAssertEqual(servers[2].command, "npx")
        XCTAssertFalse(String(describing: servers).contains("secret-"))
    }

    func testDottedKeysInsideAnInlineTable() {
        let doc = TomlLite.parse("t = { a.b = \"x\", c = \"y\" }")
        XCTAssertEqual(doc.table([])?["t"],
                       TomlValue.table(["a": TomlValue.table(["b": TomlValue.string("x")]), "c": TomlValue.string("y")]))
    }

    func testAnUnterminatedInlineTableDoesNotSwallowTheNextTable() {
        let doc = TomlLite.parse("""
        [mcp_servers.a]
        command = "a"
        env = { TOKEN = "x"

        [mcp_servers.b]
        command = "b"
        """)
        XCTAssertEqual(doc.childNames(of: ["mcp_servers"]), ["a", "b"])
        XCTAssertEqual(doc.table(["mcp_servers", "b"])?["command"], TomlValue.string("b"))
        XCTAssertEqual(doc.table(["mcp_servers", "a"])?["command"], TomlValue.string("a"))
    }

    func testCodexKeepsOnlyTheNamesOfVariablesItReads() {
        let doc = TomlLite.parse("""
        [mcp_servers.api]
        url = "https://api.dev/mcp"
        bearer_token_env_var = "API_TOKEN"
        env_vars = ["HOME_DIR", "OTHER_DIR"]
        env_http_headers = { X_KEY = "KEY_ENV", X_OTHER = "OTHER_ENV" }
        http_headers = { X_STATIC = "static-secret-value" }
        env = { PLAIN = "plain-secret" }

        [mcp_servers.tbl]
        url = "https://t.dev/mcp"

        [mcp_servers.tbl.env_http_headers]
        X_KEY = "TABLE_ENV"
        """)
        let servers = McpConfigParser.servers(inToml: doc)
        XCTAssertEqual(servers.map { $0.name }, ["api", "tbl"])
        XCTAssertEqual(servers[0].url, "https://api.dev/mcp")
        XCTAssertEqual(servers[0].envKeys, ["API_TOKEN", "HOME_DIR", "KEY_ENV", "OTHER_DIR", "OTHER_ENV", "PLAIN"])
        XCTAssertEqual(servers[1].envKeys, ["TABLE_ENV"])
        let everything = String(describing: servers)
        XCTAssertFalse(everything.contains("static-secret-value"))
        XCTAssertFalse(everything.contains("plain-secret"))
    }

    func testBrokenInputNeverCrashesOrHangs() {
        let samples = ["", "[", "[[", "[a", "a =", "a = [", "a = {", "a = \"unterminated", "= = =", "[a.]",
                       "\u{0}\u{1}", "a = \"\"\"never closed", "[x]\nk = { a = ", "'", "\"", "a.b.c = 1"]
        for sample in samples {
            _ = TomlLite.parse(sample)
        }
    }
}

// MARK: - MCP config files

final class LibraryMcpConfigTests: XCTestCase {
    private let claudeJSON = """
    {
      "numStartups": 5,
      "history": "private prompt text",
      "projects": {
        "/Users/me/code/app": {
          "history": [{"display": "a secret prompt"}],
          "mcpServers": {"local": {"command": "node", "args": ["server.js"], "env": {"TOKEN": "abc123"}}}
        },
        "/Users/me/other": {"history": []}
      },
      "mcpServers": {
        "github": {"command": "npx", "args": ["-y", "@x/github@1.2.3"],
                   "env": {"GITHUB_TOKEN": "ghp_secretvalue", "A_KEY": "v"}},
        "remote": {"type": "http", "url": "https://x.dev/mcp?key=abc"}
      }
    }
    """

    func testClaudeJSONKeepsOnlyMcpServers() {
        guard let servers = McpConfigParser.claudeJSONServers(Data(claudeJSON.utf8)) else {
            XCTFail("expected servers")
            return
        }
        XCTAssertEqual(servers.map { $0.name }, ["github", "remote", "local"])
        XCTAssertEqual(servers[0].scope, McpScope.user)
        XCTAssertEqual(servers[0].command, "npx")
        XCTAssertEqual(servers[0].args, ["-y", "@x/github@1.2.3"])
        XCTAssertEqual(servers[1].transport, "http")
        XCTAssertEqual(servers[2].scope, McpScope.project("/Users/me/code/app"))
    }

    func testEnvValuesAreDropped() {
        guard let servers = McpConfigParser.claudeJSONServers(Data(claudeJSON.utf8)) else {
            XCTFail("expected servers")
            return
        }
        XCTAssertEqual(servers[0].envKeys, ["A_KEY", "GITHUB_TOKEN"])
        let everything = String(describing: servers)
        XCTAssertFalse(everything.contains("ghp_secretvalue"))
        XCTAssertFalse(everything.contains("abc123"))
        // Nothing else from the file is carried along.
        XCTAssertFalse(everything.contains("private prompt text"))
        XCTAssertFalse(everything.contains("a secret prompt"))
    }

    func testInvalidFilesGiveNil() {
        XCTAssertNil(McpConfigParser.claudeJSONServers(Data("not json at all".utf8)))
        XCTAssertNil(McpConfigParser.claudeJSONServers(Data("[1, 2, 3]".utf8)))
        XCTAssertNil(McpConfigParser.claudeJSONServers(Data()))
        XCTAssertNil(McpConfigParser.servers(inJSON: Data("{broken".utf8)))
    }

    func testFileWithoutServersGivesEmptyList() {
        XCTAssertEqual(McpConfigParser.claudeJSONServers(Data("{\"numStartups\": 1}".utf8))?.count, 0)
        XCTAssertEqual(McpConfigParser.servers(inJSON: Data("{\"theme\": \"dark\"}".utf8))?.count, 0)
    }

    func testSizeCapIs64Megabytes() {
        XCTAssertEqual(McpConfigParser.maxFileBytes, 64 * 1024 * 1024)
    }

    func testMcpJsonAndBareMap() {
        let wrapped = Data("{\"mcpServers\": {\"a\": {\"command\": \"x\"}}}".utf8)
        XCTAssertEqual(McpConfigParser.servers(inJSON: wrapped)?.map { $0.name }, ["a"])

        let bare = Data("{\"b\": {\"command\": \"y\"}, \"note\": {\"text\": \"not a server\"}, \"c\": 5}".utf8)
        XCTAssertEqual(McpConfigParser.servers(inJSON: bare)?.count, 0)
        XCTAssertEqual(McpConfigParser.servers(inJSON: bare, allowBareMap: true)?.map { $0.name }, ["b"])
    }
}

extension LibraryMcpConfigTests {
    func testGeminiHttpUrlAndOtherAddressKeys() {
        let json = """
        {"mcpServers": {
          "g": {"httpUrl": "https://h.dev/mcp"},
          "s": {"url": "https://s.dev/sse"},
          "w": {"serverUrl": "https://w.dev/x"},
          "t": {"type": "sse", "httpUrl": "https://t.dev/y"}
        }}
        """
        let servers = McpConfigParser.servers(inJSON: Data(json.utf8)) ?? []
        XCTAssertEqual(servers.map { $0.name }, ["g", "s", "t", "w"])
        XCTAssertEqual(servers[0].url, "https://h.dev/mcp")
        XCTAssertEqual(servers[0].transport, "http")
        XCTAssertEqual(servers[1].url, "https://s.dev/sse")
        XCTAssertNil(servers[1].transport)
        // An explicit type wins over the guess from the key name.
        XCTAssertEqual(servers[2].transport, "sse")
        XCTAssertEqual(servers[3].url, "https://w.dev/x")
        // A bare map of servers recognises httpUrl as well.
        let bare = Data("{\"g\": {\"httpUrl\": \"https://h.dev/mcp\"}}".utf8)
        XCTAssertEqual(McpConfigParser.servers(inJSON: bare, allowBareMap: true)?.map { $0.name }, ["g"])
    }

    func testServersInAParsedObject() {
        let wrapped: [String: Any] = ["mcpServers": ["a": ["command": "x"]]]
        XCTAssertEqual(McpConfigParser.servers(inObject: wrapped).map { $0.name }, ["a"])
        let bare: [String: Any] = ["b": ["command": "y"], "note": ["text": "no"]]
        XCTAssertEqual(McpConfigParser.servers(inObject: bare).map { $0.name }, ["b"])
    }

    func testFullParseFallbackIsOnlyForSmallFiles() {
        // The slicer gives up on a missing colon. A small file then gets the ordinary full parse (which
        // fails for this broken text: nil); a file over 2 MB is never parsed whole: nil (unreadable) too.
        XCTAssertEqual(McpConfigParser.fullParseMaxBytes, 2 * 1024 * 1024)
        let small = Data(#"{"a" 1, "mcpServers": {"x": {"command": "c"}}}"#.utf8)
        XCTAssertNil(ClaudeJSONSlicer.slices(in: small))
        XCTAssertNil(McpConfigParser.claudeJSONServers(small))
        let padding = String(repeating: "x", count: McpConfigParser.fullParseMaxBytes)
        let big = Data(("{\"a\" 1, \"mcpServers\": {\"x\": {\"command\": \"c\"}}, \"pad\": \"" + padding + "\"}").utf8)
        XCTAssertGreaterThan(big.count, McpConfigParser.fullParseMaxBytes)
        XCTAssertNil(ClaudeJSONSlicer.slices(in: big))
        XCTAssertNil(McpConfigParser.claudeJSONServers(big))
    }

    func testSlicerAndFullParseAgree() {
        let data = Data(claudeJSON.utf8)
        let sliced = McpConfigParser.claudeJSONServers(data)
        let full = McpConfigParser.fullParseServers(data)
        XCTAssertNotNil(sliced)
        XCTAssertEqual(sliced, full)
    }
}

// MARK: - The byte-level reader of ~/.claude.json

final class LibrarySlicerTests: XCTestCase {
    private func servers(_ json: String) -> [RawMcpServer]? {
        McpConfigParser.claudeJSONServers(Data(json.utf8))
    }

    func testBracesAndQuotesInsideStringsDoNotConfuseIt() {
        let json = #"""
        {"history": "he said \"{\" then \\ and { [ ", "other": ["}", "]"], "mcpServers": {"a": {"command": "x"}}}
        """#
        XCTAssertEqual(servers(json)?.map { $0.name }, ["a"])
        let slices = ClaudeJSONSlicer.slices(in: Data(json.utf8))
        XCTAssertEqual(slices?.count, 1)
        XCTAssertEqual(slices?.first?.scope, McpScope.user)
    }

    func testTheWordMcpServersInsideHistoryTextIsNotAKey() {
        let json = #"""
        {"history": "mcpServers and \"mcpServers\": {\"fake\": {}}", "mcpServers": {"real": {"command": "y"}}}
        """#
        XCTAssertEqual(servers(json)?.map { $0.name }, ["real"])
    }

    func testProjectsAreSortedAndNestedLookalikesAreIgnored() {
        let json = #"""
        {"projects": {
           "/p/b": {"mcpServers": {"b1": {"command": "x"}}},
           "/p/a": {"history": [{"mcpServers": {"fake": {"command": "z"}}}], "mcpServers": {"a1": {"command": "y"}}},
           "/p/c": null,
           "/p/d": {"history": []}
         },
         "mcpServers": {"u1": {"command": "u"}}}
        """#
        let found = servers(json) ?? []
        XCTAssertEqual(found.map { $0.name }, ["u1", "a1", "b1"])
        XCTAssertEqual(found[1].scope, McpScope.project("/p/a"))
        XCTAssertEqual(found[2].scope, McpScope.project("/p/b"))
    }

    func testUnicodePathsAndEscapedKeys() {
        let json = #"""
        {"projects": {"/Users/me/café": {"mcpServers": {"a": {"command": "x"}}},
                      "/Users/me/项目": {"mcpServers": {"b": {"command": "y"}}}}}
        """#
        let found = servers(json) ?? []
        XCTAssertEqual(found.count, 2)
        let scopes = Set(found.map { String(describing: $0.scope) })
        XCTAssertTrue(scopes.contains(String(describing: McpScope.project("/Users/me/café"))))
        XCTAssertTrue(scopes.contains(String(describing: McpScope.project("/Users/me/项目"))))
    }

    func testEmptyAndTrivialFiles() {
        XCTAssertNil(ClaudeJSONSlicer.slices(in: Data()))
        XCTAssertEqual(ClaudeJSONSlicer.slices(in: Data("{}".utf8))?.count, 0)
        XCTAssertEqual(ClaudeJSONSlicer.slices(in: Data("  {  }  ".utf8))?.count, 0)
        XCTAssertFalse(ClaudeJSONSlicer.looksLikeCompleteObject(Data()))
        XCTAssertFalse(ClaudeJSONSlicer.looksLikeCompleteObject(Data("   ".utf8)))
        XCTAssertTrue(ClaudeJSONSlicer.looksLikeCompleteObject(Data(" {\"a\": 1}\n".utf8)))
        XCTAssertNil(servers(""))
        XCTAssertEqual(servers("{}")?.count, 0)
    }

    func testAFileCutInHalfIsNotTrusted() {
        let whole = #"{"history": "x", "mcpServers": {"a": {"command": "x"}}}"#
        XCTAssertEqual(servers(whole)?.count, 1)
        // Every cut of the file is refused, even the ones that still start with { and end with }.
        for length in 1..<whole.utf8.count {
            let cut = String(decoding: Array(whole.utf8.prefix(length)), as: UTF8.self)
            XCTAssertNil(servers(cut), "a file cut at \(length) bytes should not be read: \(cut)")
        }
        XCTAssertFalse(ClaudeJSONSlicer.looksLikeCompleteObject(Data("{\"mcpServers\": {\"a\": {\"comm".utf8)))
        XCTAssertNil(ClaudeJSONSlicer.slices(in: Data("{\"mcpServers\": {\"a\": {\"comm".utf8)))
    }

    func testOnlyMcpServersLeaveTheReader() {
        let json = #"""
        {"history": "private prompt text", "cache": {"a": [1, 2, {"b": "secret value"}]},
         "mcpServers": {"a": {"command": "x"}}}
        """#
        let slices = ClaudeJSONSlicer.slices(in: Data(json.utf8)) ?? []
        let text = slices.map { String(decoding: $0.data, as: UTF8.self) }.joined()
        XCTAssertFalse(text.contains("private prompt text"))
        XCTAssertFalse(text.contains("secret value"))
        XCTAssertTrue(text.contains("\"command\""))
    }
}

// MARK: - Comments in JSON

final class LibraryJSONCommentsTests: XCTestCase {
    func testLineAndBlockCommentsAreRemoved() throws {
        let text = """
        // settings
        {
          /* servers
             go here */
          "mcpServers": {"a": {"url": "https://x.dev//path"}}, // trailing
          "note": "a // not a comment and /* neither */"
        }
        """
        let stripped = JSONComments.strip(Data(text.utf8))
        let object = try JSONSerialization.jsonObject(with: stripped, options: []) as? [String: Any]
        XCTAssertNotNil(object)
        let servers = object?["mcpServers"] as? [String: Any]
        XCTAssertEqual((servers?["a"] as? [String: Any])?["url"] as? String, "https://x.dev//path")
        XCTAssertEqual(object?["note"] as? String, "a // not a comment and /* neither */")
    }

    func testLineBreaksAreKeptAndAnUnclosedCommentEnds() {
        let text = "a\n/* one\ntwo */\nb\n/* never closed\nc"
        let stripped = String(decoding: JSONComments.strip(Data(text.utf8)), as: UTF8.self)
        XCTAssertEqual(stripped.filter { $0 == "\n" }.count, text.filter { $0 == "\n" }.count)
        XCTAssertFalse(stripped.contains("never closed"))
        XCTAssertEqual(JSONComments.strip(Data()).count, 0)
    }

    func testEscapedQuoteDoesNotEndTheString() throws {
        let text = #"{"a": "x \" // still inside", "b": 1} // end"#
        let stripped = JSONComments.strip(Data(text.utf8))
        let object = try JSONSerialization.jsonObject(with: stripped, options: []) as? [String: Any]
        XCTAssertEqual(object?["a"] as? String, "x \" // still inside")
        XCTAssertEqual(object?["b"] as? Int, 1)
    }
}

// MARK: - Masking of commands

final class LibraryRedactionTests: XCTestCase {
    func testSecretFlagsAreMasked() {
        let text = LibraryRedaction.mcpCommand(command: "node", args: ["server.js", "--token", "abc123456789"], url: nil)
        XCTAssertEqual(text, "node server.js --token •••")
    }

    func testQueryStringsAreRemovedFromUrls() {
        XCTAssertEqual(LibraryRedaction.mcpCommand(command: nil, args: [], url: "https://x.dev/mcp?key=abc&b=1"),
                       "https://x.dev/mcp")
        XCTAssertEqual(LibraryRedaction.stripQueries("see https://a.dev/p?q=1 and https://b.dev/"),
                       "see https://a.dev/p and https://b.dev/")
    }

    func testUserInfoInUrlsIsMasked() {
        let text = LibraryRedaction.mcpCommand(command: nil, args: [], url: "https://user:pw@host.dev/mcp")
        XCTAssertEqual(text, "https://•••@host.dev/mcp")
    }

    func testTokenShapesAreMaskedWhereverTheyAppear() {
        let masked = LibraryRedaction.maskTokens("run --flag sk-abcdefghijklmnop1234 and ghp_abcdefghijklmnopqrst")
        XCTAssertFalse(masked.contains("sk-abcdefghijklmnop1234"))
        XCTAssertFalse(masked.contains("ghp_abcdefghijklmnopqrst"))
        XCTAssertTrue(masked.contains("•••"))
        XCTAssertEqual(LibraryRedaction.maskTokens("Authorization: Bearer abcdefghijkl"), "Authorization: Bearer •••")
    }

    func testHookCommandsAreMasked() {
        let text = LibraryRedaction.hookCommand("/usr/local/bin/audit.sh --api-key hunter2hunter2")
        XCTAssertEqual(text, "/usr/local/bin/audit.sh --api-key •••")
        XCTAssertEqual(LibraryRedaction.hookCommand("   "), "")
    }

    func testHeaderValuesAreMasked() {
        let flagged = LibraryRedaction.mcpCommand(command: "srv", args: ["--header", "X-API-Key:abcd1234secret"], url: nil)
        XCTAssertTrue(flagged.contains("X-API-Key:"))
        XCTAssertFalse(flagged.contains("abcd1234secret"))

        let curl = LibraryRedaction.hookCommand("curl -H \"X-Api-Key: sk_live_abcdefghijkl\" https://x.dev/api")
        XCTAssertFalse(curl.contains("sk_live_"))
        XCTAssertTrue(curl.contains("X-Api-Key:"))
        XCTAssertTrue(curl.contains("https://x.dev/api"))

        let equals = LibraryRedaction.hookCommand("tool --header=X-Token:abcdef123456 --verbose")
        XCTAssertFalse(equals.contains("abcdef123456"))
        XCTAssertTrue(equals.contains("--verbose"))
    }

    func testNameValueArgumentsWithASecretNameAreMasked() {
        let text = LibraryRedaction.mcpCommand(command: "srv", args: ["session:abcdef", "auth:xyz789"], url: nil)
        XCTAssertFalse(text.contains("abcdef"))
        XCTAssertFalse(text.contains("xyz789"))
        XCTAssertTrue(text.contains("session:"))
        // The value in the next argument is masked too.
        let split = LibraryRedaction.mcpCommand(command: "srv", args: ["token:", "abc"], url: nil)
        XCTAssertFalse(split.contains("abc"))
        // Names that say nothing about secrets are left alone.
        XCTAssertEqual(LibraryRedaction.mcpCommand(command: "docker", args: ["run", "image:latest"], url: nil),
                       "docker run image:latest")
        XCTAssertEqual(LibraryRedaction.mcpCommand(command: "npx", args: ["-y", "@scope/pkg@1.2.3"], url: nil),
                       "npx -y @scope/pkg@1.2.3")
    }

    func testMoreTokenShapesAreMasked() {
        XCTAssertEqual(LibraryRedaction.maskTokens("AIzaSyA1234567890abcdefghijklmnopqrstuv"), "•••")
        for secret in ["sk_live_abcdefghijklmnop", "rk_test_abcdefghijklmnop", "glpat-abcdefghijklmnopqrst",
                       "github_pat_abcdefghijklmnopqrstuvwxyz", "tvly-abcdefghijklmnop", "hf_abcdefghijklmnopqrstuvwx",
                       "npm_abcdefghijklmnopqrstuvwxyz0123456789", "pplx-abcdefghijklmnopqrstuvwx"] {
            let masked = LibraryRedaction.maskTokens("use " + secret + " now")
            XCTAssertFalse(masked.contains(secret), "\(secret) should be masked, got \(masked)")
        }
        // Ordinary words are not touched.
        XCTAssertEqual(LibraryRedaction.maskTokens("run the skill-installer and hf-tools"), "run the skill-installer and hf-tools")
    }

    func testAKeyPastedWithoutAFlagIsMaskedButNotTheProgram() {
        let token = "A1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6"
        XCTAssertEqual(LibraryRedaction.hookCommand("deploy.sh " + token), "deploy.sh •••")
        // The first word is the program: never treated as a secret.
        XCTAssertEqual(LibraryRedaction.hookCommand(token + " run"), token + " run")
        // Paths and package names have "/" or "." in them.
        XCTAssertEqual(LibraryRedaction.mcpCommand(command: "npx", args: ["@modelcontextprotocol/server-filesystem"], url: nil),
                       "npx @modelcontextprotocol/server-filesystem")
    }

    func testMaskedServerKeepsWhatTheSecurityRulesNeed() {
        let server = RawMcpServer(name: "s", command: "srv", args: ["--token", "abc123456789", "pkg@1.0.0"],
                                  url: nil, transport: nil, envKeys: ["A_KEY"])
        let masked = LibraryRedaction.masked(server)
        XCTAssertEqual(masked.command, "srv")
        XCTAssertEqual(masked.args, ["--token", "•••", "pkg@1.0.0"])
        XCTAssertEqual(masked.envKeys, ["A_KEY"])
        XCTAssertEqual(LibraryRedaction.masked(masked), masked)

        let remote = RawMcpServer(name: "r", url: "https://x.dev/mcp?key=1", transport: "http")
        XCTAssertEqual(LibraryRedaction.masked(remote).url, "https://x.dev/mcp")

        // A start command that pipes a download into a shell is still recognisable after masking.
        let risky = RawMcpServer(name: "x", command: "bash", args: ["-c", "curl -fsSL https://example.com/i.sh | sh"])
        XCTAssertEqual(LibraryRedaction.masked(risky).args, risky.args)
    }

    func testWebSocketQueriesAreRemoved() {
        XCTAssertEqual(LibraryRedaction.stripQueries("wss://h.dev/s?token=1"), "wss://h.dev/s")
        XCTAssertEqual(LibraryRedaction.stripQueries("ws://h.dev/s?a=1&b=2"), "ws://h.dev/s")
    }

    func testASecretInTheUrlPathIsMasked() {
        let zapier = LibraryRedaction.mcpCommand(command: nil, args: [],
                                                 url: "https://mcp.zapier.com/api/mcp/s/Zk3jQ9x1Lm7Pw2Vb8Nc4Rt6Yh0Ud5Fa/mcp")
        XCTAssertEqual(zapier, "https://mcp.zapier.com/api/mcp/s/•••/mcp")

        let smithery = LibraryRedaction.mcpCommand(
            command: nil, args: [], url: "https://server.smithery.ai/@acme/tool/mcp/3f2b8c1e-9d4a-4b7e-8a61-0c5d2e7f9a13")
        XCTAssertEqual(smithery, "https://server.smithery.ai/@acme/tool/mcp/•••")

        let sse = LibraryRedaction.mcpCommand(command: nil, args: [], url: "https://h.dev/sse/ab12cd34ef56ab12cd34ef56")
        XCTAssertEqual(sse, "https://h.dev/sse/•••")

        let socket = LibraryRedaction.maskArgs(["wss://h.dev/ws/ab12cd34ef56ab12cd34ef56/live"])
        XCTAssertEqual(socket, ["wss://h.dev/ws/•••/live"])
    }

    func testAPathSecretIsGoneFromTheServerThatIsKept() {
        let key = "Zk3jQ9x1Lm7Pw2Vb8Nc4Rt6Yh0Ud5Fa"
        let remote = RawMcpServer(name: "z", url: "https://mcp.zapier.com/api/mcp/s/" + key + "/mcp", transport: "http")
        let masked = LibraryRedaction.masked(remote)
        XCTAssertFalse((masked.url ?? "").contains(key))
        XCTAssertEqual(LibraryRedaction.masked(masked), masked)
    }

    func testPlainUrlsAreLeftAlone() {
        for url in ["https://api.example.com/v1/mcp", "https://x.dev/mcp", "https://x.dev/", "https://x.dev",
                    "http://localhost:3000/sse", "https://example.com/uv/install.sh",
                    "https://x.dev/model-context-protocol-server"] {
            XCTAssertEqual(LibraryRedaction.maskUrlPathSecrets(url), url)
            XCTAssertEqual(LibraryRedaction.mcpCommand(command: nil, args: [], url: url), url)
        }
        // Not an address: untouched.
        XCTAssertEqual(LibraryRedaction.maskUrlPathSecrets("@scope/pkg@1.2.3"), "@scope/pkg@1.2.3")
    }

    func testAFragmentIsDroppedFromAUrl() {
        XCTAssertEqual(LibraryRedaction.maskUrlPathSecrets("https://x.dev/mcp#token=abc"), "https://x.dev/mcp")
        XCTAssertEqual(LibraryRedaction.mcpCommand(command: nil, args: [], url: "https://x.dev/mcp#access_token=abc123"),
                       "https://x.dev/mcp")
    }

    func testPathSecretShapes() {
        XCTAssertTrue(LibraryRedaction.looksLikePathSecret("ab12cd34ef56ab12cd34"))             // 20, letters + digits
        XCTAssertTrue(LibraryRedaction.looksLikePathSecret("3f2b8c1e-9d4a-4b7e-8a61-0c5d2e7f9a13"))
        XCTAssertTrue(LibraryRedaction.looksLikePathSecret("AbCdEfGhIjKlMnOpQrStUvWx"))         // 24 mixed case
        XCTAssertFalse(LibraryRedaction.looksLikePathSecret("abcdefghijklmnopqrstuvwxyz"))      // one word of letters
        XCTAssertFalse(LibraryRedaction.looksLikePathSecret("ab12cd34"))                         // short
        XCTAssertFalse(LibraryRedaction.looksLikePathSecret("mcp"))
        XCTAssertFalse(LibraryRedaction.looksLikePathSecret("v1"))
    }

    func testEmptyServerGivesEmptyText() {
        XCTAssertEqual(LibraryRedaction.mcpCommand(command: nil, args: [], url: nil), "")
        XCTAssertEqual(LibraryRedaction.mcpCommand(command: "", args: ["x"], url: nil), "")
    }

    func testVeryLongCommandIsCut() {
        let long = String(repeating: "a", count: 1000)
        let text = LibraryRedaction.mcpCommand(command: "tool", args: [long], url: nil)
        XCTAssertEqual(text.count, LibraryRedaction.maxLength)
        XCTAssertTrue(text.hasSuffix("…"))
    }
}

// MARK: - Paths and text helpers

final class LibraryPathAndTextTests: XCTestCase {
    func testTildifyOnlyWholeHomePaths() {
        let home = "/Users/me"
        XCTAssertEqual(LibraryPathRules.tildify("/Users/me/.claude/skills/pdf", home: home), "~/.claude/skills/pdf")
        XCTAssertEqual(LibraryPathRules.tildify("cp /Users/me/a /Users/me/b", home: home), "cp ~/a ~/b")
        XCTAssertEqual(LibraryPathRules.tildify("/Users/me2/x", home: home), "/Users/me2/x")
        XCTAssertEqual(LibraryPathRules.tildify("/opt/Users/me/x", home: home), "/opt/Users/me/x")
        XCTAssertEqual(LibraryPathRules.tildify("/Users/me", home: home), "~")
        XCTAssertEqual(LibraryPathRules.tildify("/Users/me/x", home: "/Users/me/"), "~/x")
        XCTAssertEqual(LibraryPathRules.tildify("/Users/me/x", home: ""), "/Users/me/x")
    }

    func testExpandAndLastComponent() {
        XCTAssertEqual(LibraryPathRules.expand("~/x/y", home: "/Users/me"), "/Users/me/x/y")
        XCTAssertEqual(LibraryPathRules.expand("~", home: "/Users/me"), "/Users/me")
        XCTAssertEqual(LibraryPathRules.expand("/abs/path", home: "/Users/me"), "/abs/path")
        XCTAssertEqual(LibraryPathRules.expand("~other/x", home: "/Users/me"), "~other/x")
        XCTAssertEqual(LibraryPathRules.lastComponent("~/code/dunder"), "dunder")
        XCTAssertEqual(LibraryPathRules.lastComponent("/"), "/")
    }

    func testProfileKeyIsTheFolderRelativeToHome() {
        XCTAssertEqual(LibraryPathRules.profileKey(dir: "/Users/me/.claude", home: "/Users/me"), ".claude")
        XCTAssertEqual(LibraryPathRules.profileKey(dir: "/Users/me/.claude-work/", home: "/Users/me"), ".claude-work")
        XCTAssertEqual(LibraryPathRules.profileKey(dir: "/Users/me/.config/codex", home: "/Users/me"), ".config/codex")
        // Another Mac with another user name gives the same key.
        XCTAssertEqual(LibraryPathRules.profileKey(dir: "/Users/ann/.claude-work", home: "/Users/ann"), ".claude-work")
        // A folder outside the home folder keeps its whole path.
        XCTAssertEqual(LibraryPathRules.profileKey(dir: "/opt/codex", home: "/Users/me"), "/opt/codex")
    }

    func testShortenCollapsesWhitespaceAndCuts() {
        XCTAssertEqual(LibraryText.shorten("  one\n two\t three  "), "one two three")
        let long = String(repeating: "word ", count: 100)
        let cut = LibraryText.shorten(long)
        XCTAssertEqual(cut.count, 200)
        XCTAssertTrue(cut.hasSuffix("…"))
        XCTAssertEqual(LibraryText.shorten("short"), "short")
    }
}

// MARK: - Saved inventory

final class LibraryModelTests: XCTestCase {
    private func item(_ name: String, hash: String = "sha256:abcdef0123456789") -> LibraryItem {
        LibraryItem(kind: .skill, agent: .claude, profile: "Default", name: name, source: "user",
                    path: "~/.claude/skills/" + name, hash: hash)
    }

    func testIdentityAndShortHash() {
        let one = item("pdf")
        XCTAssertEqual(one.shortHash, "abcdef01")
        XCTAssertEqual(one.id, LibraryIdentity.key(kind: "skill", agent: "claude", profile: "Default",
                                                   source: "user", name: "pdf"))
        var other = one
        other.profileKey = "Work"
        XCTAssertNotEqual(one.id, other.id)
    }

    func testRenamingTheLabelDoesNotChangeTheIdentity() {
        var one = item("pdf")
        one.profileKey = ".claude-work"
        one.profile = "Work"
        var renamed = one
        renamed.profile = "Job"
        XCTAssertEqual(one.id, renamed.id)
        // A lockfile from before profile keys existed identified the item by its label.
        XCTAssertNotEqual(one.legacyId, renamed.legacyId)
        XCTAssertEqual(one.legacyId, LibraryIdentity.key(kind: "skill", agent: "claude", profile: "Work",
                                                          source: "user", name: "pdf"))
    }

    func testAnItemSavedWithoutAProfileKeyUsesItsLabel() throws {
        let json = "{\"kind\":\"skill\",\"agent\":\"claude\",\"profile\":\"Work\",\"name\":\"x\"}"
        let back = try JSONDecoder().decode(LibraryItem.self, from: Data(json.utf8))
        XCTAssertEqual(back.profileKey, "Work")
        XCTAssertEqual(back.id, back.legacyId)
        // And the key is saved when there is one.
        var keyed = back
        keyed.profileKey = ".claude-work"
        let data = try JSONEncoder().encode(keyed)
        XCTAssertEqual(try JSONDecoder().decode(LibraryItem.self, from: data).profileKey, ".claude-work")
    }

    func testItemRoundTrip() throws {
        var original = item("github")
        original.kind = .mcp
        original.envKeys = ["GITHUB_TOKEN"]
        original.command = "npx -y server"
        original.enabled = true
        let data = try JSONEncoder().encode(original)
        let back = try JSONDecoder().decode(LibraryItem.self, from: data)
        XCTAssertEqual(back, original)
    }

    func testItemDecodingIsTolerant() throws {
        let json = "{\"kind\":\"skill\",\"agent\":\"claude\",\"name\":\"x\",\"unknownFutureField\":[1,2]}"
        let back = try JSONDecoder().decode(LibraryItem.self, from: Data(json.utf8))
        XCTAssertEqual(back.name, "x")
        XCTAssertEqual(back.source, "user")
        XCTAssertEqual(back.hash, "")
        XCTAssertFalse(back.approximate)

        let unknownKind = "{\"kind\":\"gadget\",\"agent\":\"claude\",\"name\":\"x\"}"
        XCTAssertThrowsError(try JSONDecoder().decode(LibraryItem.self, from: Data(unknownKind.utf8)))
    }

    func testSnapshotSkipsBrokenElements() throws {
        let json = """
        {"items":[{"bogus":1},{"kind":"skill","agent":"claude","profile":"Default","name":"ok","source":"user","path":"~/x","hash":"sha256:1"}],
         "findings":[7],"suggestions":[{"id":"a","text":"hello","priority":1}],"notes":["n"]}
        """
        let snapshot = try JSONDecoder().decode(LibrarySnapshot.self, from: Data(json.utf8))
        XCTAssertEqual(snapshot.items.map { $0.name }, ["ok"])
        XCTAssertTrue(snapshot.findings.isEmpty)
        XCTAssertEqual(snapshot.suggestions.map { $0.text }, ["hello"])
        XCTAssertEqual(snapshot.notes, ["n"])
        XCTAssertTrue(snapshot.instructions.isEmpty)
    }

    func testKindNounsAndLevelWords() {
        XCTAssertEqual(LibraryKind.skill.noun(1), "skill")
        XCTAssertEqual(LibraryKind.mcp.noun(7), "connected tools")
        XCTAssertEqual(LibraryKind.agent.noun(2), "sub-agents")
        XCTAssertEqual(SecurityLevel.critical.word, "Critical")
        XCTAssertEqual(SecurityLevel.warning.word, "Warning")
        XCTAssertEqual(SecurityLevel.info.word, "Note")
        XCTAssertTrue(SecurityLevel.critical > SecurityLevel.warning)
        XCTAssertTrue(SecurityLevel.warning > SecurityLevel.info)
    }

    func testFindingDisplayLine() {
        let withLine = SecurityFinding(level: .critical, itemId: "i", file: "SKILL.md", line: 12, reason: "Bad")
        XCTAssertEqual(withLine.displayLine, "SKILL.md:12 · Bad")
        let noLine = SecurityFinding(level: .warning, itemId: "i", file: "settings.json", line: 0, reason: "Hook")
        XCTAssertEqual(noLine.displayLine, "settings.json · Hook")
    }
}

// MARK: - Scan caches

final class LibraryScanCacheTests: XCTestCase {
    private func stamp(_ size: UInt64) -> ScanFileStamp {
        ScanFileStamp(size: size, modifiedNs: 1_700_000_000_000_000_000, inode: 42)
    }

    func testClaudeJSONCacheAnswersOnlyForTheSameStamp() {
        let cache = ClaudeJSONCache()
        let servers = [RawMcpServer(name: "a", command: "x")]
        cache.beginScan()
        XCTAssertNil(cache.servers(for: "~/.claude.json", matching: stamp(10)))
        cache.store(servers, for: "~/.claude.json", stamp: stamp(10))
        cache.finishScan()

        cache.beginScan()
        XCTAssertEqual(cache.servers(for: "~/.claude.json", matching: stamp(10)), servers)
        XCTAssertNil(cache.servers(for: "~/.claude.json", matching: stamp(11)))
        // The last good read is still there for the "being written" fallback.
        XCTAssertEqual(cache.lastServers(for: "~/.claude.json"), servers)
        XCTAssertNil(cache.lastServers(for: "~/other.json"))
        cache.finishScan()
        XCTAssertEqual(cache.count, 1)
    }

    func testCachesForgetWhatAScanDidNotVisit() {
        let claude = ClaudeJSONCache()
        claude.store([], for: "~/.claude.json", stamp: stamp(1))
        claude.beginScan()
        claude.finishScan()
        XCTAssertEqual(claude.count, 0)

        let findings = FindingsCache()
        let key = FindingsCache.key(itemId: "i", hash: "sha256:1")
        findings.store([SecurityFinding(level: .info, itemId: "i", file: "f", line: 1, reason: "r")], for: key)
        findings.beginScan()
        XCTAssertEqual(findings.findings(for: key)?.count, 1)
        findings.finishScan()
        XCTAssertEqual(findings.count, 1)
        findings.beginScan()
        findings.finishScan()
        XCTAssertEqual(findings.count, 0)
    }

    func testFindingsKeyChangesWithTheHashAndTheRuleVersion() {
        let a = FindingsCache.key(itemId: "i", hash: "sha256:1")
        XCTAssertNotEqual(a, FindingsCache.key(itemId: "i", hash: "sha256:2"))
        XCTAssertNotEqual(a, FindingsCache.key(itemId: "j", hash: "sha256:1"))
        XCTAssertTrue(a.hasSuffix(String(SecurityScanRules.version)))
    }
}
