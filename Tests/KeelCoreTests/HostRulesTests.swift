// HostRulesTests.swift
// The one host table (Sources/KeelCore/Sessions/HostRules.swift): which app a session runs in, in the order of the
// clues (multiplexer, the first .app in the parent chain, a path marker, the environment's bundle id, TERM_PROGRAM),
// whether it has a terminal or is a chat panel, the labels, the SDK flag, and the places that read the table
// (ReportBuilder, OriginResolver.fromEnv, TerminalLocator.bundleId(forTermProgram:)).
import XCTest
@testable import KeelCore

final class HostRulesTests: XCTestCase {
    private let cursorId = "com.todesktop.230313mzl4w4u92"

    /// A fake agent root. `hasTTY` stands for a terminal device; `sdk` for the stream-json flags.
    private func root(pid: Int32 = 100, ppid: Int32 = 50, path: String = "/Users/me/.local/bin/claude",
                      commandLine: String = "claude", tty: Bool = false, sdk: Bool = false,
                      bundleId: String? = nil, termProgram: String? = nil, cwd: String? = "/Users/me/api") -> ProcInfo {
        ProcInfo(pid: pid, ppid: ppid, startSec: 1, name: "claude", path: path, footprint: 1, cpuPercent: 0,
                 kind: .claudeCode, command: "claude", cwd: cwd, commandLine: commandLine, hasTTY: tty,
                 sdkDriven: sdk, envBundleId: bundleId, envTermProgram: termProgram)
    }

    /// A fake parent process.
    private func parent(_ pid: Int32, _ ppid: Int32, _ name: String, path: String = "/bin/zsh") -> ProcInfo {
        ProcInfo(pid: pid, ppid: ppid, startSec: 1, name: name, path: path, footprint: 1, cpuPercent: 0,
                 kind: .other, command: name)
    }

    private let cursorHelper = "/Applications/Cursor.app/Contents/Frameworks/Cursor Helper (Plugin).app/Contents/MacOS/Cursor Helper (Plugin)"
    private let cursorExtension = "/Users/me/.cursor/extensions/anthropic.claude-code-2.0.1-darwin-arm64/resources/native-binary/claude"

    // MARK: - Order of the clues

    func testMultiplexerInTheChainWinsAndKeepsTheTerminalAroundIt() {
        let chain = [parent(50, 40, "zsh"), parent(40, 1, "tmux")]
        let host = HostRules.resolve(root: root(tty: true, bundleId: "com.apple.Terminal", termProgram: "tmux"),
                                     chain: chain)
        XCTAssertEqual(host?.name, "tmux")
        XCTAssertEqual(host?.kind, .multiplexer)
        XCTAssertEqual(host?.surface, .terminal)
        XCTAssertEqual(host?.outer?.name, "Terminal")
        XCTAssertEqual(host?.outer?.bundleIds.first, "com.apple.Terminal")
    }

    func testScreenAndZellijAreMultiplexersAndTmuxWithoutAnEnvAppHasNoOuterApp() {
        XCTAssertEqual(HostRules.resolve(root: root(tty: true), chain: [parent(50, 1, "screen")])?.name, "screen")
        XCTAssertEqual(HostRules.resolve(root: root(tty: true), chain: [parent(50, 1, "zellij")])?.name, "zellij")
        let host = HostRules.resolve(root: root(tty: true, termProgram: "tmux"), chain: [parent(50, 1, "tmux")])
        XCTAssertEqual(host?.kind, .multiplexer)
        XCTAssertNil(host?.outer)
    }

    func testFirstAppInTheChainIsLookedUpInTheTable() {
        let chain = [parent(50, 40, "zsh"), parent(40, 30, "Cursor Helper", path: cursorHelper)]
        let host = HostRules.resolve(root: root(tty: true, bundleId: "com.apple.Terminal"), chain: chain)
        XCTAssertEqual(host?.name, "Cursor")
        XCTAssertEqual(host?.kind, .editor)
        XCTAssertEqual(host?.bundleId, cursorId)
        XCTAssertEqual(host?.bundlePath, "/Applications/Cursor.app")
        XCTAssertEqual(host?.surface, .terminal)
        XCTAssertEqual(host?.isKnown, true)
    }

    func testITermAndVSCodeFoldersHaveTheirUsualNames() {
        let iterm = [parent(50, 1, "iTerm2", path: "/Applications/iTerm.app/Contents/MacOS/iTerm2")]
        XCTAssertEqual(HostRules.resolve(root: root(tty: true), chain: iterm)?.name, "iTerm2")
        XCTAssertEqual(HostRules.resolve(root: root(tty: true), chain: iterm)?.canSelectTab, true)
        let code = [parent(50, 1, "Code Helper",
                           path: "/Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper.app/Contents/MacOS/Code Helper")]
        XCTAssertEqual(HostRules.resolve(root: root(), chain: code)?.name, "VS Code")
    }

