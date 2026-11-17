// LidModeCommand.swift
// Layer: KeelCore / Awake / rules (pure: builds text, runs nothing).
// The command that Keel hands to macOS to run as root for lid-closed mode, and the AppleScript that
// wraps it. Safety rules, all enforced here and covered by tests:
//   - The root script is ONE constant compiled into the app (`script`). It is never read from a file,
//     so no file a user can write ever runs as root.
//   - The script text has no placeholders. The values it needs reach it as positional parameters
//     ($1 to $5) AFTER the quoted script: four validated whole numbers and one validated path in
//     single quotes. Nothing else is ever put into the command.
//   - The command starts with `/usr/bin/env -i` and a fixed PATH, so the root shell does not inherit
//     Keel's environment (SHELLOPTS, PS4, BASH_FUNC_*, ...). The process that runs the AppleScript has
//     a clean environment too (see PrivilegedRunner).
//   - Every way out of the script, and of the background loop, switches sleep back on
//     (`pmset -a disablesleep 0`): the loop's own end, an EXIT trap, and INT and TERM traps.
//   - Before it turns sleep off, the script writes ONE constant LaunchDaemon plist
//     (`/Library/LaunchDaemons/app.keel.lid-restore.plist`) that runs `pmset -a disablesleep 0` at the
//     next startup, so a crash, power loss or SIGKILL cannot leave sleep off across a restart. The plist
//     text is a literal in the script (no variable reaches it); it is written by root into a directory
//     that only root can write, atomically (mktemp, chown, chmod, mv); and a normal end removes it
//     once `pmset -g` reads SleepDisabled 0.
//
// Layers of quoting, from the inside out:
//   1. `script` is plain POSIX sh text (one line, no newline).
//   2. `build` wraps it as
//        /usr/bin/env -i PATH=... LC_ALL=C /bin/sh -c '<script, every ' written as '\''>' keel-lid-watch N N N N '<path>'
//   3. `appleScript` puts that whole command inside an AppleScript string: \ becomes \\ and " becomes \"
//      (AppleScript decodes them again before `do shell script` hands the text to /bin/sh).
import Foundation

public enum LidModeCommand {

    /// Where the watchdog writes its own pid. /var/run belongs to root, so only root can write it,
    /// and anyone can read it (Keel reads it to tell whether a watchdog is alive).
    public static let pidFilePath = "/var/run/keel-lid-awake.pid"

    /// Where a watchdog of Tend (before v0.9.0, when Keel was called Tend) wrote its pid. Only read, never
    /// written: a run that was started by the old app can still be alive for a few seconds after the first
    /// launch of Keel, and a new run must not start next to it.
    public static let legacyPidFilePath = "/var/run/tend-lid-awake.pid"   // old name, kept so files from Tend still load

    /// The name the watchdog runs under ($0 of the script). It shows in `ps`, which is how a live
    /// watchdog is told apart from some other process that reused the pid.
    public static let watchdogName = "keel-lid-watch"

    /// The one file a run adds to the system: a LaunchDaemon that turns sleep back on at the next
    /// startup. It exists only during a run (and after a run that did not end normally).
    public static let restorePlistPath = "/Library/LaunchDaemons/app.keel.lid-restore.plist"

    /// The startup file of a run that Tend (before v0.9.0) started. A crash could leave it behind, so
    /// Restore and the end of a Keel run remove it as well.
    public static let legacyRestorePlistPath = "/Library/LaunchDaemons/app.tend.lid-restore.plist"   // old name, kept so files from Tend still load

    /// The only command the "Restore normal sleep" button runs as root. A fixed constant: it turns
    /// sleep back on and removes the startup file (and the one an older Tend run may have left).
    public static let restoreCommand = "/usr/bin/pmset -a disablesleep 0; /bin/rm -f "
        + legacyRestorePlistPath + " " + restorePlistPath

    /// What the root shell runs with: no inherited environment, a fixed PATH and the C locale.
    public static let environmentPrefix = ["/usr/bin/env", "-i", "PATH=/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL=C"]

    /// The text under the macOS admin password prompt.
    public static let prompt = "Keel wants to keep your Mac awake with the lid closed while agents work."
    public static let restorePrompt = "Keel wants to turn normal sleep back on."

    /// A run never lasts longer than 8 hours from its start, whatever deadline is passed in.
    public static let hardCapSeconds = 8 * 3600

    /// How often the watchdog looks at its stop conditions.
    public static let checkSeconds = 20

