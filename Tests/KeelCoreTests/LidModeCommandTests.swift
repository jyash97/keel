// LidModeCommandTests.swift
// Unit tests for LidModeCommand: the constant root script, the validated command around it, the
// quoting, and the AppleScript wrapper. These tests check the TEXT; the script itself was also run in a
// shell (Apple's bash 3.2 as sh, and dash) with stand-ins for `pmset`, `notifyutil` and `ioreg` (see
// the fix log).
import XCTest
@testable import KeelCore

final class LidModeCommandTests: XCTestCase {
    private let home = "/Users/yash"
    private let now = 1_792_481_000
    private var request: String { return LidModeCommand.requestPath(home: home) }

    private func build(deadline: Int = 1_792_500_000, floor: Int = 25, pid: Int = 4242, start: Int = 1_792_480_000,
                       path: String? = nil, home: String? = nil, now: Int? = nil) -> String? {
        let h = home ?? self.home
        return LidModeCommand.build(deadline: deadline, batteryFloor: floor, keelPid: pid, keelStart: start,
                                    requestPath: path ?? LidModeCommand.requestPath(home: h),
                                    home: h, now: now ?? self.now)
    }

    /// Undoes shellQuote for one quoted word: the text between single quotes, with \' for a quote.
    private func unquote(_ text: String) -> String? {
        var result = ""
        var inQuote = false
        var iterator = text.makeIterator()
        while let c = iterator.next() {
            if inQuote {
                if c == "'" { inQuote = false } else { result.append(c) }
            } else if c == "'" {
                inQuote = true
            } else if c == "\\" {
                guard let next = iterator.next() else { return nil }
                result.append(next)
            } else {
                return nil
            }
        }
        return inQuote ? nil : result
    }

    // MARK: - The command

    func testTheCommandIsTheQuotedScriptFollowedByOnlyTheValidatedValues() {
        let command = build()
        let expectedHead = "/usr/bin/env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C /bin/sh -c "
            + LidModeCommand.shellQuote(LidModeCommand.script)
        let expectedTail = " keel-lid-watch 1792500000 25 4242 1792480000 '/Users/yash/Library/Application Support/Keel/lid-awake/request'"
        XCTAssertEqual(command, expectedHead + expectedTail)
    }

    func testTheRootShellStartsWithACleanEnvironment() {
        let command = build() ?? ""
        XCTAssertTrue(command.hasPrefix("/usr/bin/env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C /bin/sh -c '"))
        // $0 stays the watchdog's name, which the busy check looks for in `ps`.
        XCTAssertTrue(command.contains("' keel-lid-watch 1792500000 "))
        XCTAssertEqual(LidModeCommand.environmentPrefix,
                       ["/usr/bin/env", "-i", "PATH=/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL=C"])
    }

    func testTheQuotedScriptGivesBackTheConstantScriptExactly() {
        let quoted = LidModeCommand.shellQuote(LidModeCommand.script)
        XCTAssertEqual(unquote(quoted), LidModeCommand.script)
    }

    func testAPathWithASingleQuoteIsEscapedAndGivesBackTheSamePath() {
        let oddHome = "/Users/o'brien"
        let path = LidModeCommand.requestPath(home: oddHome)
        guard let command = LidModeCommand.build(deadline: 1_792_500_000, batteryFloor: 25, keelPid: 4242,
                                                 keelStart: 1_792_480_000, requestPath: path, home: oddHome,
                                                 now: now) else {
            XCTFail("a quote in the home folder is escaped, not refused")
            return
        }
        let quotedPath = LidModeCommand.shellQuote(path)
        XCTAssertTrue(command.hasSuffix(" " + quotedPath))
        XCTAssertEqual(quotedPath, "'/Users/o'\\''brien/Library/Application Support/Keel/lid-awake/request'")
        XCTAssertEqual(unquote(quotedPath), path)
    }