    func testJetBrainsIdeIsNamedAfterItsOwnFolder() {
        let chain = [parent(50, 1, "pycharm", path: "/Applications/PyCharm CE.app/Contents/MacOS/pycharm")]
        let host = HostRules.resolve(root: root(tty: true), chain: chain)
        XCTAssertEqual(host?.name, "PyCharm CE")
        XCTAssertEqual(host?.kind, .editor)
    }

    func testUnknownAppInTheChainIsNamedByItsFolder() {
        let chain = [parent(50, 1, "Superconductor", path: "/Applications/Superconductor.app/Contents/MacOS/Superconductor")]
        let host = HostRules.resolve(root: root(sdk: true), chain: chain)
        XCTAssertEqual(host?.name, "Superconductor")
        XCTAssertEqual(host?.kind, .otherApp)
        XCTAssertEqual(host?.isKnown, false)
        XCTAssertEqual(host?.bundlePath, "/Applications/Superconductor.app")
        XCTAssertEqual(host?.surface, .chatPanel)
    }

    func testPathMarkerNamesTheEditorAfterTheChainIsGone() {
        // Cursor reloaded its window: the extension's claude now belongs to launchd, and its environment still says
        // VS Code-ish things. The extension folder names Cursor.
        let host = HostRules.resolve(root: root(ppid: 1, path: cursorExtension, bundleId: cursorId, termProgram: "vscode"),
                                     chain: [])
        XCTAssertEqual(host?.name, "Cursor")
        XCTAssertEqual(host?.fromExtension, true)
        XCTAssertEqual(host?.surface, .chatPanel)
    }

    func testPathMarkerInTheCommandLineCounts() {
        let host = HostRules.resolve(root: root(path: "/opt/homebrew/bin/node",
                                                commandLine: "node /Users/me/.windsurf/extensions/anthropic.claude-code/cli.js"),
                                     chain: [])
        XCTAssertEqual(host?.name, "Windsurf")
        XCTAssertEqual(host?.surface, .chatPanel)
    }

    func testEveryEditorExtensionFolderIsKnown() {
        let cases = ["/.vscode/extensions/": "VS Code", "/.vscode-insiders/extensions/": "VS Code Insiders",
                     "/.vscode-oss/extensions/": "VSCodium", "/.cursor/extensions/": "Cursor",
                     "/.windsurf/extensions/": "Windsurf"]
        for (marker, name) in cases {
            XCTAssertEqual(HostRules.app(forProgramPath: "/Users/me" + marker + "x/claude")?.name, name, marker)
            XCTAssertEqual(HostRules.app(forProgramPath: "/Users/me" + marker + "x/claude")?.kind, .editor, marker)
        }
    }

    func testAgentAppFoldersAreKnownButAreNotExtensions() {
        let claude = HostRules.resolve(root: root(path: "/Users/me/Library/Application Support/Claude/claude-code/2.0.1/claude",
                                                  sdk: true), chain: [])
        XCTAssertEqual(claude?.name, "Claude")
        XCTAssertEqual(claude?.kind, .agentApp)
        XCTAssertEqual(claude?.fromExtension, false)
        XCTAssertEqual(claude.map { HostRules.label($0) }, "Claude app")
        let conductor = HostRules.resolve(root: root(path: "/Users/me/Library/Application Support/com.conductor.app/bin/claude"),
                                          chain: [])
        XCTAssertEqual(conductor?.name, "Conductor")
        XCTAssertEqual(conductor?.surface, .unknown)
    }

    func testEnvironmentBundleIdWhenTheChainStopsAtLogin() {
        // Terminal starts shells through /usr/bin/login (root), so the chain is cut there.
        let host = HostRules.resolve(root: root(tty: true, bundleId: "com.apple.Terminal", termProgram: "Apple_Terminal"),
                                     chain: [parent(50, 49, "zsh")])
        XCTAssertEqual(host?.name, "Terminal")
        XCTAssertEqual(host?.kind, .terminal)
        XCTAssertEqual(host?.canSelectTab, true)
    }

    func testCursorBundleIdWinsOverTermProgramVscode() {
        let host = HostRules.resolve(root: root(tty: true, bundleId: cursorId, termProgram: "vscode"), chain: [])
        XCTAssertEqual(host?.name, "Cursor")
        let windsurf = HostRules.resolve(root: root(tty: true, bundleId: "com.exafunction.windsurf", termProgram: "vscode"),
                                         chain: [])
        XCTAssertEqual(windsurf?.name, "Windsurf")
    }

