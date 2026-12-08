// JumpTargetRules.swift
// Layer: KeelCore / Sessions / rules (pure: values in, values out).
// What Jump can honestly do for one session, and the words for it. Decided from what the scan found
// (`AgentSession.hostInfo`, `ownerGone`, the folder), never from a guess at click time:
//   - a tab in Terminal or iTerm2 (Keel selects the exact tab);
//   - another terminal app (Keel brings the app forward but cannot pick the tab);
//   - an editor's chat panel (Keel opens the session's folder in that editor, which brings its window forward);
//   - an app (an editor's own terminal, an agent app, an app Keel does not know): Keel brings it forward;
//   - nothing: the app that started the session let go of it, it runs inside tmux with no known terminal, or no
//     clue names an app. The row then says so and has no Jump button, instead of bringing forward a wrong window.
// The App layer does the bringing forward (TerminalLauncher.jump).
import Foundation

/// Why Jump has nothing to bring forward.
public enum NoJumpReason: Equatable {
    /// The app that started the session no longer holds it (`AgentSession.ownerGone`). The name of that app when a
    /// clue names it ("Cursor"), else nil.
    case detached(origin: String?)
    /// It runs inside tmux / screen / zellij and the environment names no terminal around it.
    case multiplexer(name: String)
    /// No clue names an app.
    case unknown
}

/// What Jump does for one session.
public enum JumpTarget: Equatable {
    /// Terminal or iTerm2, with a terminal device: Keel selects the exact tab.
    case terminalTab(HostAppRef)
    /// Any other terminal app: Keel brings the app forward but can't pick the tab.
    case terminalApp(HostAppRef)
    /// An editor's chat panel with a usable folder: Keel opens that folder in the editor, which brings its window
    /// forward (or opens one).
    case editorWindow(HostAppRef, folder: String)
    /// An editor's own terminal, an agent app, or an app Keel does not know: Keel brings the app forward.
    case app(HostAppRef)
    /// Nothing to bring forward.
    case none(reason: NoJumpReason)

    /// The app Jump brings forward, nil for `.none`. (Not named `app`: that is a case.)
    public var targetApp: HostAppRef? {
        switch self {
        case .terminalTab(let app), .terminalApp(let app), .app(let app): return app
        case .editorWindow(let app, _): return app
        case .none: return nil
        }
    }

    /// False for `.none`: the row has no Jump button then.
    public var hasTarget: Bool { targetApp != nil }

    /// The reason there is no target, nil when there is one.
    public var noTargetReason: NoJumpReason? {
        if case .none(let reason) = self { return reason }
        return nil
    }
}

public enum JumpTargetRules {
    /// What Jump does for `session`. - home: the user's home folder (an editor window is never opened on it).
    public static func target(for session: AgentSession, home: String) -> JumpTarget {
        target(host: session.hostInfo, ownerGone: session.ownerGone, cwd: session.cwd, home: home)
    }

    /// The rules, in order:
    ///   1. the owner is gone: nothing, whatever the inherited environment says (it still names the app that let go);
    ///   2. no host: nothing;
    ///   3. a multiplexer: the terminal around it when the environment names one, else nothing;
    ///   4. a terminal app: its exact tab in Terminal and iTerm2 when the session has a terminal, else the app;
    ///   5. an editor: its window for the session's folder when it is a chat panel with a usable folder, else the app;
    ///   6. an agent app or an unknown app: the app.
    /// An app nothing could find (no bundle id, no folder name) is nothing as well.
    public static func target(host: SessionHost?, ownerGone: Bool, cwd: String?, home: String) -> JumpTarget {
        if ownerGone {
            let origin: String? = host.flatMap { (h: SessionHost) -> String? in h.kind == .multiplexer ? nil : h.name }
            return .none(reason: .detached(origin: origin))
        }
        guard let host = host else { return .none(reason: .unknown) }
        switch host.kind {
        case .multiplexer:
            if let outer = host.outer, outer.isFindable { return .app(outer) }
            return .none(reason: .multiplexer(name: host.name))
        case .terminal:
            guard host.app.isFindable else { return .none(reason: .unknown) }
            if host.surface == .terminal && host.canSelectTab { return .terminalTab(host.app) }
            return .terminalApp(host.app)
        case .editor:
            guard host.app.isFindable else { return .none(reason: .unknown) }
            if host.surface == .chatPanel, let folder = usableFolder(cwd, home: home) {
                return .editorWindow(host.app, folder: folder)
            }
            return .app(host.app)
        case .agentApp, .otherApp:
            guard host.app.isFindable else { return .none(reason: .unknown) }
            return .app(host.app)
        }
    }

    /// The folder an editor window can be opened on: not empty, not "/", not the home folder (opening the whole home
    /// folder in an editor is never what the person wants). Trailing slashes are dropped.
    public static func usableFolder(_ cwd: String?, home: String) -> String? {
        guard var folder = cwd, !folder.isEmpty else { return nil }
        while folder.count > 1 && folder.hasSuffix("/") { folder.removeLast() }
        var homeFolder = home
        while homeFolder.count > 1 && homeFolder.hasSuffix("/") { homeFolder.removeLast() }
        if folder == "/" || folder == homeFolder { return nil }
        return folder
    }
}

