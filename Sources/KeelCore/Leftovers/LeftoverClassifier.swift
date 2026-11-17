// LeftoverClassifier.swift
// Layer: KeelCore / Leftovers / rules (pure).
// Decides which processes could EVER be a leftover ("candidates") and gives each a short kind
// label: "Dev server", "Headless Chrome", "Jest worker", "MCP server", "Type checker",
// "Node script", "Python script", "Agent CLI", and for other languages "Debugger",
// "Language server" and "Build daemon". Everything else returns nil and is never touched.
// Matching uses the lowercased process name, executable path and command line.
//
// Other languages (the rules live in `languageKind` below):
//   Go     `go run` (and the binary it builds in Go's temp build folder), air, dlv, gopls
//   Rust   `cargo run` / `cargo watch`, binaries under target/debug or target/release, rust-analyzer
//   JVM    `java` / `kotlin` whose arguments name a Gradle or Kotlin daemon, Spring Boot, Maven,
//          Quarkus dev mode or the Eclipse language server (jdtls)
// A kind only says "this COULD be a leftover". It becomes one only when it is idle AND abandoned
// (for a language server: when its editor has quit and it has gone quiet).
import Foundation

public enum LeftoverClassifier {
    public static let devServer = "Dev server"
    public static let headlessChrome = "Headless Chrome"
    public static let jestWorker = "Jest worker"
    public static let mcpServer = "MCP server"
    public static let typeChecker = "Type checker"
    public static let nodeScript = "Node script"
    public static let pythonScript = "Python script"
    public static let agentCLI = "Agent CLI"
    public static let debugger = "Debugger"
    public static let languageServer = "Language server"
    public static let buildDaemon = "Build daemon"
    /// `npm install`, `pnpm install`, `yarn`, `bun install`, `pip install` ... A command that ends by
    /// itself, so one that has done nothing for a long time may be stuck (see CommandTreeRules).
    public static let packageInstall = "Package install"
    /// The Codex background service (the shared daemon of terminal sessions, and the server of the
    /// Codex app and the IDE extensions). Only a leftover when nothing uses it: no Codex session, app
    /// or editor, no open conversation (see LeftoverEngine).
    public static let codexAppServer = "Codex helper"

    /// Names (exact, lowercased) of JavaScript runtimes and package runners.
    private static let nodeNames: Set<String> = ["node", "npm", "npx", "pnpm", "yarn", "bun", "deno", "tsx", "ts-node"]
    /// Names (exact, lowercased) of Go, Rust and JVM tools. Their arguments are read once, but only
    /// when the program is NOT inside an .app bundle (an IDE's own JVM manages itself).
    private static let languageNames: Set<String> = ["go", "air", "dlv", "gopls", "cargo", "cargo-watch",
                                                     "rust-analyzer", "java", "kotlin", "jdtls"]
    /// Names that mean "a program that must be started to read its arguments" for leftover purposes.
    private static let watchedNames: Set<String> = nodeNames.union(["uv", "uvx", "tsc", "esbuild", "vite", "next",
                                                                    "webpack", "turbo", "chromedriver", "jest",
                                                                    "vitest", "mocha", "next-server"])
        .union(languageNames)

    /// Should Keel read this process's arguments (once) to classify it? Cheap, name/path only.
    /// Complements `ProcessClassifier.isArgsCandidate`.
    public static func needsArgs(name: String, path: String) -> Bool {
        let n = name.lowercased()
        let p = path.lowercased()
        if n.contains("helper") { return false }
        // A Java app inside "Foo.app", or IntelliJ's own JVM, is never read or touched.
        if languageNames.contains(n) { return !p.contains(".app/") }
        if watchedNames.contains(n) || n.hasPrefix("python") { return true }
        // Chrome: only the main browser process carries the "--headless" flag, never the helpers.
        if n == "google chrome" || n == "chromium" || n == "chrome" || n.hasPrefix("google chrome for testing") {
            return true
        }
        if p.contains("ms-playwright") || p.contains("puppeteer") || p.contains("chrome-for-testing") {
            return true
        }
        return false
    }

