// BackupFiltersTests.swift
// A backup never holds a secret value or the prompt history: the filters replace secret values with
// "<removed by Keel: secret>" by the NAME they sit under, keep everything else, and name what they replaced.
import XCTest
@testable import KeelCore

final class BackupFiltersTests: XCTestCase {
    private let placeholder = "<removed by Keel: secret>"

    private func text(_ filtered: BackupFiltered) -> String {
        filtered.data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    private func json(_ filtered: BackupFiltered) -> [String: Any] {
        guard let data = filtered.data else { return [:] }
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:]
    }

    // MARK: - Names

    func testSecretNames() {
        for name in ["OPENAI_API_KEY", "GH_TOKEN", "Authorization", "ANTHROPIC_BASE_URL", "AWS_REGION", "PGPASSWORD",
                     "client_secret", "x-api-key", "GOOGLE_APPLICATION_CREDENTIALS"] {
            XCTAssertTrue(BackupFilters.isSecretName(name), name)
        }
        for name in ["PATH", "EDITOR", "model", "DEBUG", "CLAUDE_CODE_MAX_OUTPUT"] {
            XCTAssertFalse(BackupFilters.isSecretName(name), name)
        }
    }

    // MARK: - settings.json and hooks.json

    func testSettingsEnvSecretsAreReplacedAndTheHelperCommandStays() {
        let input = """
        {"env": {"ANTHROPIC_API_KEY": "sk-ant-live-123", "DEBUG": "1"}, "apiKeyHelper": "~/bin/get-key.sh",
         "model": "opus", "mcpServers": {"gh": {"command": "gh-mcp", "env": {"GITHUB_TOKEN": "ghp_live"},
         "headers": {"X-Trace": "abc"}}}}
        """
        let filtered = BackupFilters.apply(.jsonSecrets, to: Data(input.utf8))
        let out = text(filtered)
        XCTAssertFalse(out.contains("sk-ant-live-123"))
        XCTAssertFalse(out.contains("ghp_live"))
        XCTAssertFalse(out.contains("\"abc\""), "every header value goes")
        let doc = json(filtered)
        let env = doc["env"] as? [String: Any]
        XCTAssertEqual(env?["ANTHROPIC_API_KEY"] as? String, placeholder)
        XCTAssertEqual(env?["DEBUG"] as? String, "1")
        XCTAssertEqual(doc["apiKeyHelper"] as? String, "~/bin/get-key.sh", "a command, not a key")
        XCTAssertEqual(doc["model"] as? String, "opus")
        let note = filtered.note ?? ""
        XCTAssertTrue(note.contains("env.ANTHROPIC_API_KEY"), note)
        XCTAssertTrue(note.contains("mcpServers.gh.env.GITHUB_TOKEN"), note)
        XCTAssertFalse(note.contains("sk-ant"), "names only, never a value")
    }

    func testAFileWithoutSecretsIsKeptByteForByte() {
        let input = Data("{ \"model\" : \"opus\",\n  \"hooks\": {} }\n".utf8)
        let filtered = BackupFilters.apply(.jsonSecrets, to: input)
        XCTAssertEqual(filtered.data, input)
        XCTAssertNil(filtered.note)
        XCTAssertEqual(BackupFilters.apply(.none, to: input).data, input)
    }

    func testJSONThatDoesNotParseIsLeftOut() {
        let filtered = BackupFilters.apply(.jsonSecrets, to: Data("{ \"env\": { // a comment\n".utf8))
        XCTAssertNil(filtered.data)
        XCTAssertNotNil(filtered.note)
    }

    // MARK: - .claude.json