    /// The root script, one fragment per line here and joined with spaces into a single line.
    /// Parameters: $1 deadline epoch, $2 battery floor, $3 Keel's pid, $4 Keel's start epoch,
    /// $5 the request file. Exit codes: 2 bad number, 3 no request file, 4 Keel not found,
    /// 5 a watchdog is already running (nothing changed), 6 sleep did not switch off (pmset -g does
    /// not read it back), 7 pid file not written, 8 the startup file could not be written safely
    /// (before sleep was touched); 0 started.
    /// Keep every fragment on ONE line as #"..."#: the shell test harness reads them line by line.
    static let scriptLines: [String] = [
        // A fixed PATH and C locale: the same text from `date` and `ps` below.
        #"PATH=/usr/bin:/bin:/usr/sbin:/sbin; export PATH; LC_ALL=C; export LC_ALL; umask 022;"#,
        // LD is the folder launchd reads at startup; LP is the one file this script may put there.
        #"D=$1; F=$2; P=$3; T=$4; R=$5; PF=/var/run/keel-lid-awake.pid; LD=/Library/LaunchDaemons; LP=$LD/app.keel.lid-restore.plist;"#,
        // OF and OP are the pid file and the startup file of a run that Tend (before v0.9.0) started. They are
        // only looked at: a live old watchdog blocks a new run (exit 5), and OP is removed with LP.
        #"OF=/var/run/tend-lid-awake.pid; OP=$LD/app.tend.lid-restore.plist;"#,   // old name, kept so files from Tend still load
        // The four numbers must be digits only; the request file must exist before anything changes.
        #"for v in "$D" "$F" "$P" "$T"; do case "$v" in ''|*[!0-9]*) exit 2;; esac; done;"#,
        #"[ -n "$R" ] && [ -e "$R" ] || exit 3;"#,
        // N squeezes spaces; G is the start time of the process with Keel's pid; W is the start time
        // recorded at launch, written the same way. A reused pid has another start time.
        #"N() { /usr/bin/tr -s ' ' | /usr/bin/sed 's/^ //;s/ $//'; };"#,
        #"G() { /bin/ps -o lstart= -p "$P" 2>/dev/null | N; };"#,
        #"W=$(/bin/date -r "$T" '+%a %b %e %H:%M:%S %Y' 2>/dev/null | N);"#,
        #"[ -n "$W" ] && [ "$(G)" = "$W" ] || exit 4;"#,
        // A live watchdog already runs: leave it alone (exit 5, nothing changed; Keel waits for it).
        #"if [ -f "$PF" ]; then O=$(/bin/cat "$PF" 2>/dev/null); case "$O" in ''|*[!0-9]*) ;; *) if kill -0 "$O" 2>/dev/null && /bin/ps -o command= -p "$O" 2>/dev/null | /usr/bin/grep -q keel-lid-watch; then exit 5; fi;; esac; fi;"#,
        // The same for a watchdog of the old Tend (another pid file, another name).
        #"if [ -f "$OF" ]; then O=$(/bin/cat "$OF" 2>/dev/null); case "$O" in ''|*[!0-9]*) ;; *) if kill -0 "$O" 2>/dev/null && /bin/ps -o command= -p "$O" 2>/dev/null | /usr/bin/grep -q tend-lid-watch; then exit 5; fi;; esac; fi;"#,   // old name, kept so files from Tend still load
        // The loop. It ends (return 0) on the first stop condition, in this order: the deadline has
        // passed; the 8 hour cap from its own start; the request file is gone; Keel's pid is gone or
        // now belongs to another process (start time compared in the same time zone as now, so a
        // time-zone change does not end the run); on battery power the battery is at or below the
        // floor (or its percent cannot be read); Intel: a thermal warning level above 0 or a CPU speed
        // limit under 100; any Mac: the system thermal pressure is heavy (2) or worse.
        #"L() { S0=$(/bin/date +%s); while :; do N0=$(/bin/date +%s);"#,
        #"[ "$N0" -lt "$D" ] || return 0;"#,
        #"[ "$N0" -lt $((S0+28800)) ] || return 0;"#,
        #"[ -e "$R" ] || return 0;"#,
        #"kill -0 "$P" 2>/dev/null || return 0;"#,
        #"[ "$(G)" = "$(/bin/date -r "$T" '+%a %b %e %H:%M:%S %Y' 2>/dev/null | N)" ] || return 0;"#,
        #"B=$(/usr/bin/pmset -g batt 2>/dev/null);"#,
        #"case "$B" in *Battery\ Power*) PC=${B%%\%*}; PC=${PC##*[!0-9]}; [ -n "$PC" ] && [ "$PC" -gt "$F" ] || return 0;; esac;"#,
        #"H=$(/usr/bin/pmset -g therm 2>/dev/null);"#,
        #"TL=$(printf %s "$H" | /usr/bin/awk '/Thermal Warning Level/ {print $NF; exit}'); case "$TL" in ''|*[!0-9]*) ;; *) [ "$TL" -eq 0 ] || return 0;; esac;"#,
        #"TP=$(/usr/bin/notifyutil -g com.apple.system.thermalpressurelevel 2>/dev/null); TP=${TP##* }; case "$TP" in ''|*[!0-9]*) ;; *) [ "$TP" -lt 2 ] || return 0;; esac;"#,
        #"C=$(printf %s "$H" | /usr/bin/awk '/CPU_Speed_Limit/ {print $NF; exit}');"#,
        #"case "$C" in ''|*[!0-9]*) ;; *) [ "$C" -ge 100 ] || return 0;; esac;"#,
        // The heartbeat: touch -c only updates the pid file's time (it never creates the file). Keel
        // reads that time to tell a live watchdog from a stuck one. `sleep & wait` lets TERM act at once.
        #"/usr/bin/touch -c "$PF"; /bin/sleep 20 & wait $!; done; };"#,
        // I writes the startup plist. It refuses unless LaunchDaemons is a real folder (not a symlink)
        // owned by root that nobody else can write, so only root can create, rename or replace
        // anything in it. The text is a constant; no variable reaches it. mktemp makes a root-owned
        // 0600 file in the same folder, then chown, chmod 0644 and mv (an atomic rename) put it in place.
        #"I() { [ -d "$LD" ] && [ ! -L "$LD" ] || return 1;"#,
        #"case "$(/usr/bin/stat -f '%u %Sp' "$LD" 2>/dev/null)" in '0 d'????[!w]??[!w]?) ;; *) return 1;; esac;"#,
        #"LT=$(/usr/bin/mktemp "$LD/.app.keel.lid-restore.XXXXXX") || return 1;"#,
        #"{ printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' '<plist version="1.0"><dict>' '<key>Label</key><string>app.keel.lid-restore</string>'"#,
        #"'<key>ProgramArguments</key><array><string>/usr/bin/pmset</string><string>-a</string><string>disablesleep</string><string>0</string></array>'"#,
        #"'<key>RunAtLoad</key><true/>' '</dict></plist>' > "$LT" && /usr/sbin/chown root:wheel "$LT" && /bin/chmod 0644 "$LT" && /bin/mv -f "$LT" "$LP"; } || { /bin/rm -f "$LT"; return 1; }; };"#,
        // U removes the startup plist (and an old Tend one), but only after `pmset -g` reads SleepDisabled 0. If the write did
        // not land, the plist stays and the next startup restores sleep.
        #"U() { /usr/bin/pmset -g 2>/dev/null | /usr/bin/grep -q 'SleepDisabled[[:space:]]*0' && /bin/rm -f "$LP" "$OP"; };"#,
        // The plist goes in before sleep is touched; if it cannot be written safely, nothing changed.
        #"I || exit 8;"#,
        // From here on, every exit restores sleep (EXIT, INT, TERM) until the loop is running.
        #"trap "/usr/bin/pmset -a disablesleep 0 >/dev/null 2>&1; U" EXIT;"#,
        #"trap "/usr/bin/pmset -a disablesleep 0 >/dev/null 2>&1; U; exit 1" INT TERM;"#,
        // Switch sleep off, then read it back: pmset can print a failure and still exit 0.
        #"/usr/bin/pmset -a disablesleep 1; /usr/bin/pmset -g 2>/dev/null | /usr/bin/grep -q 'SleepDisabled[[:space:]]*1' || exit 6;"#,
        // The detached watchdog: ignores HUP, no input, no output (so the admin call returns at once).
        // ME is its own pid ($PPID of a child that replaced itself with sh), so X removes the pid file
        // only when it still names this watchdog and not a newer one. X restores sleep however it ends.
        #"( trap "" HUP; ME=$(exec /bin/sh -c 'echo $PPID');"#,
        #"X() { /usr/bin/pmset -a disablesleep 0 >/dev/null 2>&1; U; [ "$(/bin/cat "$PF" 2>/dev/null)" = "$ME" ] && /bin/rm -f "$PF"; }; trap X EXIT; trap "exit 1" INT TERM;"#,
        // After a normal end: sleep back on. If the lid is closed and macOS would have slept on lid
        // close (no external display with power), sleep now: turning disablesleep off does not make
        // macOS look at the closed lid again. Never from the TERM trap (a shutdown).
        #"L; /usr/bin/pmset -a disablesleep 0 >/dev/null 2>&1;"#,
        #"K=$(/usr/sbin/ioreg -r -k AppleClamshellState -d 1 2>/dev/null);"#,
        #"case "$K" in *'"AppleClamshellState" = Yes'*) case "$K" in *'"AppleClamshellCausesSleep" = Yes'*) /usr/bin/pmset sleepnow >/dev/null 2>&1;; esac;; esac ) </dev/null >/dev/null 2>&1 &"#,
        #"echo $! > "$PF" || { kill $!; exit 7; };"#,
        // The watchdog owns sleep now: this shell may leave without restoring it.
        #"trap - EXIT INT TERM; exit 0"#
    ]

