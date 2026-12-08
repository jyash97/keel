// JumpTargetRulesTests.swift
// What Jump does for a session (Sources/KeelCore/Sessions/JumpTargetRules.swift): an exact tab in Terminal and
// iTerm2, another terminal app, an editor window for a chat panel's folder, an app, or nothing (detached, inside tmux
// with no known terminal, unknown), and the words for each (button, tooltip, VoiceOver, the no-target line, the answer
// button of a permission request, the failure toast).
import XCTest
@testable import KeelCore

final class JumpTargetRulesTests: XCTestCase {
    private let home = "/Users/me"

    private func host(_ name: String, _ kind: HostKind, surface: HostSurface, ids: [String] = ["id.\(UUID().uuidString)"],
                      selectsTab: Bool = false, outer: HostAppRef? = nil) -> SessionHost {
        SessionHost(name: name, bundleIds: ids, kind: kind, surface: surface, isKnown: true, canSelectTab: selectsTab,
                    outer: outer)
    }

    private func session(host: SessionHost?, ppid: Int32 = 50, tty: Bool = false,
                         cwd: String? = "/Users/me/api") -> AgentSession {
        var s = AgentSession(pid: 100, startSec: 1, kind: .claudeCode, cwd: cwd, configDir: nil, rootBytes: 1,
                             totalBytes: 1, cpuPercent: 0, mcpChildren: [], helperCount: 0, helperBytes: 0,
                             host: host?.name)
        s.hostInfo = host
        s.rootPpid = ppid
        s.rootHasTTY = tty
        return s
    }

    // MARK: - Rules

    func testOwnerGoneIsDetachedWhateverTheHostSays() {
        let cursor = host("Cursor", .editor, surface: .chatPanel)
        let target = JumpTargetRules.target(for: session(host: cursor, ppid: 1), home: home)
        XCTAssertEqual(target, .none(reason: .detached(origin: "Cursor")))
        XCTAssertFalse(target.hasTarget)
        XCTAssertNil(target.targetApp)
        // No clue at all: still detached, without a name.
        XCTAssertEqual(JumpTargetRules.target(for: session(host: nil, ppid: 1), home: home),
                       .none(reason: .detached(origin: nil)))
    }

    func testAParentOfOneWithATerminalIsNotGone() {
        let iterm = host("iTerm2", .terminal, surface: .terminal, selectsTab: true)
        let s = session(host: iterm, ppid: 1, tty: true)
        XCTAssertFalse(s.ownerGone)
        XCTAssertEqual(JumpTargetRules.target(for: s, home: home), .terminalTab(iterm.app))
    }

    func testNoHostIsUnknown() {
        XCTAssertEqual(JumpTargetRules.target(for: session(host: nil), home: home), .none(reason: .unknown))
    }

    func testMultiplexerUsesTheTerminalAroundItOrNothing() {
        let terminal = HostAppRef(name: "Terminal", bundleIds: ["com.apple.Terminal"], canSelectTab: true)
        let inTerminal = host("tmux", .multiplexer, surface: .terminal, ids: [], outer: terminal)
        XCTAssertEqual(JumpTargetRules.target(for: session(host: inTerminal, tty: true), home: home), .app(terminal))
        let alone = host("tmux", .multiplexer, surface: .terminal, ids: [])
        XCTAssertEqual(JumpTargetRules.target(for: session(host: alone, tty: true), home: home),
                       .none(reason: .multiplexer(name: "tmux")))
    }

    func testTerminalTabOnlyForTerminalAndITermWithATerminal() {
        let iterm = host("iTerm2", .terminal, surface: .terminal, selectsTab: true)
        XCTAssertEqual(JumpTargetRules.target(for: session(host: iterm, tty: true), home: home), .terminalTab(iterm.app))
        let warp = host("Warp", .terminal, surface: .terminal)
        XCTAssertEqual(JumpTargetRules.target(for: session(host: warp, tty: true), home: home), .terminalApp(warp.app))
        // Terminal named by the environment but no terminal device: the app, not a tab.
        let noTTY = host("Terminal", .terminal, surface: .unknown, selectsTab: true)
        XCTAssertEqual(JumpTargetRules.target(for: session(host: noTTY), home: home), .terminalApp(noTTY.app))
    }