    func testShellQuoteHandlesQuotesSpacesAndDollars() {
        XCTAssertEqual(LidModeCommand.shellQuote("a'b"), "'a'\\''b'")
        XCTAssertEqual(LidModeCommand.shellQuote("a b $(x) `y` \"z\" \\"), "'a b $(x) `y` \"z\" \\'")
        XCTAssertEqual(LidModeCommand.shellQuote(""), "''")
        XCTAssertEqual(unquote(LidModeCommand.shellQuote("it's $HOME; rm -rf /")), "it's $HOME; rm -rf /")
    }

    func testTheCommandHasNoNewlineAndNoNul() {
        let command = build() ?? ""
        XCTAssertFalse(command.isEmpty)
        XCTAssertFalse(command.contains("\n"))
        XCTAssertFalse(command.contains("\r"))
        XCTAssertFalse(command.unicodeScalars.contains(where: { $0.value == 0 }))
    }

    // MARK: - Validation

    func testTheBatteryFloorMustBeTenThroughEighty() {
        XCTAssertNil(build(floor: 9))
        XCTAssertNotNil(build(floor: 10))
        XCTAssertNotNil(build(floor: 80))
        XCTAssertNil(build(floor: 81))
        XCTAssertNil(build(floor: -1))
    }

    func testThePidMustBeAPlausibleProcess() {
        XCTAssertNil(build(pid: 0))
        XCTAssertNil(build(pid: 1))
        XCTAssertNil(build(pid: -4))
        XCTAssertNotNil(build(pid: 2))
        XCTAssertNil(build(pid: 1_000_000))
    }

    func testTheStartTimeMustBeInThePast() {
        XCTAssertNil(build(start: 0))
        XCTAssertNil(build(start: 100))
        XCTAssertNil(build(start: now + 1))
        XCTAssertNotNil(build(start: now))
    }

    func testTheDeadlineMustBeAheadAndAtMostEightHours() {
        XCTAssertNil(build(deadline: now))
        XCTAssertNil(build(deadline: now - 1))
        XCTAssertNotNil(build(deadline: now + 1))
        XCTAssertNotNil(build(deadline: now + 8 * 3_600))
        XCTAssertNil(build(deadline: now + 8 * 3_600 + 1))
    }

    func testThePathMustBeExactlyTheRequestFileUnderTheHome() {
        XCTAssertNotNil(build(path: request))
        XCTAssertNil(build(path: "/etc/passwd"))
        XCTAssertNil(build(path: "/Users/other/Library/Application Support/Keel/lid-awake/request"))
        XCTAssertNil(build(path: request + "x"))
        XCTAssertNil(build(path: "/Users/yash/../root/Library/Application Support/Keel/lid-awake/request"))
        XCTAssertNil(build(path: ""))
    }

    func testAPathWithANewlineNulOrOtherControlCharacterIsRefused() {
        XCTAssertNil(build(path: request + "\n"))
        XCTAssertNil(build(path: "/Users/yash/Library/Application Support/Keel/lid-awake/req\nuest"))
        XCTAssertNil(build(path: request + "\u{0}"))
        XCTAssertNil(build(path: request + "\r"))
        XCTAssertNil(build(path: request + "\t"))
        // The same for a home folder that holds one.
        XCTAssertNil(build(path: nil, home: "/Users/ya\nsh"))
        XCTAssertNil(build(path: nil, home: "/Users/ya\u{0}sh"))
    }

    func testTheHomeMustBeAnAbsoluteFolderWithoutATrailingSlash() {
        XCTAssertNil(build(path: nil, home: ""))
        XCTAssertNil(build(path: nil, home: "/"))
        XCTAssertNil(build(path: nil, home: "Users/yash"))
        XCTAssertNil(build(path: nil, home: "/Users/yash/"))
    }

    func testAPathWithADoubleQuoteIsKeptAsDataAndEscapedByTheAppleScriptLayer() {
        let oddHome = "/Users/say \"hi\""
        guard let command = build(path: nil, home: oddHome) else {
            XCTFail("a double quote is data, not a reason to refuse")
            return
        }
        XCTAssertTrue(command.hasSuffix(" '/Users/say \"hi\"/Library/Application Support/Keel/lid-awake/request'"))
        guard let script = LidModeCommand.appleScript(command: command, prompt: nil) else {
            XCTFail("no control characters, so it can be wrapped")
            return
        }
        XCTAssertTrue(script.contains("say \\\"hi\\\""))
    }