    /// The constant root script: a single line, no newline.
    public static let script: String = scriptLines.joined(separator: " ")

    // MARK: - The request file

    /// ~/Library/Application Support/Keel/lid-awake/request. The watchdog stops when it is gone.
    public static func requestPath(home: String) -> String {
        return home + "/Library/Application Support/Keel/lid-awake/request"
    }

    // MARK: - Building the command

    /// The command for `do shell script`, or nil when any value is out of range.
    /// - deadline: epoch seconds; after `now` and at most 8 hours after it.
    /// - batteryFloor: 10 through 80.
    /// - keelPid: Keel's own pid. keelStart: Keel's start time, epoch seconds (not after `now`).
    /// - requestPath: must be exactly `requestPath(home:)`, with no control character.
    /// - now: epoch seconds, used only to check the ranges.
    public static func build(deadline: Int, batteryFloor: Int, keelPid: Int, keelStart: Int,
                             requestPath: String, home: String, now: Int) -> String? {
        guard batteryFloor >= 10 && batteryFloor <= 80 else { return nil }
        guard keelPid >= 2 && keelPid <= 999_999 else { return nil }
        guard now > 0 else { return nil }
        guard keelStart >= 946_684_800 && keelStart <= now else { return nil }
        guard deadline > now && deadline <= now + hardCapSeconds else { return nil }
        guard isSafeRequestPath(requestPath, home: home) else { return nil }
        // env -i: the root shell starts with nothing from Keel's environment. $0 stays the watchdog's name.
        let parts: [String] = environmentPrefix + [
            "/bin/sh", "-c", shellQuote(script), watchdogName,
            String(deadline), String(batteryFloor), String(keelPid), String(keelStart),
            shellQuote(requestPath)
        ]
        return parts.joined(separator: " ")
    }