    func testEditorChatOpensItsFolderWindow() {
        let cursor = host("Cursor", .editor, surface: .chatPanel)
        XCTAssertEqual(JumpTargetRules.target(for: session(host: cursor, cwd: "/Users/me/api/"), home: home),
                       .editorWindow(cursor.app, folder: "/Users/me/api"))
    }

    func testEditorChatWithoutAUsableFolderIsTheApp() {
        let cursor = host("Cursor", .editor, surface: .chatPanel)
        for cwd in [nil, "", "/", "/Users/me", "/Users/me/"] as [String?] {
            XCTAssertEqual(JumpTargetRules.target(for: session(host: cursor, cwd: cwd), home: home), .app(cursor.app),
                           String(describing: cwd))
        }
    }

    func testEditorTerminalAgentAppsAndUnknownAppsAreTheApp() {
        let editorTerminal = host("Cursor", .editor, surface: .terminal)
        XCTAssertEqual(JumpTargetRules.target(for: session(host: editorTerminal, tty: true), home: home),
                       .app(editorTerminal.app))
        let claude = host("Claude", .agentApp, surface: .chatPanel)
        XCTAssertEqual(JumpTargetRules.target(for: session(host: claude), home: home), .app(claude.app))
        let other = SessionHost(name: "Superconductor", bundleName: "Superconductor", kind: .otherApp,
                                surface: .chatPanel, isKnown: false)
        XCTAssertEqual(JumpTargetRules.target(for: session(host: other), home: home), .app(other.app))
    }

    func testAnAppNothingCanFindIsUnknown() {
        let nameless = SessionHost(name: "JetBrains IDE", kind: .editor, surface: .terminal, isKnown: true)
        XCTAssertEqual(JumpTargetRules.target(for: session(host: nameless, tty: true), home: home),
                       .none(reason: .unknown))
    }

    func testUsableFolder() {
        XCTAssertEqual(JumpTargetRules.usableFolder("/code/api//", home: home), "/code/api")
        XCTAssertNil(JumpTargetRules.usableFolder("/", home: home))
        XCTAssertNil(JumpTargetRules.usableFolder("/Users/me", home: "/Users/me/"))
        XCTAssertNil(JumpTargetRules.usableFolder(nil, home: home))
    }

    // MARK: - Words

    func testButtonLabels() {
        let iterm = HostAppRef(name: "iTerm2", bundleIds: ["com.googlecode.iterm2"], canSelectTab: true)
        let cursor = HostAppRef(name: "Cursor", bundleIds: ["com.todesktop.230313mzl4w4u92"])
        let warp = HostAppRef(name: "Warp", bundleIds: ["dev.warp.Warp-Stable"])
        XCTAssertEqual(JumpText.buttonLabel(.terminalTab(iterm)), "Jump")
        XCTAssertEqual(JumpText.buttonLabel(.editorWindow(cursor, folder: "/code/api")), "Open Cursor")
        XCTAssertEqual(JumpText.buttonLabel(.terminalApp(warp)), "Switch to Warp")
        XCTAssertEqual(JumpText.buttonLabel(.app(cursor)), "Switch to Cursor")
        XCTAssertNil(JumpText.buttonLabel(.none(reason: .unknown)))
    }