    // MARK: - The constant script

    func testTheScriptIsOneLineOfPlainText() {
        let script = LidModeCommand.script
        XCTAssertFalse(script.isEmpty)
        XCTAssertFalse(script.contains("\n"))
        XCTAssertFalse(script.contains("\r"))
        XCTAssertFalse(script.unicodeScalars.contains(where: { $0.value == 0 || $0.value > 0x7E }))
    }

    func testTheScriptHasNoPlaceholdersAndRunsNoFileOrDownload() {
        let script = LidModeCommand.script
        for forbidden in ["\\(", "%@", "{{", "eval ", "`", "<<", "curl", "wget", "source ", "bash ", "osascript", "sudo"] {
            XCTAssertFalse(script.contains(forbidden), "the script must not contain \(forbidden)")
        }
        // It reads its inputs only as positional parameters.
        XCTAssertTrue(script.contains("D=$1; F=$2; P=$3; T=$4; R=$5;"))
    }

    func testTheScriptChecksItsNumbersAndTheRequestFileBeforeChangingAnything() {
        let script = LidModeCommand.script
        let validate = script.range(of: "*[!0-9]*) exit 2")
        let requestCheck = script.range(of: "[ -e \"$R\" ] || exit 3")
        let keelCheck = script.range(of: "|| exit 4")
        let change = script.range(of: "disablesleep 1")
        XCTAssertNotNil(validate)
        XCTAssertNotNil(requestCheck)
        XCTAssertNotNil(keelCheck)
        XCTAssertNotNil(change)
        if let v = validate, let r = requestCheck, let t = keelCheck, let c = change {
            XCTAssertTrue(v.lowerBound < c.lowerBound)
            XCTAssertTrue(r.lowerBound < c.lowerBound)
            XCTAssertTrue(t.lowerBound < c.lowerBound)
        }
    }

