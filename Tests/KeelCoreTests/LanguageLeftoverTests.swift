// LanguageLeftoverTests.swift
// Tests for the Go, Rust and Java / Kotlin kinds of leftovers: which processes are recognised
// (Dev server, Debugger, Language server, Build daemon), which are NOT (a plain Java app, anything
// inside an .app bundle, IntelliJ's own JVM), when their arguments are read, and that a leftover
// is still "idle AND abandoned" with every guard in place.
import XCTest
@testable import KeelCore

private func langProc(_ pid: Int32, _ ppid: Int32, _ name: String, path: String, cmd: String = "",
                      kind: String?, start: UInt64 = 1_000, cpuNanos: UInt64 = 5_000_000_000) -> ProcInfo {
    ProcInfo(pid: pid, ppid: ppid, startSec: start, name: name, path: path, footprint: 200 * 1_048_576,
             cpuPercent: 0, kind: .other, command: name, cwd: nil, commandLine: cmd, leftoverKind: kind,
             isZombie: false, hasTTY: false, cpuNanos: cpuNanos)
}

final class LanguageClassifierTests: XCTestCase {
    private func kind(_ name: String, _ path: String, _ cmd: String = "") -> String? {
        LeftoverClassifier.kind(name: name, path: path, commandLine: cmd, kind: .other)
    }

    // MARK: Go

    func testGoRunAndItsBinary() {
        XCTAssertEqual(kind("go", "/usr/local/go/bin/go", "go run ./cmd/api"), "Dev server")
        XCTAssertEqual(kind("go", "/usr/local/go/bin/go", "/usr/local/go/bin/go run main.go"), "Dev server")
        XCTAssertNil(kind("go", "/usr/local/go/bin/go", "go build ./..."))
        XCTAssertNil(kind("go", "/usr/local/go/bin/go", "go test ./... -run TestX"))
        // The program `go run` builds and starts, in Go's temporary build folder.
        XCTAssertEqual(kind("api", "/var/folders/ab/cd12/T/go-build123456/b001/exe/api"), "Dev server")
        XCTAssertEqual(kind("api", "/private/var/folders/ab/cd12/T/go-build123456/b001/api"), "Dev server")
        XCTAssertEqual(kind("server", "/Users/me/tmp/go-build99/b001/exe/server"), "Dev server")
        // The build cache itself is not a program.
        XCTAssertNil(kind("ab12-d", "/Users/me/Library/Caches/go-build/ab/ab12-d"))
    }

    func testGoTools() {
        XCTAssertEqual(kind("air", "/Users/me/go/bin/air", "air -c .air.toml"), "Dev server")
        XCTAssertEqual(kind("dlv", "/Users/me/go/bin/dlv", "dlv debug --headless"), "Debugger")
        XCTAssertEqual(kind("gopls", "/Users/me/go/bin/gopls", "gopls serve"), "Language server")
    }

    // MARK: Rust

    func testCargoRunAndWatch() {
        XCTAssertEqual(kind("cargo", "/Users/me/.cargo/bin/cargo", "cargo run --release"), "Dev server")
        XCTAssertEqual(kind("cargo", "/Users/me/.cargo/bin/cargo", "cargo +nightly run"), "Dev server")
        XCTAssertEqual(kind("cargo", "/Users/me/.cargo/bin/cargo", "cargo watch -x run"), "Dev server")
        XCTAssertEqual(kind("cargo-watch", "/Users/me/.cargo/bin/cargo-watch", "cargo-watch watch -x run"), "Dev server")
        XCTAssertNil(kind("cargo", "/Users/me/.cargo/bin/cargo", "cargo build"))
        XCTAssertNil(kind("cargo", "/Users/me/.cargo/bin/cargo", "cargo test"))
    }