    func testTooltips() {
        let iterm = HostAppRef(name: "iTerm2", bundleIds: ["com.googlecode.iterm2"], canSelectTab: true)
        let cursor = HostAppRef(name: "Cursor", bundleIds: ["com.todesktop.230313mzl4w4u92"])
        let warp = HostAppRef(name: "Warp", bundleIds: ["dev.warp.Warp-Stable"])
        XCTAssertEqual(JumpText.help(.terminalTab(iterm), host: nil), "Running in iTerm2. Bring its tab to the front")
        XCTAssertEqual(JumpText.help(.editorWindow(cursor, folder: "/code/api"), host: nil),
                       "Running in Cursor. Open the api window")
        XCTAssertEqual(JumpText.help(.terminalApp(warp), host: nil),
                       "Running in Warp. Keel can bring Warp forward but can't pick the tab")
        let tmux = SessionHost(name: "tmux", kind: .multiplexer, surface: .terminal, isKnown: true)
        XCTAssertEqual(JumpText.help(.app(HostAppRef(name: "Terminal", bundleIds: ["com.apple.Terminal"])), host: tmux),
                       "Runs inside tmux. Keel can't pick the tmux window")
        let claude = SessionHost(name: "Claude", bundleIds: ["com.anthropic.claudefordesktop"], kind: .agentApp,
                                 surface: .chatPanel, isKnown: true, shortLabel: "Claude app")
        XCTAssertEqual(JumpText.help(.app(claude.app), host: claude), "Running in the Claude app. Bring Claude to the front")
        XCTAssertEqual(JumpText.help(.none(reason: .detached(origin: "Cursor")), host: nil),
                       "Cursor started this session and is no longer attached to it, often after a reloaded window or a closed chat. There's no window to bring forward.")
    }

    func testNoTargetLines() {
        XCTAssertEqual(JumpText.noTargetLine(.none(reason: .detached(origin: "Cursor"))),
                       "Detached from Cursor \u{00B7} nothing to jump to")
        XCTAssertEqual(JumpText.noTargetLine(.none(reason: .detached(origin: nil))), "Not attached to any app")
        XCTAssertEqual(JumpText.noTargetLine(.none(reason: .multiplexer(name: "tmux"))),
                       "Inside tmux \u{00B7} nothing to jump to")
        XCTAssertNil(JumpText.noTargetLine(.app(HostAppRef(name: "Cursor", bundleIds: ["x"]))))
        XCTAssertEqual(JumpText.detachedWord(.none(reason: .detached(origin: nil))), "detached")
        XCTAssertNil(JumpText.detachedWord(.none(reason: .unknown)))
    }

    func testVoiceOverLabels() {
        let iterm = HostAppRef(name: "iTerm2", bundleIds: ["com.googlecode.iterm2"], canSelectTab: true)
        XCTAssertEqual(JumpText.accessibilityLabel(.terminalTab(iterm), sessionName: "api"), "Jump to api in iTerm2")
        XCTAssertNil(JumpText.accessibilityLabel(.none(reason: .unknown), sessionName: "api"))
        XCTAssertEqual(JumpText.hint(.terminalTab(iterm)), "Brings its tab to the front")
        XCTAssertEqual(JumpText.hint(.none(reason: .unknown)), "")
    }

    func testAnswerLabels() {
        let cursor = HostAppRef(name: "Cursor", bundleIds: ["com.todesktop.230313mzl4w4u92"])
        XCTAssertEqual(JumpText.answerLabel(JumpTarget.editorWindow(cursor, folder: "/code/api")), "Answer in Cursor")
        XCTAssertEqual(JumpText.answerLabel(nil), AskText.answerInTerminal)
        XCTAssertEqual(JumpText.answerLabel(JumpTarget.none(reason: .multiplexer(name: "tmux"))), AskText.answerInTerminal)
        XCTAssertEqual(JumpText.answerLabel(JumpTarget.none(reason: .detached(origin: "Cursor"))), "Answer elsewhere")
    }

    func testFailureToastNamesTmuxOnlyForAMultiplexer() {
        XCTAssertEqual(JumpText.failedToast(host: nil), "Couldn't find the app running this session.")
        let cursor = SessionHost(name: "Cursor", kind: .editor, surface: .chatPanel, isKnown: true)
        XCTAssertFalse(JumpText.failedToast(host: cursor).contains("tmux"))
        let tmux = SessionHost(name: "tmux", kind: .multiplexer, surface: .terminal, isKnown: true)
        XCTAssertTrue(JumpText.failedToast(host: tmux).contains("tmux"))
    }
}