    /// True for the one path Keel uses, under a plain home folder: no newline, NUL or other control
    /// character, no ".." part, and exactly `requestPath(home:)`.
    public static func isSafeRequestPath(_ path: String, home: String) -> Bool {
        guard isPlainText(home), isPlainText(path) else { return false }
        guard home.hasPrefix("/"), home.count > 1, !home.hasSuffix("/") else { return false }
        guard path.hasPrefix(home + "/") else { return false }
        let parts = path.components(separatedBy: "/")
        if parts.contains("..") { return false }
        return path == requestPath(home: home)
    }

    /// Wraps text in single quotes for /bin/sh. Each single quote inside becomes '\'' (close the
    /// quote, a backslash-escaped quote, open it again).
    public static func shellQuote(_ text: String) -> String {
        return "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    // MARK: - The AppleScript around it

    /// The AppleScript that runs `command` as root after the macOS password prompt: one line,
    /// `do shell script "..." with administrator privileges [with prompt "..."]`. There is no
    /// `with timeout` wrapper: it only governs replies from other applications, not `do shell script`.
    /// - prompt: the line under the prompt; nil leaves the `with prompt` part out (a fallback in case
    ///   a macOS version does not accept it).
    /// Returns nil when the command or prompt holds a control character (so no raw newline can end up
    /// inside an AppleScript string).
    public static func appleScript(command: String, prompt: String?) -> String? {
        if hasControlCharacter(command) { return nil }
        var statement = "do shell script \"" + appleScriptEscape(command) + "\" with administrator privileges"
        if let text = prompt {
            if hasControlCharacter(text) { return nil }
            statement += " with prompt \"" + appleScriptEscape(text) + "\""
        }
        return statement
    }

    /// The error number at the end of what `osascript` prints to stderr, for example
    /// "execution error: User canceled. (-128)" gives -128, and a `do shell script` command that exits
    /// with status 5 gives 5. nil when the text does not end with "(number)".
    public static func appleScriptErrorNumber(fromStderr text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix(")"), let open = trimmed.lastIndex(of: "(") else { return nil }
        let inner = String(trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)])
        guard !inner.isEmpty, inner.count <= 8 else { return nil }
        return Int(inner)
    }

    /// Backslash first, then the double quote.
    public static func appleScriptEscape(_ text: String) -> String {
        return text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    // MARK: - Helpers

    private static func hasControlCharacter(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F { return true }
        }
        return false
    }

    private static func isPlainText(_ text: String) -> Bool {
        if text.isEmpty || text.utf8.count > 1024 { return false }
        return !hasControlCharacter(text)
    }
}