    func testCargoBinariesAndRustAnalyzer() {
        XCTAssertEqual(kind("myapp", "/Users/me/code/myapp/target/debug/myapp"), "Dev server")
        XCTAssertEqual(kind("myapp", "/Users/me/code/myapp/target/release/myapp"), "Dev server")
        XCTAssertEqual(kind("demo", "/Users/me/code/myapp/target/debug/examples/demo"), "Dev server")
        // Test binaries and build scripts are not dev servers.
        XCTAssertNil(kind("myapp-1a2b3c", "/Users/me/code/myapp/target/debug/deps/myapp-1a2b3c"))
        XCTAssertNil(kind("build-script-build", "/Users/me/code/myapp/target/debug/build/x-1/build-script-build"))
        XCTAssertEqual(kind("rust-analyzer", "/Users/me/.cargo/bin/rust-analyzer"), "Language server")
    }

    // MARK: Java and Kotlin

    func testGradleAndKotlinDaemons() {
        let gradle = "/Library/Java/JavaVirtualMachines/jdk-21.jdk/Contents/Home/bin/java -Xmx512m -cp /x/gradle-launcher-8.5.jar org.gradle.launcher.daemon.bootstrap.GradleDaemon 8.5"
        XCTAssertEqual(kind("java", "/Library/Java/JavaVirtualMachines/jdk-21.jdk/Contents/Home/bin/java", gradle), "Build daemon")
        XCTAssertEqual(kind("java", "/opt/homebrew/opt/openjdk/bin/java",
                            "java -cp kotlin-compiler.jar org.jetbrains.kotlin.daemon.KotlinCompileDaemon --daemon-runFilesPath x"),
                       "Build daemon")
    }

    func testDevServersOnTheJvm() {
        let java = "/opt/homebrew/opt/openjdk/bin/java"
        XCTAssertEqual(kind("java", java, "java -jar build/libs/app.jar --spring-boot.run"), "Dev server")
        XCTAssertEqual(kind("java", java, "java -classpath gradle-wrapper.jar org.gradle.wrapper.GradleWrapperMain bootRun"), "Dev server")
        XCTAssertEqual(kind("java", java, "java -classpath plexus-classworlds.jar org.codehaus.plexus.classworlds.launcher.Launcher spring:run"), "Dev server")
        XCTAssertEqual(kind("java", java, "java -classpath plexus-classworlds.jar org.codehaus.plexus.classworlds.launcher.Launcher quarkus:dev"), "Dev server")
        XCTAssertEqual(kind("java", java, "java -jar quarkus-runner.jar quarkus:dev"), "Dev server")
    }

    func testJdtlsIsALanguageServer() {
        let java = "/opt/homebrew/opt/openjdk/bin/java"
        XCTAssertEqual(kind("java", java, "java -jar /opt/homebrew/Cellar/jdtls/1.30/libexec/plugins/org.eclipse.equinox.launcher.jar -data /tmp/ws"),
                       "Language server")
        XCTAssertEqual(kind("jdtls", "/opt/homebrew/bin/jdtls", "python3 jdtls"), "Language server")
    }

    func testDaemonWinsOverOtherWordsInTheClassPath() {
        let cmd = "java -cp /x/spring-boot-3.jar:/x/gradle-launcher.jar org.gradle.launcher.daemon.bootstrap.GradleDaemon 8.5"
        XCTAssertEqual(kind("java", "/usr/bin/java", cmd), "Build daemon")
    }

    // MARK: Things that must NOT be candidates

    func testPlainJavaAppIsNotACandidate() {
        XCTAssertNil(kind("java", "/usr/bin/java", "java -jar tool.jar"))
        XCTAssertNil(kind("java", "/usr/bin/java", ""))
    }

    func testJavaInsideAnAppBundleIsNeverACandidate() {
        // A plain Java app that ships its own runtime.
        let runtime = "/Applications/Notes Pro.app/Contents/runtime/bin/java"
        XCTAssertNil(kind("java", runtime, "java -jar app.jar"))
        XCTAssertFalse(ProcessClassifier.isArgsCandidate(name: "java", path: runtime))
        XCTAssertFalse(LeftoverClassifier.needsArgs(name: "java", path: runtime))
        // IntelliJ's own JVM, even with words that would match elsewhere.
        let idea = "/Applications/IntelliJ IDEA.app/Contents/jbr/Contents/Home/bin/java"
        let ideaCmd = "java -Dgradle.user.home=x com.intellij.idea.Main org.gradle.launcher.daemon spring-boot"
        XCTAssertNil(kind("java", idea, ideaCmd))
        XCTAssertFalse(ProcessClassifier.isArgsCandidate(name: "java", path: idea))
        XCTAssertFalse(LeftoverClassifier.needsArgs(name: "java", path: idea))
    }

