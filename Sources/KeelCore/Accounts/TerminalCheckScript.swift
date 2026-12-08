// TerminalCheckScript.swift
// Layer: KeelCore / Accounts (the script text and its install; the line that runs it is TerminalCommandRules).
// What a terminal opened by "Open terminal as" prints about itself, as a small script Keel installs, so the line Keel
// TYPES into the new shell stays short. A shell that is still starting keeps at most 1,024 typed bytes of a line
// (the terminal's line buffer) and drops the rest: a long typed line could end inside a quote and run nothing.
//
// The script runs as a child of the new shell, so it sees what the shell EXPORTS: CLAUDE_CONFIG_DIR, CODEX_HOME and
// the credential variables, exactly what `claude` and `codex` will see. It prints, in this order:
//   - "Keel: this terminal uses Personal. Claude Code here reads ~/.claude-personal, signed in as me@x.com." (and that
//     another account shares the login), when CLAUDE_CONFIG_DIR is the account's value;
//   - each credential variable that is set, by NAME only (never its value);
//   - a `claude` on the PATH that is a shell script setting CLAUDE_CONFIG_DIR itself;
//   - CODEX_HOME not the account's value;
//   - CLAUDE_CONFIG_DIR not the account's value (last, so the person reads it last).
// An alias or function named `claude` lives only inside the shell, so that check stays in the typed line (zsh, bash).
// The script never writes anything, never reads a file but the first line and text of a `claude` script on the PATH,
// and never talks to the network. It always exits 0.
import Foundation

public enum TerminalCheckScript {

    public static let name = "keel-terminal.sh"

    /// The variables that make every account use one credential (`AccountEnvironmentRules.overridingNames`).
    static var credentialNames: String { AccountEnvironmentRules.overridingNames.joined(separator: " ") }

    /// Arguments: label, CLAUDE_CONFIG_DIR wanted ("" = unset), CODEX_HOME wanted ("" = unset), the folder as shown,
    /// the login's email ("" = unknown), the shared-login sentence ("" = none).
    public static var body: String {
        #"""
#!/bin/sh
# Keel: what a terminal opened by "Open terminal as" prints about the account it uses. Reads the exported variables
# only; prints names, never values; writes nothing; no network. Always exits 0.
label="$1"
want_claude="$2"
want_codex="$3"
folder="$4"
email="$5"
shared="$6"
claude_ok=""
[ "${CLAUDE_CONFIG_DIR-}" = "$want_claude" ] && claude_ok=1
if [ -n "$claude_ok" ]; then
  line="Keel: this terminal uses $label. Claude Code here reads $folder"
  if [ -n "$email" ]; then line="$line, signed in as $email."; else line="$line."; fi
  [ -z "$shared" ] || line="$line $shared"
  printf '%s\n' "$line"
fi
for v in \#(credentialNames); do
  if [ -n "$(printenv "$v" 2>/dev/null)" ]; then
    printf '%s\n' "Keel: $v is set in this terminal, so Claude Code uses it instead of $label's sign-in."
  fi
done
p=$(command -v claude 2>/dev/null)
case "$p" in
  /*)
    if head -n 1 "$p" 2>/dev/null | grep -Eq '^#!.*[/ ](ba|z|da|k)?sh( |$)' && grep -q CLAUDE_CONFIG_DIR "$p" 2>/dev/null; then
      printf '%s\n' "Keel: the claude command on your PATH is a script that sets CLAUDE_CONFIG_DIR itself, so it may not use $label."
    fi ;;
esac
if [ "${CODEX_HOME-}" != "$want_codex" ]; then
  printf '%s\n' "Keel: CODEX_HOME in this terminal is not ${want_codex:-empty}, so codex here would not use $label."
fi
if [ -z "$claude_ok" ]; then
  printf '%s\n' "Keel: CLAUDE_CONFIG_DIR in this terminal is not ${want_claude:-empty}, so claude here would not use $label. Something in your shell setup changed it; close this window and try again from Keel."
fi
exit 0
"""#
    }

    /// Writes the script into `binDir` (0755) when it is missing or different. Throws when it cannot be written.
    public static func install(binDir: String, fileManager fm: FileManager = .default) throws {
        let path = binDir + "/" + name
        if let current = fm.contents(atPath: path), current == Data(body.utf8) { return }
        try fm.createDirectory(atPath: binDir, withIntermediateDirectories: true)
        try body.write(toFile: path, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
    }
}