    func testClaudeStateLosesThePromptHistoryAndSecrets() {
        let input = """
        {"oauthAccount": {"emailAddress": "me@example.com"}, "primaryApiKey": "sk-ant-key",
         "numStartups": 4,
         "projects": {"/code/app": {"history": [{"display": "my secret prompt"}], "allowedTools": ["Bash"],
                                    "mcpServers": {"db": {"command": "pg", "env": {"PGPASSWORD": "hunter2"}}}}},
         "mcpServers": {"x": {"command": "x", "env": {"PATH": "/bin"}}}}
        """
        let filtered = BackupFilters.apply(.claudeState, to: Data(input.utf8))
        let out = text(filtered)
        XCTAssertFalse(out.contains("my secret prompt"))
        XCTAssertFalse(out.contains("sk-ant-key"))
        XCTAssertFalse(out.contains("hunter2"))
        let doc = json(filtered)
        let project = (doc["projects"] as? [String: Any])?["/code/app"] as? [String: Any]
        XCTAssertNil(project?["history"])
        XCTAssertEqual(project?["allowedTools"] as? [String], ["Bash"])
        XCTAssertEqual(doc["primaryApiKey"] as? String, placeholder)
        XCTAssertEqual(doc["numStartups"] as? Int, 4)
        XCTAssertNotNil(doc["oauthAccount"], "the account details are not a sign-in and stay")
        let env = ((doc["mcpServers"] as? [String: Any])?["x"] as? [String: Any])?["env"] as? [String: Any]
        XCTAssertEqual(env?["PATH"] as? String, "/bin")
        XCTAssertTrue((filtered.note ?? "").contains("prompt history of 1 project"))
    }

    // MARK: - config.toml

    func testCodexConfigReplacesSecretValuesAndKeepsEveryOtherLine() {
        let input = """
        model = "o3"
        # my notes
        [model_providers.azure]
        experimental_bearer_token = "abc123"
        name = "Azure"
        """
        let filtered = BackupFilters.apply(.codexConfig, to: Data(input.utf8))
        XCTAssertEqual(text(filtered), """
        model = "o3"
        # my notes
        [model_providers.azure]
        experimental_bearer_token = "\(placeholder)"
        name = "Azure"
        """)
        XCTAssertEqual(filtered.note, "Secret values replaced with \"\(placeholder)\": model_providers.azure.experimental_bearer_token.")
    }

    func testCodexConfigMcpServerTablesInlineTablesAndComments() {
        let input = """
        [mcp_servers.github]
        command = "gh-mcp"
        env = { GITHUB_TOKEN = "ghp_inline", DEBUG = "1" }

        [mcp_servers.db.env]
        PGPASSWORD = 'hunter2'
        # OPENAI_API_KEY = "sk-commented"
        api_keys = [
          "k1",
        ]
        after = 1
        """
        let filtered = BackupFilters.apply(.codexConfig, to: Data(input.utf8))
        let out = text(filtered)
        for secret in ["ghp_inline", "hunter2", "sk-commented", "k1"] {
            XCTAssertFalse(out.contains(secret), secret)
        }
        XCTAssertTrue(out.contains("command = \"gh-mcp\""))
        XCTAssertTrue(out.contains("DEBUG = \"1\""))
        XCTAssertTrue(out.contains("GITHUB_TOKEN = \"\(placeholder)\""))
        XCTAssertTrue(out.contains("after = 1"))
        let note = filtered.note ?? ""
        XCTAssertTrue(note.contains("mcp_servers.github.env.GITHUB_TOKEN"), note)
        XCTAssertTrue(note.contains("mcp_servers.db.env.PGPASSWORD"), note)
    }

    func testCodexConfigHeaderValuesAllGoWhateverTheirName() {
        let input = """
        [mcp_servers.figma]
        url = "https://mcp.example.com"
        http_headers = { "X-Session" = "sess-inline", Accept = "json" }

        [mcp_servers.docs.http_headers]
        Cookie = "sid=cookie-table"
        """
        let filtered = BackupFilters.apply(.codexConfig, to: Data(input.utf8))
        let out = text(filtered)
        for secret in ["sess-inline", "cookie-table", "\"json\""] {
            XCTAssertFalse(out.contains(secret), secret)
        }
        XCTAssertTrue(out.contains("url = \"https://mcp.example.com\""))
        let note = filtered.note ?? ""
        XCTAssertTrue(note.contains("mcp_servers.figma.http_headers.X-Session"), note)
        XCTAssertTrue(note.contains("mcp_servers.docs.http_headers.Cookie"), note)
    }

    func testCodexConfigWithoutSecretsIsKeptAndOneKeelCannotFollowIsLeftOut() {
        let plain = Data("model = \"o3\"\ninstructions = \"\"\"\nBe brief.\n\"\"\"\n".utf8)
        let kept = BackupFilters.apply(.codexConfig, to: plain)
        XCTAssertEqual(kept.data, plain)
        XCTAssertNil(kept.note)

        let open = BackupFilters.apply(.codexConfig, to: Data("instructions = \"\"\"\nnever closed\n".utf8))
        XCTAssertNil(open.data)
        XCTAssertNotNil(open.note)
    }
}