    /// The kind label, or nil when the process can never be a leftover.
    /// - kind: what ProcessClassifier decided (agent / MCP / other).
    public static func kind(name: String, path: String, commandLine: String, kind: ProcKind) -> String? {
        let n = name.lowercased()
        let p = path.lowercased()
        let cmd = commandLine.lowercased()
        let inApp = p.contains(".app/")

        // nodemon (and friends) SUPERVISE a process: they are guards, never candidates.
        if n.hasPrefix("nodemon") || containsWord(cmd, "nodemon") { return nil }

        // The Codex background service is not an agent session. It is a candidate: whether it is a
        // leftover depends on whether anything still uses it (LeftoverEngine decides).
        if kind == .codexAppServer { return codexAppServer }

        // Agent CLIs: only a headless run (`claude -p`, `codex exec`) can be a leftover.
        if kind.isAgent {
            return isHeadlessAgent(cmd) ? agentCLI : nil
        }
        if kind == .mcp { return mcpServer }

        // Chrome / Chromium started by automation. A normal browser in /Applications is not.
        if n == "chromedriver" { return headlessChrome }
        if !n.contains("helper") && (n.contains("chrome") || n.contains("chromium")) {
            if cmd.contains("--headless") || cmd.contains("--remote-debugging") { return headlessChrome }
            if p.contains("ms-playwright") || p.contains("puppeteer") || p.contains("chrome-for-testing") {
                return headlessChrome
            }
            // Chromium.app anywhere except /Applications is a test download, not your browser.
            if p.contains("chromium.app") && !p.hasPrefix("/applications/") { return headlessChrome }
            return nil
        }

        // Everything below is a command-line tool; programs inside an app bundle manage themselves.
        // A framework Python (python.org, Homebrew, Xcode's) runs as .../Python.framework/.../Resources/Python.app/
        // Contents/MacOS/Python. That .app is only the interpreter, so `pip install` under it is still an install.
        if inApp && (p.contains("/python.framework/") || p.contains("/python3.framework/")) && isPackageInstall(cmd) {
            return packageInstall
        }
        if inApp { return nil }

        // Go, Rust and JVM tools.
        if let found = languageKind(name: n, path: p, cmd: cmd) { return found }

        // A package manager that installs. Before the dev-server words below: `npm install vite` is an
        // install, not a dev server.
        if isPackageInstall(cmd) { return packageInstall }

        if containsWord(cmd, "jest-worker") || containsWord(cmd, "vitest") || containsWord(cmd, "mocha")
            || n == "jest" || n == "vitest" || n == "mocha" {
            return jestWorker
        }
        if n == "tsc" || containsWord(cmd, "tsc") { return typeChecker }
        if n == "vite" || n == "esbuild" || n == "webpack" || n == "turbo" || n == "next-server"
            || containsWord(cmd, "vite") || containsWord(cmd, "esbuild") || containsWord(cmd, "webpack")
            || containsWord(cmd, "turbo") || cmd.contains("next dev") || containsWord(cmd, "next-server")
            || isDevScript(cmd) {
            return devServer
        }
        if containsWord(cmd, "playwright") && nodeNames.contains(n) { return nodeScript }
        if nodeNames.contains(n) { return nodeScript }
        if n.hasPrefix("python") || n == "uv" || n == "uvx" { return pythonScript }
        return nil
    }

    // MARK: - Go, Rust and the JVM

    /// The kind for a Go, Rust or JVM tool, or nil when it is none of them. Called only for
    /// programs outside .app bundles.
    private static func languageKind(name n: String, path p: String, cmd: String) -> String? {
        // Go: the binary `go run` builds, then go itself, air (live reload), the debugger and gopls.
        if isGoBuildBinary(p) { return devServer }
        if n == "go" { return subcommand(of: cmd) == "run" ? devServer : nil }
        if n == "air" { return devServer }
        if n == "dlv" { return debugger }
        if n == "gopls" { return languageServer }

        // Rust: cargo run / cargo watch, the binaries cargo builds, and rust-analyzer.
        if isCargoBinary(p) { return devServer }
        if n == "cargo" {
            let sub = subcommand(of: cmd)
            return (sub == "run" || sub == "r" || sub == "watch") ? devServer : nil
        }
        if n == "cargo-watch" { return devServer }
        if n == "rust-analyzer" { return languageServer }

        // JVM: only `java` / `kotlin` whose arguments name something we know. A plain Java program
        // is nothing special and stays untouched.
        if n == "jdtls" { return languageServer }
        if n == "java" || n == "kotlin" { return jvmKind(cmd: cmd) }
        return nil
    }