/// The words of Jump: the button, its tooltip and VoiceOver text, the line a row shows when there is nothing to jump
/// to, and the answer button of a permission request. Plain words, sentence case; the app's name is always said.
public enum JumpText {
    /// The button: "Jump" for an exact tab, "Open Cursor" for an editor window, "Switch to Warp" for an app. nil for
    /// `.none` (no button).
    public static func buttonLabel(_ target: JumpTarget) -> String? {
        switch target {
        case .terminalTab: return "Jump"
        case .editorWindow(let app, _): return "Open \(app.name)"
        case .terminalApp(let app), .app(let app): return "Switch to \(app.name)"
        case .none: return nil
        }
    }

    /// The tooltip of the row (and of the Memory tab's Jump icon).
    /// - host: the session's host, which says whether the app sits around tmux and how to name a chat panel.
    public static func help(_ target: JumpTarget, host: SessionHost?) -> String {
        switch target {
        case .terminalTab(let app):
            return "Running in \(app.name). Bring its tab to the front"
        case .terminalApp(let app):
            return "Running in \(app.name). Keel can bring \(app.name) forward but can't pick the tab"
        case .editorWindow(let app, let folder):
            let name = URL(fileURLWithPath: folder).lastPathComponent
            return "Running in \(app.name). Open the \(name) window"
        case .app(let app):
            if let host = host, host.kind == .multiplexer {
                return "Runs inside \(host.name). Keel can't pick the \(host.name) window"
            }
            // "Running in Cursor chat", "Running in the Claude app".
            var place = app.name
            if let host = host { place = host.shortLabel == nil ? HostRules.label(host) : "the " + HostRules.label(host) }
            return "Running in \(place). Bring \(app.name) to the front"
        case .none(let reason):
            return noTargetHelp(reason)
        }
    }

    /// What the row's button does, for VoiceOver's hint. "" for `.none`.
    public static func hint(_ target: JumpTarget) -> String {
        switch target {
        case .terminalTab: return "Brings its tab to the front"
        case .editorWindow(let app, _): return "Opens its \(app.name) window"
        case .terminalApp(let app), .app(let app): return "Brings \(app.name) to the front"
        case .none: return ""
        }
    }

    /// VoiceOver's label for a Jump button: "Jump to api in iTerm2", "Open api in Cursor", "Switch to Warp for api".
    /// nil for `.none`.
    public static func accessibilityLabel(_ target: JumpTarget, sessionName: String) -> String? {
        switch target {
        case .terminalTab(let app): return "Jump to \(sessionName) in \(app.name)"
        case .editorWindow(let app, _): return "Open \(sessionName) in \(app.name)"
        case .terminalApp(let app), .app(let app): return "Switch to \(app.name) for \(sessionName)"
        case .none: return nil
        }
    }

    /// The extra line of a row that has nothing to jump to: "Detached from Cursor · nothing to jump to", "Not attached
    /// to any app". nil when there is a target.
    public static func noTargetLine(_ target: JumpTarget) -> String? {
        guard let reason = target.noTargetReason else { return nil }
        switch reason {
        case .detached(let origin):
            guard let origin = origin else { return "Not attached to any app" }
            return "Detached from \(origin) \u{00B7} nothing to jump to"
        case .multiplexer(let name):
            return "Inside \(name) \u{00B7} nothing to jump to"
        case .unknown:
            return "No app to jump to"
        }
    }

    /// The tooltip when there is nothing to jump to: why, in one or two sentences.
    public static func noTargetHelp(_ reason: NoJumpReason) -> String {
        switch reason {
        case .detached(let origin):
            guard let origin = origin else {
                return "The app that started this session is no longer attached to it. There's no window to bring forward."
            }
            return "\(origin) started this session and is no longer attached to it, often after a reloaded window or a closed chat. There's no window to bring forward."
        case .multiplexer(let name):
            return "Runs inside \(name). Keel can't pick the \(name) window or tell which terminal shows it."
        case .unknown:
            return "Keel can't tell which app runs this session, so there's nothing to bring forward."
        }
    }

    /// The word for a session that has nothing to jump to because its app let go ("detached"), for the Memory tab's
    /// subtitle. nil otherwise.
    public static func detachedWord(_ target: JumpTarget) -> String? {
        if case .detached = target.noTargetReason { return "detached" }
        return nil
    }

    /// The answer button of a permission request that is answered where the agent runs: "Answer in Cursor",
    /// "Answer in iTerm2". "Answer in terminal" when no session was matched, or when it runs inside tmux; "Answer
    /// elsewhere" when nothing holds the session any more.
    public static func answerLabel(_ target: JumpTarget?) -> String {
        guard let target = target else { return AskText.answerInTerminal }
        if let app = target.targetApp { return "Answer in \(app.name)" }
        if case .multiplexer = target.noTargetReason { return AskText.answerInTerminal }
        return "Answer elsewhere"
    }

    /// The toast when Jump found no app to bring forward. tmux is named only when the session runs inside it.
    public static func failedToast(host: SessionHost?) -> String {
        if let host = host, host.kind == .multiplexer {
            return "Couldn't find the app running this session. It runs inside \(host.name): open that terminal yourself."
        }
        return "Couldn't find the app running this session."
    }
}