    func testTheScriptContainsEveryStopCondition() {
        let script = LidModeCommand.script
        // the deadline has passed
        XCTAssertTrue(script.contains("[ \"$N0\" -lt \"$D\" ] || return 0"))
        // the 8 hour hard cap from its own start
        XCTAssertTrue(script.contains("[ \"$N0\" -lt $((S0+28800)) ] || return 0"))
        XCTAssertEqual(LidModeCommand.hardCapSeconds, 28_800)
        // the request file no longer exists
        XCTAssertTrue(script.contains("[ -e \"$R\" ] || return 0"))
        // Keel's pid is gone, or now belongs to another process (start time compared)
        XCTAssertTrue(script.contains("kill -0 \"$P\" 2>/dev/null || return 0"))
        XCTAssertTrue(script.contains("ps -o lstart= -p \"$P\""))
        // ...and the recorded start time is formatted again on every pass, so a time-zone change
        // between two passes cannot make the same start time look different (U10)
        XCTAssertTrue(script.contains(#"[ "$(G)" = "$(/bin/date -r "$T" '+%a %b %e %H:%M:%S %Y' 2>/dev/null | N)" ] || return 0"#))
        XCTAssertFalse(script.contains("[ \"$(G)\" = \"$W\" ] || return 0"))
        // on battery power, the battery is at or below the floor (parsed from pmset -g batt)
        XCTAssertTrue(script.contains("/usr/bin/pmset -g batt"))
        XCTAssertTrue(script.contains("[ \"$PC\" -gt \"$F\" ] || return 0"))
        XCTAssertFalse(script.contains("-ge \"$F\""))
        // thermal pressure, Intel: the number after "Thermal Warning Level" above 0, or CPU_Speed_Limit under 100
        XCTAssertTrue(script.contains("/usr/bin/pmset -g therm"))
        XCTAssertTrue(script.contains("'/Thermal Warning Level/ {print $NF; exit}'"))
        XCTAssertTrue(script.contains("[ \"$TL\" -eq 0 ] || return 0"))
        XCTAssertFalse(script.contains("hermal\\ [Ww]arning"))
        XCTAssertTrue(script.contains("CPU_Speed_Limit"))
        XCTAssertTrue(script.contains("[ \"$C\" -ge 100 ] || return 0"))
        // thermal pressure, every Mac (Apple silicon prints no level in pmset -g therm): heavy or worse
        XCTAssertTrue(script.contains("/usr/bin/notifyutil -g com.apple.system.thermalpressurelevel"))
        XCTAssertTrue(script.contains("[ \"$TP\" -lt 2 ] || return 0"))
        // it looks every 20 seconds, and TERM can act at once (sleep in the background, then wait)
        XCTAssertTrue(script.contains("/bin/sleep 20 & wait $!; done; }"))
        XCTAssertFalse(script.contains("/bin/sleep 20;"))
        XCTAssertEqual(LidModeCommand.checkSeconds, 20)
    }

    func testTheLoopTouchesThePidFileEveryPassAndNeverCreatesIt() {
        let script = LidModeCommand.script
        XCTAssertTrue(script.contains(#"/usr/bin/touch -c "$PF"; /bin/sleep 20"#))
        XCTAssertFalse(script.contains("touch \"$PF\""))
    }

    func testEveryWayOutRestoresSleep() {
        let script = LidModeCommand.script
        // The traps run `pmset -a disablesleep 0` on EXIT, INT and TERM (before sleep is turned off), and
        // then U, which removes the startup plist only after pmset -g reads SleepDisabled 0...
        XCTAssertTrue(script.contains(#"trap "/usr/bin/pmset -a disablesleep 0 >/dev/null 2>&1; U" EXIT;"#))
        XCTAssertTrue(script.contains(#"trap "/usr/bin/pmset -a disablesleep 0 >/dev/null 2>&1; U; exit 1" INT TERM;"#))
        // ...and the detached watchdog has its own EXIT handler X: sleep back on, U, and the pid file is
        // removed only when it still names this watchdog (a newer watchdog's file is kept).
        XCTAssertTrue(script.contains(#"X() { /usr/bin/pmset -a disablesleep 0 >/dev/null 2>&1; U; [ "$(/bin/cat "$PF" 2>/dev/null)" = "$ME" ] && /bin/rm -f "$PF"; }; trap X EXIT; trap "exit 1" INT TERM;"#))
        XCTAssertTrue(script.contains(#"ME=$(exec /bin/sh -c 'echo $PPID');"#))
        XCTAssertFalse(script.contains("rm -f $PF"))
        // The first trap comes before the command that turns sleep off.
        let firstTrap = script.range(of: "trap \"/usr/bin/pmset -a disablesleep 0")
        let sleepOff = script.range(of: "/usr/bin/pmset -a disablesleep 1")
        XCTAssertNotNil(firstTrap)
        XCTAssertNotNil(sleepOff)
        if let t = firstTrap, let s = sleepOff {
            XCTAssertTrue(t.lowerBound < s.lowerBound)
        }
        // Sleep is turned off exactly once, and it is read back: pmset can print a failure and exit 0, so
        // the script exits 6 (the trap restores) unless `pmset -g` shows SleepDisabled 1.
        XCTAssertEqual(script.components(separatedBy: "disablesleep 1").count - 1, 1)
        XCTAssertTrue(script.contains(#"/usr/bin/pmset -a disablesleep 1; /usr/bin/pmset -g 2>/dev/null | /usr/bin/grep -q 'SleepDisabled[[:space:]]*1' || exit 6;"#))
        XCTAssertFalse(script.contains("disablesleep 1 || exit 6"))
        // The starter only lets go of the trap after the watchdog is running and its pid is written.
        XCTAssertTrue(script.contains("echo $! > \"$PF\" || { kill $!; exit 7; }; trap - EXIT INT TERM; exit 0"))
    }

    func testTheWatchdogDetachesSoTheAdminCallReturns() {
        let script = LidModeCommand.script
        XCTAssertTrue(script.contains("</dev/null >/dev/null 2>&1 &"))
        XCTAssertTrue(script.contains("trap \"\" HUP;"))
        XCTAssertTrue(script.contains("keel-lid-watch"))
        XCTAssertEqual(LidModeCommand.watchdogName, "keel-lid-watch")
    }

    func testTheScriptKeepsOnlyOneWatchdogAndSaysSo() {
        let script = LidModeCommand.script
        XCTAssertTrue(script.contains("PF=/var/run/keel-lid-awake.pid"))
        XCTAssertEqual(LidModeCommand.pidFilePath, "/var/run/keel-lid-awake.pid")
        // A live watchdog makes the script exit 5 (changing nothing), not 0, so Keel does not think its
        // own request started a run.
        XCTAssertTrue(script.contains("grep -q keel-lid-watch; then exit 5; fi"))
        XCTAssertFalse(script.contains("keel-lid-watch; then exit 0; fi"))
    }

    // MARK: - The startup file (U1, option b)

    func testTheStartupPlistIsAConstantLiteralInTheScript() {
        let script = LidModeCommand.script
        let expected = #"{ printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' '<plist version="1.0"><dict>' '<key>Label</key><string>app.keel.lid-restore</string>' '<key>ProgramArguments</key><array><string>/usr/bin/pmset</string><string>-a</string><string>disablesleep</string><string>0</string></array>' '<key>RunAtLoad</key><true/>' '</dict></plist>' > "$LT" &&"#
        XCTAssertTrue(script.contains(expected))
        // Between `printf '%s\n'` and the redirection there is no `$`: no variable reaches the plist text.
        guard let start = script.range(of: #"printf '%s\n'"#), let end = script.range(of: #"> "$LT" &&"#) else {
            XCTFail("the plist writer was not found")
            return
        }
        XCTAssertTrue(start.upperBound < end.lowerBound)
        let literal = String(script[start.upperBound..<end.lowerBound])
        XCTAssertFalse(literal.contains("$"))
        XCTAssertFalse(literal.contains("`"))
        XCTAssertFalse(literal.contains("\\"))
        // It runs one constant command at startup and nothing else.
        XCTAssertTrue(literal.contains("<key>RunAtLoad</key><true/>"))
        XCTAssertEqual(literal.components(separatedBy: "<string>").count - 1, 5)
    }

    func testTheStartupPlistIsWrittenSafelyAndAtomically() {
        let script = LidModeCommand.script
        XCTAssertTrue(script.contains("LD=/Library/LaunchDaemons; LP=$LD/app.keel.lid-restore.plist;"))
        // Only a real folder (not a symlink) owned by root that group and others cannot write.
        XCTAssertTrue(script.contains(#"[ -d "$LD" ] && [ ! -L "$LD" ] || return 1;"#))
        XCTAssertTrue(script.contains(#"case "$(/usr/bin/stat -f '%u %Sp' "$LD" 2>/dev/null)" in '0 d'????[!w]??[!w]?) ;; *) return 1;; esac;"#))
        // A private temporary file in the same folder, then chown, chmod 0644 and an atomic rename.
        XCTAssertTrue(script.contains(#"LT=$(/usr/bin/mktemp "$LD/.app.keel.lid-restore.XXXXXX") || return 1;"#))
        XCTAssertTrue(script.contains(#"/usr/sbin/chown root:wheel "$LT" && /bin/chmod 0644 "$LT" && /bin/mv -f "$LT" "$LP"; } || { /bin/rm -f "$LT"; return 1; }; };"#))
        XCTAssertEqual(LidModeCommand.restorePlistPath, "/Library/LaunchDaemons/app.keel.lid-restore.plist")
    }

    func testThePlistIsWrittenBeforeSleepIsTouchedAndAFailureStopsTheScript() {
        let script = LidModeCommand.script
        let writer = script.range(of: "I || exit 8;")
        let firstTrap = script.range(of: "trap \"/usr/bin/pmset -a disablesleep 0")
        let sleepOff = script.range(of: "/usr/bin/pmset -a disablesleep 1")
        let busy = script.range(of: "then exit 5; fi")
        XCTAssertNotNil(writer)
        if let w = writer, let s = sleepOff, let t = firstTrap, let b = busy {
            XCTAssertTrue(w.lowerBound < s.lowerBound)
            XCTAssertTrue(w.lowerBound < t.lowerBound)
            // After the busy check: a busy start never touches the running watchdog's plist.
            XCTAssertTrue(b.lowerBound < w.lowerBound)
        } else {
            XCTFail("the plist writer, the traps, the busy check or the sleep command is missing")
        }
    }

    func testTheStartupPlistIsRemovedOnlyAfterSleepReadsBackOn() {
        let script = LidModeCommand.script
        XCTAssertTrue(script.contains(#"U() { /usr/bin/pmset -g 2>/dev/null | /usr/bin/grep -q 'SleepDisabled[[:space:]]*0' && /bin/rm -f "$LP" "$OP"; };"#))
        // U runs in both starter traps and in the watchdog's EXIT handler X.
        XCTAssertEqual(script.components(separatedBy: "disablesleep 0 >/dev/null 2>&1; U").count - 1, 3)
    }

    func testAfterANormalEndTheClosedLidMacIsPutToSleepOnlyWhenMacOSWould() {
        let script = LidModeCommand.script
        let sleepNow = script.range(of: "/usr/bin/pmset sleepnow")
        let restore = script.range(of: "L; /usr/bin/pmset -a disablesleep 0 >/dev/null 2>&1;")
        XCTAssertNotNil(sleepNow)
        XCTAssertNotNil(restore)
        if let n = sleepNow, let r = restore {
            XCTAssertTrue(r.lowerBound < n.lowerBound, "sleepnow only after disablesleep 0")
        }
        XCTAssertTrue(script.contains(#"K=$(/usr/sbin/ioreg -r -k AppleClamshellState -d 1 2>/dev/null);"#))
        XCTAssertTrue(script.contains(#"*'"AppleClamshellState" = Yes'*)"#))
        XCTAssertTrue(script.contains(#"*'"AppleClamshellCausesSleep" = Yes'*)"#))
        // Once, in the normal path after the loop; the INT and TERM traps never sleep the Mac.
        XCTAssertEqual(script.components(separatedBy: "sleepnow").count - 1, 1)
    }

    func testTheScriptUsesFullPathsForEveryProgram() {
        let script = LidModeCommand.script
        XCTAssertTrue(script.hasPrefix("PATH=/usr/bin:/bin:/usr/sbin:/sbin; export PATH;"))
        XCTAssertTrue(script.contains("/usr/bin/pmset"))
        XCTAssertFalse(script.contains(" pmset "))
    }

    // MARK: - The restore command

    func testTheRestoreCommandIsAFixedConstant() {
        // It turns sleep back on and removes the startup file of a run; nothing else, and no variable.
        XCTAssertEqual(LidModeCommand.restoreCommand,
                       "/usr/bin/pmset -a disablesleep 0; /bin/rm -f /Library/LaunchDaemons/app.tend.lid-restore.plist /Library/LaunchDaemons/app.keel.lid-restore.plist")
        XCTAssertFalse(LidModeCommand.restoreCommand.contains("$"))
    }

    // MARK: - Files an older Tend run may have left (before v0.9.0)

    func testTheScriptAlsoClearsTheOldNames() {
        let script = LidModeCommand.script
        XCTAssertTrue(script.contains("OF=/var/run/tend-lid-awake.pid"))
        XCTAssertTrue(script.contains("OP=$LD/app.tend.lid-restore.plist"))
        XCTAssertTrue(script.contains("\"$LP\" \"$OP\""), "undo removes both plists")
    }

    // MARK: - The AppleScript wrapper

    func testTheAppleScriptIsOneStatementWithThePromptAndNoTimeoutWrapper() {
        let script = LidModeCommand.appleScript(command: "/usr/bin/pmset -a disablesleep 0",
                                                prompt: LidModeCommand.restorePrompt)
        XCTAssertEqual(script, "do shell script \"/usr/bin/pmset -a disablesleep 0\" with administrator privileges with prompt \"Keel wants to turn normal sleep back on.\"")
        XCTAssertFalse(script?.contains("timeout") ?? true)
    }

    func testTheAppleScriptCanLeaveOutThePrompt() {
        let script = LidModeCommand.appleScript(command: "x", prompt: nil)
        XCTAssertEqual(script, "do shell script \"x\" with administrator privileges")
    }

    func testTheErrorNumberIsReadFromTheEndOfOsascriptsStderr() {
        XCTAssertEqual(LidModeCommand.appleScriptErrorNumber(fromStderr: "0:80: execution error: User canceled. (-128)\n"), -128)
        XCTAssertEqual(LidModeCommand.appleScriptErrorNumber(fromStderr: "execution error: The command exited with a non-zero status. (5)"), 5)
        XCTAssertEqual(LidModeCommand.appleScriptErrorNumber(fromStderr: "syntax error: A identifier can\u{2019}t go after this identifier. (-2740)  \n"), -2740)
        XCTAssertNil(LidModeCommand.appleScriptErrorNumber(fromStderr: ""))
        XCTAssertNil(LidModeCommand.appleScriptErrorNumber(fromStderr: "no number here"))
        XCTAssertNil(LidModeCommand.appleScriptErrorNumber(fromStderr: "a (not a number)"))
        XCTAssertNil(LidModeCommand.appleScriptErrorNumber(fromStderr: "()"))
        XCTAssertNil(LidModeCommand.appleScriptErrorNumber(fromStderr: "a (-128) trailing"))
    }

    func testTheAppleScriptEscapesBackslashesAndQuotes() {
        XCTAssertEqual(LidModeCommand.appleScriptEscape("a\\b\"c"), "a\\\\b\\\"c")
        // Backslash first: a backslash before a quote becomes \\ and \" (not \\\\ and a lost quote).
        XCTAssertEqual(LidModeCommand.appleScriptEscape("\\\""), "\\\\\\\"")
    }

    func testTheAppleScriptStringDecodesBackToTheOriginalCommand() throws {
        let command = try XCTUnwrap(build())
        let escaped = LidModeCommand.appleScriptEscape(command)
        // Decode like AppleScript does: \\ is a backslash and \" is a quote.
        var decoded = ""
        var iterator = escaped.makeIterator()
        while let c = iterator.next() {
            if c == "\\" {
                let next = try XCTUnwrap(iterator.next())
                XCTAssertTrue(next == "\\" || next == "\"", "only \\\\ and \\\" may appear")
                decoded.append(next)
            } else {
                XCTAssertNotEqual(c, "\"", "a bare double quote would end the AppleScript string")
                decoded.append(c)
            }
        }
        XCTAssertEqual(decoded, command)
    }

    func testTheAppleScriptRefusesACommandOrPromptWithAControlCharacter() {
        XCTAssertNil(LidModeCommand.appleScript(command: "a\nb", prompt: nil))
        XCTAssertNil(LidModeCommand.appleScript(command: "a\u{0}b", prompt: nil))
        XCTAssertNil(LidModeCommand.appleScript(command: "ok", prompt: "p\nq"))
    }

    func testTheWholeAppleScriptForTheRealCommandHasNoRawNewlineInsideTheString() throws {
        let command = try XCTUnwrap(build())
        let script = try XCTUnwrap(LidModeCommand.appleScript(command: command, prompt: LidModeCommand.prompt))
        let lines = script.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(script.hasPrefix("do shell script \"/usr/bin/env -i "))
        XCTAssertTrue(script.hasSuffix("\" with administrator privileges with prompt \"Keel wants to keep your Mac awake with the lid closed while agents work.\""))
    }
}