    private static func jvmKind(cmd: String) -> String? {
        if cmd.contains("jdtls") || cmd.contains("org.eclipse.jdt.ls") { return languageServer }
        // Daemons first: a Gradle daemon's class path can mention almost anything.
        if cmd.contains("org.gradle.launcher.daemon") || cmd.contains("gradledaemon")
            || cmd.contains("kotlincompiledaemon") {
            return buildDaemon
        }
        if cmd.contains("spring-boot") || cmd.contains("bootrun")
            || cmd.contains("org.codehaus.plexus.classworlds") || cmd.contains("quarkus:dev") {
            return devServer
        }
        return nil
    }

    /// `go run` compiles into a temporary folder such as /var/folders/xx/T/go-build123/b001/exe/api
    /// and runs the result from there. `p` is lowercased.
    private static func isGoBuildBinary(_ p: String) -> Bool {
        guard p.contains("/go-build") else { return false }
        return p.contains("/exe/") || p.hasPrefix("/var/folders/") || p.hasPrefix("/private/var/folders/")
    }

    /// A program under target/debug or target/release (what `cargo run` starts). Test binaries
    /// (deps/), build scripts (build/) and incremental caches are not included. `p` is lowercased.
    private static func isCargoBinary(_ p: String) -> Bool {
        for marker in ["/target/debug/", "/target/release/"] {
            guard let range = p.range(of: marker) else { continue }
            let rest = p[range.upperBound...]
            if rest.isEmpty || rest.hasPrefix("deps/") || rest.hasPrefix("build/") || rest.hasPrefix("incremental/") {
                return false
            }
            return true
        }
        return false
    }

    /// The first word after the program name that is not a flag or a toolchain selector:
    /// "go run ./cmd/api" -> "run", "cargo +nightly run" -> "run".
    private static func subcommand(of cmd: String) -> String? {
        let tokens = cmd.split(separator: " ").dropFirst()
        return tokens.first(where: { !$0.hasPrefix("-") && !$0.hasPrefix("+") }).map { String($0) }
    }

    /// An extra sentence for the reason line of some kinds, or nil. Stopping a build daemon is
    /// harmless but not free, and the person should know that before pressing stop.
    public static func reasonNote(kindLabel: String) -> String? {
        if kindLabel == buildDaemon { return "stopping it only makes the next build start a little slower" }
        if kindLabel == codexAppServer { return "Codex starts it again when needed" }
        return nil
    }

    /// Kinds that are worth a socket check (a server may be listening).
    public static func canBeServer(kindLabel: String) -> Bool {
        kindLabel == devServer || kindLabel == nodeScript || kindLabel == pythonScript
    }

    /// Kinds whose sockets the scanner looks at: the servers above, and package installs (whose
    /// connections tell a stuck install from a slow one; see CommandTreeRules).
    public static func needsSocketCheck(kindLabel: String) -> Bool {
        canBeServer(kindLabel: kindLabel) || kindLabel == packageInstall
    }

    /// The word for a kind on a row of the Memory tab: "Dev server", "Package install", "Test runner"
    /// (the classifier calls it "Jest worker"), "Script" (a Node or Python script) ... Unknown labels
    /// are returned as they are.
    public static func memberWord(forKind label: String) -> String {
        switch label {
        case jestWorker: return "Test runner"
        case nodeScript, pythonScript: return "Script"
        default: return label
        }
    }

    // MARK: - Package managers