    func testTermProgramVscodeAloneIsVSCodeOrCursor() {
        let host = HostRules.resolve(root: root(tty: true, termProgram: "vscode"), chain: [])
        XCTAssertEqual(host?.name, "VS Code or Cursor")
        XCTAssertEqual(host?.isKnown, false)
        XCTAssertEqual(host?.bundleIds, ["com.microsoft.VSCode", cursorId])
    }

    func testTermProgramNamesOtherTerminals() {
        XCTAssertEqual(HostRules.resolve(root: root(tty: true, termProgram: "WarpTerminal"), chain: [])?.name, "Warp")
        XCTAssertEqual(HostRules.resolve(root: root(tty: true, termProgram: "ghostty"), chain: [])?.name, "Ghostty")
        XCTAssertEqual(HostRules.resolve(root: root(tty: true, termProgram: "WezTerm"), chain: [])?.name, "WezTerm")
        XCTAssertEqual(HostRules.resolve(root: root(tty: true, termProgram: "ghostty"), chain: [])?.canSelectTab, false)
    }

    func testUnknownTerminalIsNamedByTermProgramOnlyWithABundleId() {
        let host = HostRules.resolve(root: root(tty: true, bundleId: "org.tabby", termProgram: "Tabby"), chain: [])
        XCTAssertEqual(host?.name, "Tabby")
        XCTAssertEqual(host?.bundleIds, ["org.tabby"])
        XCTAssertEqual(host?.isKnown, false)
        XCTAssertNil(HostRules.resolve(root: root(tty: true, termProgram: "Tabby"), chain: []))
        XCTAssertNil(HostRules.resolve(root: root(tty: true, bundleId: "org.tabby"), chain: []))
    }

    func testNoClueIsNil() {
        XCTAssertNil(HostRules.resolve(root: root(), chain: [parent(50, 1, "zsh")]))
    }

    func testOnlyTwelveParentsAreLookedAt() {
        var chain: [ProcInfo] = []
        for index in 0..<12 { chain.append(parent(Int32(60 + index), Int32(61 + index), "sh")) }
        chain.append(parent(90, 1, "iTerm2", path: "/Applications/iTerm.app/Contents/MacOS/iTerm2"))
        XCTAssertNil(HostRules.resolve(root: root(tty: true), chain: chain))
    }

    // MARK: - Surface and labels

    func testSurface() {
        XCTAssertEqual(HostRules.surface(of: root(tty: true, sdk: true), fromExtension: true), .terminal)
        XCTAssertEqual(HostRules.surface(of: root(sdk: true), fromExtension: false), .chatPanel)
        XCTAssertEqual(HostRules.surface(of: root(commandLine: "claude --output-format stream-json"), fromExtension: false),
                       .chatPanel)
        XCTAssertEqual(HostRules.surface(of: root(), fromExtension: true), .chatPanel)
        XCTAssertEqual(HostRules.surface(of: root(), fromExtension: false), .unknown)
    }

    func testLabels() {
        let chat = SessionHost(name: "Cursor", kind: .editor, surface: .chatPanel, isKnown: true)
        XCTAssertEqual(HostRules.label(chat), "Cursor chat")
        XCTAssertEqual(HostRules.toolInHost(tool: "Claude Code", host: chat), "Claude Code in Cursor")
        let terminal = SessionHost(name: "Cursor", kind: .editor, surface: .terminal, isKnown: true)
        XCTAssertEqual(HostRules.label(terminal), "Cursor")
        XCTAssertNil(HostRules.toolInHost(tool: "Claude Code", host: terminal))
        XCTAssertNil(HostRules.toolInHost(tool: "Claude Code", host: nil))
        let codex = SessionHost(name: "Codex", kind: .agentApp, surface: .chatPanel, isKnown: true, shortLabel: "Codex app")
        XCTAssertEqual(HostRules.label(codex), "Codex app")
    }

    func testLookups() {
        XCTAssertEqual(HostRules.app(forBundleId: "COM.APPLE.TERMINAL")?.name, "Terminal")
        XCTAssertEqual(HostRules.app(forBundleId: "com.jetbrains.pycharm")?.kind, .editor)
        XCTAssertNil(HostRules.app(forBundleId: ""))
        XCTAssertNil(HostRules.app(forTermProgram: "vscode"))
        XCTAssertEqual(HostRules.app(forAppName: "iTerm")?.name, "iTerm2")
        XCTAssertNil(HostRules.app(forAppName: "tmux"))
        XCTAssertEqual(HostRules.multiplexer(processName: "tmux: server")?.name, "tmux")
        XCTAssertNil(HostRules.multiplexer(processName: "screencapture"))
    }

    // MARK: - SDK flag