    func testToolsInsideAppsAreIgnored() {
        XCTAssertNil(kind("gopls", "/Applications/GoLand.app/Contents/plugins/go/lib/gopls", "gopls serve"))
        XCTAssertNil(kind("rust-analyzer", "/Applications/RustRover.app/Contents/bin/rust-analyzer"))
        XCTAssertFalse(LeftoverClassifier.needsArgs(name: "gopls", path: "/Applications/GoLand.app/Contents/plugins/go/lib/gopls"))
    }

    // MARK: Reading arguments

    func testArgumentsAreReadOnlyForTheseNames() {
        for name in ["go", "air", "dlv", "gopls", "cargo", "cargo-watch", "rust-analyzer", "java", "kotlin", "jdtls"] {
            let path = "/usr/local/bin/" + name
            XCTAssertTrue(ProcessClassifier.isArgsCandidate(name: name, path: path), name)
            XCTAssertTrue(LeftoverClassifier.needsArgs(name: name, path: path), name)
        }
        // Programs with other names are not read: Go and Rust binaries are recognised by their path.
        XCTAssertFalse(ProcessClassifier.isArgsCandidate(name: "api", path: "/var/folders/x/T/go-build1/b001/exe/api"))
        XCTAssertFalse(LeftoverClassifier.needsArgs(name: "api", path: "/var/folders/x/T/go-build1/b001/exe/api"))
        XCTAssertFalse(LeftoverClassifier.needsArgs(name: "golang-helper", path: "/usr/local/bin/golang-helper"))
        XCTAssertFalse(ProcessClassifier.isArgsCandidate(name: "javac-server", path: "/usr/local/bin/javac-server"))
    }

    func testClassificationTextIsLongerForJava() {
        let args = ["java"] + (0..<400).map { "--add-opens=java.base/java.util.pkg\($0)=ALL-UNNAMED" }
            + ["org.gradle.launcher.daemon.bootstrap.GradleDaemon", "8.5"]
        XCTAssertEqual(ProcessClassifier.classificationText(name: "node", args: args).count, 1024)
        XCTAssertEqual(ProcessClassifier.classificationText(name: "java", args: args).count, 8192)
        // A short Gradle command line is classified in full.
        let short = ProcessClassifier.classificationText(name: "java",
                                                         args: ["java", "org.gradle.launcher.daemon.bootstrap.GradleDaemon", "8.5"])
        XCTAssertEqual(kind("java", "/usr/bin/java", short), "Build daemon")
    }

    func testServerKindsForTheNewLabels() {
        XCTAssertTrue(LeftoverClassifier.canBeServer(kindLabel: "Dev server"))
        XCTAssertFalse(LeftoverClassifier.canBeServer(kindLabel: "Language server"))
        XCTAssertFalse(LeftoverClassifier.canBeServer(kindLabel: "Build daemon"))
        XCTAssertFalse(LeftoverClassifier.canBeServer(kindLabel: "Debugger"))
    }

    func testOnlyBuildDaemonsGetAReasonNote() {
        XCTAssertNotNil(LeftoverClassifier.reasonNote(kindLabel: "Build daemon"))
        XCTAssertNil(LeftoverClassifier.reasonNote(kindLabel: "Language server"))
        XCTAssertNil(LeftoverClassifier.reasonNote(kindLabel: "Dev server"))
    }
}

final class LanguageLeftoverEngineTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 2_000_000)
    private let hour: TimeInterval = 3_600

    private func run(_ engine: inout LeftoverEngine, _ procs: [ProcInfo], at offset: TimeInterval,
                     sockets: [Int32: SocketSnapshot] = [:]) -> [Leftover] {
        engine.update(procs: procs, sockets: sockets, idleThreshold: hour, ownPid: 999, now: t0.addingTimeInterval(offset))
    }

    func testLanguageServerWithItsEditorAliveIsNotALeftover() {
        var engine = LeftoverEngine()
        let editor = langProc(5, 1, "Cursor", path: "/Applications/Cursor.app/Contents/MacOS/Cursor", kind: nil)
        let gopls = langProc(10, 5, "gopls", path: "/Users/me/go/bin/gopls", cmd: "gopls serve", kind: "Language server")
        XCTAssertTrue(run(&engine, [editor, gopls], at: 0).isEmpty)
        XCTAssertTrue(run(&engine, [editor, gopls], at: 5 * hour).isEmpty)
    }

    func testLanguageServerBecomesALeftoverOnlyWhenTheEditorIsGoneAndItIsIdle() {
        var engine = LeftoverEngine()
        let gopls = langProc(10, 1, "gopls", path: "/Users/me/go/bin/gopls", cmd: "gopls serve", kind: "Language server")
        // Editor gone (parent is launchd) but not idle yet: listed as recently orphaned, not stale.
        var result = run(&engine, [gopls], at: 0)
        XCTAssertEqual(result.count, 1)
        XCTAssertFalse(result[0].isIdle)
        XCTAssertEqual(result[0].kindLabel, "Language server")
        // Quiet for over an hour: stale.
        result = run(&engine, [gopls], at: 61 * 60)
        XCTAssertTrue(result[0].isIdle)
        XCTAssertEqual(result[0].reasonText, "What started it has closed · quiet for 1h 1m")
        // It woke up: the idle clock restarts.
        var busy = gopls
        busy.cpuNanos += 1_000
        XCTAssertFalse(run(&engine, [busy], at: 62 * 60)[0].isIdle)
    }

    func testBuildDaemonReasonSaysTheNextBuildIsSlower() {
        var engine = LeftoverEngine()
        let daemon = langProc(10, 1, "java", path: "/usr/bin/java",
                              cmd: "java org.gradle.launcher.daemon.bootstrap.GradleDaemon 8.5", kind: "Build daemon")
        _ = run(&engine, [daemon], at: 0)
        let result = run(&engine, [daemon], at: 2 * hour)
        XCTAssertEqual(result.count, 1)
        XCTAssertTrue(result[0].isIdle)
        XCTAssertEqual(result[0].reasonText,
                       "What started it has closed · quiet for 2h 0m · stopping it only makes the next build start a little slower")
    }

    func testGuardsStillProtectNewKinds() {
        var engine = LeftoverEngine()
        let tmux = langProc(8, 1, "tmux", path: "/opt/homebrew/bin/tmux", kind: nil)
        let server = langProc(10, 8, "api", path: "/var/folders/x/T/go-build1/b001/exe/api", kind: "Dev server")
        _ = run(&engine, [tmux, server], at: 0)
        XCTAssertTrue(run(&engine, [tmux, server], at: 5 * hour).isEmpty)

        // A supervisor above a Rust dev server.
        var engine2 = LeftoverEngine()
        let pm2 = langProc(7, 1, "pm2", path: "/usr/local/bin/pm2", kind: nil)
        let rust = langProc(11, 7, "myapp", path: "/Users/me/code/myapp/target/debug/myapp", kind: "Dev server")
        _ = run(&engine2, [pm2, rust], at: 0)
        XCTAssertTrue(run(&engine2, [pm2, rust], at: 5 * hour).isEmpty)

        // A container-related path stays protected.
        var engine3 = LeftoverEngine()
        let docker = langProc(12, 1, "api", path: "/Applications/Docker.app/Contents/Resources/bin/api", kind: "Dev server")
        _ = run(&engine3, [docker], at: 0)
        XCTAssertTrue(run(&engine3, [docker], at: 5 * hour).isEmpty)
    }

    func testGoDevServerWithItsTerminalAliveIsNotALeftover() {
        var engine = LeftoverEngine()
        let shell = langProc(9, 1, "zsh", path: "/bin/zsh", kind: nil)
        let goRun = langProc(10, 9, "go", path: "/usr/local/go/bin/go", cmd: "go run ./cmd/api", kind: "Dev server")
        XCTAssertTrue(run(&engine, [shell, goRun], at: 0).isEmpty)
        XCTAssertTrue(run(&engine, [shell, goRun], at: 4 * hour).isEmpty)
    }
}