    /// File names (lowercased) that are a package manager. A Node-based one runs as `node <path>/npm-cli.js
    /// install`, so the command line is searched for the name, not the process name.
    private static let packageManagerNames: Set<String> = ["npm", "npm-cli.js", "pnpm", "pnpm.cjs", "pnpm.mjs",
                                                           "yarn", "yarn.js", "yarn.cjs", "bun", "pip", "pip3", "uv"]
    private static let installWords: Set<String> = ["install", "i", "ci", "add"]
    private static let devScriptNames: Set<String> = ["dev", "start", "serve", "develop", "watch", "preview",
                                                      "storybook"]

    /// The package manager named in the first four words of a (lowercased) command line, and the words
    /// after it that are not flags (the first four at most): `node /x/npm-cli.js run dev -p 3000` gives
    /// ("npm", ["run", "dev"]); `python3 -m pip install x` gives ("pip", ["install", "x"]).
    private static func packageManagerCall(_ cmd: String) -> (manager: String, words: [String])? {
        let tokens = cmd.split(separator: " ").map { String($0) }
        for index in 0..<min(tokens.count, 4) {
            let token = tokens[index]
            let last = token.split(separator: "/").last.map { String($0) } ?? token
            guard packageManagerNames.contains(last) else { continue }
            var manager = last
            if last == "npm-cli.js" {
                manager = "npm"
            } else if last.hasPrefix("pnpm") {
                manager = "pnpm"
            } else if last.hasPrefix("yarn") {
                manager = "yarn"
            } else if last == "pip3" {
                manager = "pip"
            }
            let rest = tokens[(index + 1)...].filter { !$0.hasPrefix("-") }
            return (manager, Array(rest.prefix(4)))
        }
        return nil
    }

    /// `npm install` / `npm i` / `npm ci` / `npm add`, the same for pnpm and bun, `yarn` and `yarn add`,
    /// `pip install`, `uv add` / `uv sync` / `uv pip install`. `cmd` is lowercased.
    static func isPackageInstall(_ cmd: String) -> Bool {
        guard let call = packageManagerCall(cmd) else { return false }
        let first = call.words.first
        switch call.manager {
        case "npm", "pnpm", "bun":
            return first.map { installWords.contains($0) } ?? false
        case "yarn":
            // A bare `yarn` installs.
            return first == nil || (first.map { installWords.contains($0) } ?? false)
        case "pip":
            return first == "install"
        case "uv":
            if first == "add" || first == "sync" { return true }
            return first == "pip" && call.words.dropFirst().first == "install"
        default:
            return false
        }
    }

    /// `npm run dev`, `npm start`, `pnpm dev`, `yarn start`, `bun run dev` ...: a script named like a
    /// development server. `cmd` is lowercased.
    static func isDevScript(_ cmd: String) -> Bool {
        guard let call = packageManagerCall(cmd), let first = call.words.first else { return false }
        var script: String?
        if first == "run" || first == "run-script" {
            script = call.words.dropFirst().first
        } else if call.manager == "npm" {
            script = first == "start" ? first : nil
        } else if call.manager == "pnpm" || call.manager == "yarn" || call.manager == "bun" {
            script = first
        }
        guard let name = script else { return false }
        return devScriptNames.contains(name) || name.hasPrefix("dev:") || name.hasPrefix("start:")
    }

    /// `claude -p`, `claude --print`, `codex exec`.
    private static func isHeadlessAgent(_ cmd: String) -> Bool {
        let tokens = cmd.split(separator: " ").map(String.init)
        return tokens.contains("-p") || tokens.contains("--print") || tokens.contains("exec")
    }

    /// True when `word` appears in `text` with a non-letter/digit on both sides
    /// ("vite" matches "node_modules/.bin/vite" but not "invite").
    static func containsWord(_ text: String, _ word: String) -> Bool {
        var searchStart = text.startIndex
        while let range = text.range(of: word, range: searchStart..<text.endIndex) {
            let before = range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)]
            let after = range.upperBound == text.endIndex ? nil : text[range.upperBound]
            if !isWordChar(before) && !isWordChar(after) { return true }
            searchStart = range.upperBound
        }
        return false
    }

    private static func isWordChar(_ c: Character?) -> Bool {
        guard let c = c else { return false }
        return c.isLetter || c.isNumber
    }
}