    func testStreamJsonDrivenFromTheFullArguments() {
        XCTAssertTrue(ProcessClassifier.isStreamJsonDriven(args: ["claude", "--output-format", "stream-json"]))
        XCTAssertTrue(ProcessClassifier.isStreamJsonDriven(args: ["claude", "--input-format", "stream-json", "--verbose"]))
        XCTAssertTrue(ProcessClassifier.isStreamJsonDriven(args: ["claude", "--input-format=stream-json"]))
        XCTAssertTrue(ProcessClassifier.isStreamJsonDriven(args: ["claude", "--output-format=stream-json"]))
        XCTAssertFalse(ProcessClassifier.isStreamJsonDriven(args: ["claude", "--output-format", "json"]))
        XCTAssertFalse(ProcessClassifier.isStreamJsonDriven(args: ["claude", "--output-format"]))
        XCTAssertFalse(ProcessClassifier.isStreamJsonDriven(args: ["claude"]))
        // Far past the 160 characters the stored command line keeps.
        let long = ["node", "/Users/me/.cursor/extensions/" + String(repeating: "x", count: 200) + "/cli.js",
                    "--model", "opus", "--output-format", "stream-json"]
        XCTAssertTrue(ProcessClassifier.isStreamJsonDriven(args: long))
    }

    // MARK: - Readers of the table

    func testReportBuilderFillsTheHostFields() {
        let procs = [
            ProcInfo(pid: 100, ppid: 1, startSec: 1, name: "claude", path: cursorExtension, footprint: 1, cpuPercent: 0,
                     kind: .claudeCode, command: "claude", cwd: "/Users/me/api", sdkDriven: true,
                     envBundleId: cursorId, envTermProgram: nil),
            ProcInfo(pid: 200, ppid: 50, startSec: 2, name: "claude", path: "/Users/me/.local/bin/claude", footprint: 1,
                     cpuPercent: 0, kind: .claudeCode, command: "claude", cwd: "/Users/me/web", hasTTY: true,
                     envBundleId: "com.googlecode.iterm2"),
            ProcInfo(pid: 50, ppid: 49, startSec: 1, name: "zsh", path: "/bin/zsh", footprint: 1, cpuPercent: 0,
                     kind: .other, command: "zsh")
        ]
        let agents = ReportBuilder.build(procs: procs, now: Date()).agents
        let chat = agents.first { $0.pid == 100 }
        XCTAssertEqual(chat?.host, "Cursor")
        XCTAssertEqual(chat?.hostInfo?.surface, .chatPanel)
        XCTAssertEqual(chat?.rootPpid, 1)
        XCTAssertEqual(chat?.rootHasTTY, false)
        XCTAssertEqual(chat?.ownerGone, true)
        XCTAssertEqual(chat?.sdkDriven, true)
        let terminal = agents.first { $0.pid == 200 }
        XCTAssertEqual(terminal?.host, "iTerm2")
        XCTAssertEqual(terminal?.hostInfo?.surface, .terminal)
        XCTAssertEqual(terminal?.ownerGone, false)
        XCTAssertEqual(terminal?.sdkDriven, false)
    }

    func testOriginFromEnvUsesTheTable() {
        // A known bundle id names its app even without TERM_PROGRAM.
        XCTAssertEqual(OriginResolver.fromEnv(["__CFBundleIdentifier": cursorId]), "Cursor")
        XCTAssertEqual(OriginResolver.fromEnv(["__CFBundleIdentifier": "com.exafunction.windsurf", "TERM_PROGRAM": "vscode"]),
                       "Windsurf")
        XCTAssertEqual(OriginResolver.fromEnv(["__CFBundleIdentifier": "com.microsoft.VSCode", "TERM_PROGRAM": "vscode"]),
                       "VS Code")
        XCTAssertEqual(OriginResolver.fromEnv(["VSCODE_PID": "12"]), "VS Code or Cursor")
        XCTAssertEqual(OriginResolver.fromEnv(["TERM_PROGRAM": "WezTerm"]), "WezTerm")
        XCTAssertNil(OriginResolver.fromEnv(["__CFBundleIdentifier": "com.example.unknown"]))
    }

    func testTerminalLocatorTermProgramMapping() {
        XCTAssertEqual(TerminalLocator.bundleId(forTermProgram: "Apple_Terminal"), "com.apple.Terminal")
        XCTAssertEqual(TerminalLocator.bundleId(forTermProgram: "iTerm.app"), "com.googlecode.iterm2")
        XCTAssertEqual(TerminalLocator.bundleId(forTermProgram: "WarpTerminal"), "dev.warp.Warp-Stable")
        XCTAssertNil(TerminalLocator.bundleId(forTermProgram: "vscode"))
        XCTAssertNil(TerminalLocator.bundleId(forTermProgram: nil))
    }
}
