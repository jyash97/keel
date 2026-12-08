// KeelScripts.swift
// Layer: KeelCore / Sessions / services (data).
// The small shell scripts Keel installs. They are written into ~/Library/Application Support/Keel/bin
// (the status line, hook and subagent scripts on every Connect, the guard when Session limits is turned on, the
// ask script when its setting is on):
//   - keel-statusline.sh as Claude Code's status line (it receives a JSON blob on stdin)
//   - keel-hook.sh for Claude Code hook events (it receives a JSON blob on stdin and the event name as $1)
//   - keel-guard.sh for the PreToolUse and UserPromptSubmit hooks of Claude Code AND Codex (v0.7.0,
//     Session limits): it reads Keel's guard files and, while one says "paused", stops the agent; while the
//     memory file is live it makes a tool call wait for memory to free up instead
//   - keel-ask.sh for the PermissionRequest hook of Claude Code AND Codex (v0.14.0, "Answer permission
//     prompts in Keel"): it hands the request to Keel through a small file and waits a short while for
//     Keel's answer (allow, deny or "ask me in the terminal"). It is written only when that setting is on
//   - keel-subagent.sh for SubagentStart, SubagentStop, PreToolUse, PostToolUse and PostToolUseFailure of Claude
//     Code, and SubagentStart and SubagentStop of Codex ("Tell me when a subagent may be stuck"): one small state file
//     per running subagent in Keel's own subagents folder. It is written on every Connect and refreshed on an
//     update like the hook script
// The first two only copy that JSON into small files that Keel reads (the status line script also prints
// a status line from it: your own, or Keel's when you have none). The guard only READS files. The ask
// script writes only inside Keel's own ask folder, and the subagent script only inside the subagents folder.
// None of them talks to the network.
// Raw string literals (#"""..."""#) are used so backslashes in the scripts are not interpreted by Swift.
import Foundation

public enum KeelScripts {

    public static let statusLineName = "keel-statusline.sh"
    public static let hookName = "keel-hook.sh"
    public static let guardName = "keel-guard.sh"
    public static let askName = "keel-ask.sh"
    public static let subagentName = "keel-subagent.sh"

    /// The names these scripts had before v0.9.0 (when Keel was called Tend). Old settings.json and
    /// hooks.json entries still point at them until the one-time migration rewrites the entries (see
    /// Migration/MigrationRules). Never written again.
    public static let legacyStatusLineName = "tend-statusline.sh"   // old name, kept so files from Tend still load
    public static let legacyHookName = "tend-hook.sh"   // old name, kept so files from Tend still load
    public static let legacyGuardName = "tend-guard.sh"   // old name, kept so files from Tend still load

    /// Old name for a new one, e.g. "tend-hook.sh" -> "keel-hook.sh". nil for any other name.
    public static func currentName(forLegacy name: String) -> String? {
        switch name {
        case legacyStatusLineName: return statusLineName
        case legacyHookName: return hookName
        case legacyGuardName: return guardName
        default: return nil
        }
    }

    /// A script's path as it goes into a hook or status line command (settings.json, hooks.json), quoted for the
    /// shell that runs the command (Claude Code: `sh -c`; Codex: the user's `$SHELL -lc`). Normally in double quotes,
    /// the form every Keel version wrote ("Application Support" has a space), so entries written before still match
    /// exactly. A path with a character that a shell still expands inside double quotes (`"`, `$`, a backtick, `\`,
    /// `!`) gets single quotes instead, inside which nothing is special: no part of a folder name can ever run as a
    /// command.
    public static func quotedPath(binDir: String, name: String) -> String {
        let path = binDir + "/" + name
        if !path.contains(where: { "\"$`\\!".contains($0) }) { return "\"" + path + "\"" }
        return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// The text of the script with this (new) name; nil for any other name.
    public static func body(forName name: String) -> String? {
        switch name {
        case statusLineName: return statusLine
        case hookName: return hook
        case guardName: return guardScript
        case askName: return askScript
        case subagentName: return subagentScript
        default: return nil
        }
    }

    /// The SHA-256 of every `statusLine` body a released Keel has installed, the current one included. At launch
    /// Keel rewrites keel-statusline.sh; a file that matches none of these was edited by someone, so a copy is kept
    /// first (ClaudeIntegration.keepEditedStatusLine). When `statusLine` changes, add the new body's hash here
    /// (`printf '%s' "<body>" | shasum -a 256`); a test checks that the current one is listed.
    public static let knownStatusLineSHA256: Set<String> = [
        "1d930b3068c2addf888fc31dc3d42684d43f5b80b63d9d7c9125952dacca2b5b",   // 0.10.0 to 2026-12-05
        "dffec90da8a6e53066076853c92bde8f2fe34fdbbade816df39c77a7d65da729",   // 2026-12-05
        "326f8e72b78449e04214d89a50cf1964d592f1770612187abd1d83315bb71ef6",   // the real-path lookup (2026-12-07)
        "80ed8906a64fe1eceb25fe3ab17b4a0fc28b318b1f45d1507442f88adc4895a6",   // Keel's own status line (2026-12-08)
    ]

    /// True when `data` is exactly a status line wrapper some Keel version wrote.
    public static func isKnownStatusLine(_ data: Data) -> Bool {
        knownStatusLineSHA256.contains(UserFileGuard.sha256Hex(data))
    }

    /// The status line wrapper. It saves the status JSON for Keel, then prints a line: the person's own status
    /// line (saved in `orig-statusline/` at Connect) when they had one, else Keel's own, so turning on "Show limits
    /// and status" never leaves an empty-looking status line. Keel's own line, parts with no value left out:
    /// `Work · Opus 4.5 · Worktree: fix-login · 5-hour: 82%, resets 4:10 pm · Week: 12% · Context used: 41%`
    /// (the account from `$KEEL_ACCOUNT`, the worktree from `worktree.name` or `workspace.git_worktree`, the reset time
    /// from 70% of the 5-hour limit). Without rate limits (an API key) the session's cost ends the line instead
    /// (`· $1.23`, left out at $0.00). Values are read with `/usr/bin/plutil` (no jq on macOS 13 and 14), with grep
    /// and sed when plutil is missing or cannot read the JSON. It always prints at least the model name and exits 0.
    /// Tested by running it: StatusLineOutputTests.
    public static let statusLine = #"""
#!/bin/sh
# Keel status line wrapper: saves Claude Code's status JSON for Keel, then runs your original status line.
# The status JSON holds no conversation text: session id, folder, model, cost, context % and limits.
# Keel rewrites this file when it starts (an edited copy is kept beside it). Your own status line command is
# kept in ~/Library/Application Support/Keel/orig-statusline/: change that file, or Disconnect in Keel.
umask 077
input=$(cat)
cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
cfg="${cfg%/}"
# The config folder goes into JSON, so escape backslashes and quotes (a folder name can hold either).
cfgj=$(printf '%s' "$cfg" | sed 's/\\/\\\\/g; s/"/\\"/g')
dir="$HOME/Library/Application Support/Keel/status"
mkdir -p "$dir"
# First match only (like keel-hook.sh): a later "session_id" or "display_name" in the JSON never wins.
sid=$(printf '%s' "$input" | grep -o '"session_id"[[:space:]]*:[[:space:]]*"[^"]*"' | head -n 1 \
  | sed 's/^[^:]*:[[:space:]]*"//; s/"$//' | tr -cd 'A-Za-z0-9_-')
[ -n "$sid" ] || sid="unknown"
tmp="$dir/.$sid.$$"
gp=$(ps -o ppid= -p "$PPID" 2>/dev/null | tr -cd '0-9')
printf '{"t":%s,"cfg":"%s","pid":%s,"gpid":%s,"payload":%s}' "$(date +%s)" "$cfgj" "${PPID:-0}" "${gp:-0}" "$input" > "$tmp" && mv -f "$tmp" "$dir/$sid.json"
key=$(printf '%s' "$cfg" | tr '/ ' '__')
orig="$HOME/Library/Application Support/Keel/orig-statusline/$key"
# Keel also keeps the copy under the folder's real path (links resolved, "//" folded), so a folder reached
# through a link, or spelled another way, still finds it.
if [ ! -s "$orig" ]; then
  real=$(CDPATH= cd -P -- "$cfg" 2>/dev/null && pwd -P)
  if [ -n "$real" ]; then
    orig="$HOME/Library/Application Support/Keel/orig-statusline/$(printf '%s' "$real" | tr '/ ' '__')"
  fi
fi
# Never run a saved command that is (or leads back to) this very script: the user's "own" status line
# would call Keel's, which would call it again, forever. KEEL_STATUSLINE_ACTIVE catches a wrapper around
# it; the grep catches a saved copy of Keel's own command (including the one from before v0.9.0).
if [ -s "$orig" ] && [ -z "$KEEL_STATUSLINE_ACTIVE" ] && ! grep -q -e keel-statusline -e tend-statusline "$orig" 2>/dev/null; then
  printf '%s' "$input" | KEEL_STATUSLINE_ACTIVE=1 sh "$orig"
else
  # No status line of your own, so Keel shows one. Parts with no value are left out:
  #   Work · Opus 4.5 · Worktree: fix-login · 5-hour: 82%, resets 4:10 pm · Week: 12% · Context used: 41%
  # The reset time shows from 70% of the 5-hour limit. Without limits (an API key) the session's cost comes
  # last instead: "Opus 4.5 · Context used: 41% · $1.23". Plain text, one line, and at least the model name.
  # Values come from /usr/bin/plutil (on every macOS since 12; jq is not), at most about five calls, since the
  # line is redrawn often. When plutil is missing or cannot read the JSON, grep and sed read it instead.
  # Account and worktree names are shown without control characters and cut to 40 characters.
  flat=$(printf '%s' "$input" | tr '\n\r\t' '   ')
  pl() { printf '%s' "$input" | /usr/bin/plutil -extract "$1" "${2:-raw}" -o - - 2>/dev/null; }
  # str KEY [TEXT] / num KEY [TEXT]: the first string / number value of "KEY" in TEXT (the whole JSON when not
  # given). obj KEY [TEXT]: what is inside "KEY":{...}, for an object with no object inside it (five_hour).
  str() { printf '%s' "${2-$flat}" | grep -o "\"$1\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | head -n 1 \
    | sed 's/^[^:]*:[[:space:]]*"//; s/"$//; s/\\*$//'; }
  num() { printf '%s' "${2-$flat}" | grep -o "\"$1\"[[:space:]]*:[[:space:]]*[-0-9.eE+]*" | head -n 1 \
    | sed 's/^[^:]*:[[:space:]]*//'; }
  obj() { printf '%s' "${2-$flat}" | grep -o "\"$1\"[[:space:]]*:[[:space:]]*{[^{}]*}" | head -n 1 \
    | sed 's/^[^{]*{//; s/}$//'; }
  # A percent rounded to a whole number ("41.5" -> 42); nothing for anything that is not a plain number.
  pct() {
    case "$1" in ''|.*|*.*.*|*[!0-9.]*) return 0 ;; esac
    pi=${1%%.*}
    pd=${1#"$pi"}
    while [ "${#pi}" -gt 1 ] && [ "${pi#0}" != "$pi" ]; do pi=${pi#0}; done
    [ "${#pi}" -le 6 ] || return 0
    case "$pd" in .[5-9]*) pi=$((pi + 1)) ;; esac
    printf '%s' "$pi"
  }
  clean() { printf '%s' "$1" | tr -d '\000-\037\177' | cut -c 1-40; }
  ctx=""; rl=""; wt=""; cost=""
  if [ -x /usr/bin/plutil ] && model=$(pl model.display_name) && [ -n "$model" ]; then
    usepl=1
    case "$flat" in *'"context_window"'*) ctx=$(pl context_window.used_percentage) ;; esac
    case "$flat" in *'"rate_limits"'*) rl=$(pl rate_limits json | tr '\n\r\t' '   ') ;; esac
    case "$flat" in *'"worktree"'*) wt=$(pl worktree.name) ;; esac
    case "$flat" in *'"git_worktree"'*) [ -n "$wt" ] || wt=$(pl workspace.git_worktree) ;; esac
  else
    usepl=""
    # First match only, as before: a later "display_name" in the JSON never wins.
    model=$(str display_name)
    # five_hour, seven_day and spend_limit have a "used_percentage" too: without them, the one left is the context's.
    ctx=$(printf '%s' "$flat" | sed -e 's/"five_hour"[[:space:]]*:[[:space:]]*{[^{}]*}//' \
      -e 's/"seven_day"[[:space:]]*:[[:space:]]*{[^{}]*}//' -e 's/"spend_limit"[[:space:]]*:[[:space:]]*{[^{}]*}//')
    ctx=$(num used_percentage "$ctx")
    rl="$flat"
    wt=$(str name "$(obj worktree)")
    [ -n "$wt" ] || wt=$(str git_worktree)
  fi
  five=$(obj five_hour "$rl")
  fp=$(pct "$(num used_percentage "$five")")
  wp=$(pct "$(num used_percentage "$(obj seven_day "$rl")")")
  cp=$(pct "$ctx")
  out=""
  add() { [ -n "$1" ] || return 0; if [ -n "$out" ]; then out="$out · $1"; else out="$1"; fi; }
  [ -z "$KEEL_ACCOUNT" ] || add "$(clean "$KEEL_ACCOUNT")"
  model=$(clean "$model")
  add "${model:-Claude}"
  [ -z "$wt" ] || add "Worktree: $(clean "${wt##*/}")"
  if [ -n "$fp" ]; then
    part="5-hour: $fp%"
    if [ "$fp" -ge 70 ]; then
      at=$(num resets_at "$five")
      at=${at%%.*}
      case "$at" in ''|*[!0-9]*) at="" ;; esac
      [ "${#at}" -le 13 ] || at=""
      [ "${#at}" -le 11 ] || at=${at%???}
      if [ -n "$at" ]; then
        # BSD date (macOS) takes -r seconds; GNU date takes -d @seconds.
        hm=$(LC_ALL=C date -r "$at" '+%I:%M %p' 2>/dev/null || LC_ALL=C date -d "@$at" '+%I:%M %p' 2>/dev/null)
        hm=${hm#0}
        case "$hm" in
          *' AM') part="$part, resets ${hm% AM} am" ;;
          *' PM') part="$part, resets ${hm% PM} pm" ;;
        esac
      fi
    fi
    add "$part"
  fi
  [ -z "$wp" ] || add "Week: $wp%"
  [ -z "$cp" ] || add "Context used: $cp%"
  # The session's cost, only when there are no limits to show (an API key) and it is above zero.
  if [ -z "$fp" ] && [ -z "$wp" ]; then
    case "$flat" in
      *'"total_cost_usd"'*)
        if [ -n "$usepl" ]; then cost=$(pl cost.total_cost_usd); else cost=$(num total_cost_usd); fi
        case "$cost" in
          ''|*[!0-9.eE+-]*|-*) cost="" ;;
          *) cost=$(LC_ALL=C; export LC_ALL; printf '%.2f' "$cost" 2>/dev/null) ;;
        esac
        case "$cost" in
          [0-9]*.[0-9][0-9]) [ "$cost" = "0.00" ] || add "\$$cost" ;;
        esac
        ;;
    esac
  fi
  printf '%s' "$out"
  exit 0
fi
"""#

    /// The hook script saves only a few small fields: the session id, the folder, the event name, the
    /// tool's name for PreToolUse / PostToolUse (letters, digits, `_ . -` only, such as "AskUserQuestion"),
    /// and (for Notification events) Claude's one-line message such as "Claude needs your permission to
    /// use Bash", plus its short kind word `notification_type` ("permission_prompt", "idle_prompt" ...;
    /// letters and underscores only, so it can never hold user text). Claude sends hooks much more (your
    /// prompt text, tool inputs and outputs, the text of a question); the script never writes any of that to
    /// disk. `grep -o ... | head -n 1` takes the FIRST match, so text inside tool output can never be
    /// mistaken for these fields.
    ///
    /// Questions: Keel's `PreToolUse` entry has the matcher `AskUserQuestion`, so the moment Claude
    /// shows a multiple-choice question the file says `"event":"PreToolUse","tool":"AskUserQuestion"`. A
    /// Notification that arrives while that question is open (Claude sends `permission_prompt`, or a newer
    /// kind, about six seconds later) keeps the question's time in `"q"`, read from the session's previous
    /// file; `"q":0` means no question. `idle_prompt` ("Claude finished a minute ago") and the kinds that say
    /// an answer went back end it. The file always starts `{"t":N,"event":"X","tool":"Y","q":N,` so that
    /// read is a fixed pattern. Notification kinds that only report news (`auth_success`, `agent_completed`,
    /// `plugin_notification`) are not written at all: they would hide what the session is doing. The usage-limit
    /// kinds (`quota_auto_resume_fired`, `_stale`, `_disabled`) are written (since the usage-credits work): they say
    /// the session stopped at a limit, and they end an open question. See SessionStateResolver for what each event
    /// means.
    ///
    /// StopFailure (a turn that ended on an API error): the script reads the `error` word and the error text
    /// (`error`, `error_details`, `last_assistant_message`) in memory only and writes ONE word in `"fail"`:
    /// `limit-spend` (the text names a "spend limit" or a "budget"), `limit-weekly` ("weekly limit"),
    /// `limit-session` ("session limit", "5-hour limit"), `billing` (`billing_error`), `limit` (a `rate_limit` error
    /// whose text named none of these) or `other`. Never the message. Every file has `"fail"` (empty for other events).
    ///
    /// One file per session, so a subagent's tool event (same session id; its JSON has `"agent_id"`) is NOT written
    /// while the file holds a prompt that waits for the person (a question, or a Notification that is not idle, news or
    /// an answer): it would replace the prompt before Keel reads it and the notification would never go out. The main
    /// session's next event ends the wait as before. The file format is unchanged, so the reader needs nothing new.
    ///
    /// Tab titles ("Show the account in terminal tab titles", TabTitleRules): on SessionStart, UserPromptSubmit and
    /// Stop, and only when `CLAUDE_CODE_DISABLE_TERMINAL_TITLE` is 1 (a terminal Keel set up with the setting on) and
    /// Keel's folder list `tab-titles` exists, the script prints ONE line,
    /// `{"terminalSequence":"\u001b]0;Personal · fix-login\u0007"}`, which Claude Code (2.1.141 and later, interactive
    /// sessions) writes to the terminal for it. The account is looked up by CLAUDE_CONFIG_DIR in that list; the
    /// headline is `session_title` (a /rename title; SessionStart and UserPromptSubmit only), else the branch, else the
    /// folder. Quotes, backslashes and control characters are dropped, so the line is always valid JSON. Nothing is
    /// written to disk for it, and the event file is written first, exactly as before. Every other case prints nothing.
    public static let hook = #"""
#!/bin/sh
# Keel hook: records the latest Claude Code event per session for Keel. Never fails. Prints nothing, except one line
# of tab title JSON on SessionStart, UserPromptSubmit and Stop while "Show the account in terminal tab titles" is on.
# A subagent's tool event never replaces a prompt that waits for the person (see `waiting`).
# Saves only: session id, folder, event name, the tool's name (PreToolUse / PostToolUse), for Notification
# the short message and its kind word, and for StopFailure one word saying why (limit-session, limit-weekly,
# limit-spend, limit, billing or other). Nothing else: never a prompt, a question's text, a tool's input or an
# error message.
umask 077
input=$(cat)
cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
cfg="${cfg%/}"
cfgj=$(printf '%s' "$cfg" | sed 's/\\/\\\\/g; s/"/\\"/g')
dir="$HOME/Library/Application Support/Keel/events"
field() {
  printf '%s' "$input" | grep -o "\"$1\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | head -n 1 \
    | sed 's/^[^:]*:[[:space:]]*"//; s/"$//; s/\\*$//'
}
event=$(printf '%s' "$1" | tr -cd 'A-Za-z')
[ -n "$event" ] || exit 0
sid=$(field session_id | tr -cd 'A-Za-z0-9_-')
[ -n "$sid" ] || exit 0
# A subagent's tool event (only those carry "agent_id"; a quote right after the name cannot appear inside a JSON
# string) never replaces a prompt that waits for the person: a question (PreToolUse AskUserQuestion) or a
# Notification that is not idle, news or an answer. The session is still waiting; only its own next event ends
# that. Replacing the file would lose the prompt before Keel reads it, and with it the notification.
waiting() {
  w=$(cat "$dir/$sid.json" 2>/dev/null) || return 1
  case "$w" in
    '{"t":'*'"event":"PreToolUse","tool":"AskUserQuestion",'*) return 0 ;;
    '{"t":'*'"event":"Notification",'*) ;;
    *) return 1 ;;
  esac
  wk=$(printf '%s' "$w" | sed -n 's/.*"notification_type":"\([a-z_]*\)".*/\1/p' | head -n 1)
  case "$wk" in
    idle_prompt|elicitation_response|elicitation_complete|quota_auto_resume_*|auth_success|agent_completed|plugin_notification) return 1 ;;
    '')
      wl=$(printf '%s' "$w" | tr 'A-Z' 'a-z')
      case "$wl" in *"waiting for your input"*) return 1 ;; esac
      ;;
  esac
  return 0
}
case "$event" in
  PreToolUse|PostToolUse)
    case "$input" in *'"agent_id"'*) if waiting; then exit 0; fi ;; esac
    ;;
esac
cwd=$(field cwd)
msg=""
ntype=""
tool=""
q=0
fail=""
case "$event" in
  PreToolUse|PostToolUse) tool=$(field tool_name | tr -cd 'A-Za-z0-9_.-' | cut -c 1-80) ;;
esac
if [ "$event" = "Notification" ]; then
  ntype=$(field notification_type | tr -cd 'a-z_')
  # News, not a wait (signed in, a background agent finished, a mod's notice): writing it would hide what the
  # session is really doing.
  case "$ntype" in
    auth_success|agent_completed|plugin_notification) exit 0 ;;
  esac
  # cut can slice a \uXXXX escape in half; drop the broken tail so the file stays valid JSON.
  msg=$(field message | cut -c 1-300 | sed 's/\\u[0-9a-fA-F]\{0,3\}$//; s/\\*$//')
  # A question Claude is asking (AskUserQuestion, recorded by its PreToolUse) stays a question through the
  # notifications that follow it ("q" keeps the time the question appeared), except the ones that say it is
  # over: an answer went back, idle_prompt (Claude finished a minute ago: the question was dismissed), or a
  # usage-limit stop (quota_auto_resume_*).
  case "$ntype" in
    idle_prompt|elicitation_response|elicitation_complete|quota_auto_resume_*) ;;
    *)
      prev=$(head -c 400 "$dir/$sid.json" 2>/dev/null)
      parts=$(printf '%s' "$prev" | sed -n 's/^{"t":\([0-9]*\),"event":"\([A-Za-z]*\)","tool":"\([A-Za-z0-9_.-]*\)","q":\([0-9]*\),.*/\1|\2|\3|\4/p' | head -n 1)
      IFS='|' read -r p_t p_event p_tool p_q <<KEELEOF
$parts
KEELEOF
      if [ "$p_event" = "PreToolUse" ] && [ "$p_tool" = "AskUserQuestion" ]; then
        q="$p_t"
      elif [ "$p_event" = "Notification" ]; then
        q="$p_q"
      fi
      ;;
  esac
fi
if [ "$event" = "StopFailure" ]; then
  # Why the turn stopped, as ONE word. The error word and the error text are looked at here, in memory, and
  # dropped: only the word is written.
  err=$(field error | tr -cd 'a-z_' | cut -c 1-40)
  text=$(printf '%s' "$input" | LC_ALL=C grep -oE '"(error|error_details|last_assistant_message)"[[:space:]]*:[[:space:]]*"(\\.|[^"\\])*"' \
    | head -n 3 | cut -c 1-2000 | LC_ALL=C tr 'A-Z' 'a-z')
  case "$text" in
    *"spend limit"*|*budget*) fail="limit-spend" ;;
    *"weekly limit"*) fail="limit-weekly" ;;
    *"session limit"*|*"5-hour limit"*|*"five-hour limit"*|*"5 hour limit"*) fail="limit-session" ;;
    *)
      case "$err" in
        billing_error|billing) fail="billing" ;;
        rate_limit|rate_limit_error) fail="limit" ;;
        *) fail="other" ;;
      esac
      ;;
  esac
fi
case "$q" in ''|*[!0-9]*) q=0 ;; esac
[ "${#q}" -le 12 ] || q=0
mkdir -p "$dir"
# The parent (or grandparent, when Claude runs the hook through a shell) is the Claude process.
gp=$(ps -o ppid= -p "$PPID" 2>/dev/null | tr -cd '0-9')
tmp="$dir/.$sid.$$"
printf '{"t":%s,"event":"%s","tool":"%s","q":%s,"fail":"%s","cfg":"%s","pid":%s,"gpid":%s,"payload":{"session_id":"%s","cwd":"%s","message":"%s","notification_type":"%s"}}' \
  "$(date +%s)" "$event" "$tool" "$q" "$fail" "$cfgj" "${PPID:-0}" "${gp:-0}" "$sid" "$cwd" "$msg" "$ntype" > "$tmp" && mv -f "$tmp" "$dir/$sid.json"
# Tab titles (opt in: "Show the account in terminal tab titles"). Only when this terminal turned Claude Code's own
# title off and Keel's folder list exists: ONE line of JSON asking Claude Code to set "<account> · <headline>". The
# headline is the session's /rename title, else the branch (.git/HEAD, no git process; not main, master, trunk or
# develop), else the folder's name. Stop carries no session title, so it only prints when one is there (the branch
# would replace a renamed session's title). Quotes, backslashes and control characters are dropped: valid JSON.
case "$event" in
  SessionStart|UserPromptSubmit|Stop)
    tmap="$HOME/Library/Application Support/Keel/tab-titles"
    if [ "${CLAUDE_CODE_DISABLE_TERMINAL_TITLE:-}" = "1" ] && [ -f "$tmap" ]; then
      tclean() { printf '%s' "$1" | LC_ALL=C tr -d '\000-\037\177"\\' | sed 's/^ *//; s/ *$//'; }
      ttab=$(printf '\t')
      tlabel=""
      while IFS="$ttab" read -r tf tn; do
        if [ "$tf" = "$cfg" ]; then tlabel=$(tclean "$tn"); break; fi
      done < "$tmap"
      # The whole JSON string (escaped quotes included); \n, \r and \t become spaces and \uXXXX escapes go.
      tstr=$(printf '%s' "$input" | LC_ALL=C grep -oE '"session_title"[[:space:]]*:[[:space:]]*"(\\.|[^"\\])*"' \
        | head -n 1 | sed 's/^[^:]*:[[:space:]]*"//; s/"$//; s/\\[nrt]/ /g; s/\\u[0-9a-fA-F]\{4\}//g')
      thead=$(tclean "$tstr")
      if [ -z "$thead" ] && [ "$event" != "Stop" ]; then
        tdir="${cwd:-$PWD}"
        tg=""
        while [ -n "$tdir" ]; do
          if [ -f "$tdir/.git/HEAD" ]; then tg="$tdir/.git"; break; fi
          if [ -f "$tdir/.git" ]; then
            IFS= read -r tg < "$tdir/.git"
            tg="${tg#gitdir: }"
            case "$tg" in /*) ;; *) tg="$tdir/$tg" ;; esac
            break
          fi
          case "$tdir" in */*) tdir="${tdir%/*}" ;; *) tdir="" ;; esac
        done
        th=""
        if [ -n "$tg" ] && [ -r "$tg/HEAD" ]; then IFS= read -r th < "$tg/HEAD"; fi
        case "$th" in "ref: refs/heads/"*) thead=$(tclean "${th#ref: refs/heads/}") ;; esac
        case "$thead" in main|master|trunk|develop) thead="" ;; esac
        if [ -z "$thead" ]; then
          tbase="${cwd:-$PWD}"
          tbase="${tbase%/}"
          thead=$(tclean "${tbase##*/}")
        fi
      fi
      if [ -n "$thead" ]; then
        if [ -n "$tlabel" ]; then ttitle="$tlabel · $thead"; else ttitle="$thead"; fi
        printf '{"terminalSequence":"\\u001b]0;%s\\u0007"}\n' "$ttitle"
      fi
    fi
    ;;
esac
exit 0
"""#

    /// The guard (Session limits). Claude Code and Codex run it before every tool call (`PreToolUse`) and
    /// before a prompt is sent (`UserPromptSubmit`), with the hook JSON on stdin. It looks for a guard file
    /// Keel wrote: `claude-<key>` / `codex-<key>` (every session of one profile folder, `<key>` being the
    /// folder with "_" turned into "_u", "/" into "_s" and " " into "_w", one-to-one, as
    /// `GuardFileRules.key(forFolder:)` computes it) or `session-<id>` (one conversation). Line 1 of a file is the
    /// expiry (unix seconds), line 2 the reason.
    /// A file that is missing, unreadable or past its expiry means "allowed": no output, exit 0. So does a file whose
    /// expiry is more than 20 minutes ahead (`GuardFileRules.maxAheadInScript`): Keel never writes one, so it is a
    /// forged or broken file, and no file can hold an agent for good. While a
    /// pause holds, the script prints the JSON each tool understands (Claude Code: `continue:false` stops
    /// the agent and shows the reason; Codex ignores `continue:false` on PreToolUse, so it gets a `deny`
    /// that tells the model to stop). It never writes a file. `KEEL_GUARD_OFF=1` (or the older `TEND_GUARD_OFF=1`)
    /// in the environment skips it.
    ///
    /// The single `memory` file ("Pause agents when memory is tight") is different: it never stops anything.
    /// On `PreToolUse` only, while it is live (and no limit pause applies) the script waits, polling every
    /// 2 seconds, until the file is gone or expired and then exits 0, so the agent carries on by itself. An
    /// optional third argument caps the wait in seconds (default 540); at the cap the step is allowed and the
    /// next step waits again. `UserPromptSubmit` never waits. The hook entries give the script a timeout above
    /// the cap (`ClaudeSettingsEditor.guardWaitSeconds` and `guardTimeoutSeconds`).
    public static let guardScript = #"""
#!/bin/sh
# Keel guard: pauses a Claude Code or Codex session while Keel says its limit or budget is reached.
# Usage: keel-guard.sh <claude|codex> <PreToolUse|UserPromptSubmit> [max-wait-seconds]   (payload on stdin)
# Reads Keel's guard files only (one tiny text file per paused profile folder or conversation, plus the one
# "memory" file). It never writes anything, never uses the network and allows the call on any doubt: no
# output, exit 0.
# A limit pause stops the agent (JSON on stdout). The memory file does the opposite: before a tool call the
# script WAITS (polling every 2 seconds, at most max-wait-seconds, 540 when not given) until the file is gone
# or expired, then exits 0 so the agent continues by itself. It never waits for a prompt.
# Escape hatch: start the agent with KEEL_GUARD_OFF=1 in its environment to skip this guard
# (TEND_GUARD_OFF=1, the name before v0.9.0, still works).
tool="$1"
event="$2"
if [ "$KEEL_GUARD_OFF" = "1" ] || [ "$TEND_GUARD_OFF" = "1" ]; then cat >/dev/null 2>&1; exit 0; fi
case "$tool" in claude|codex) ;; *) cat >/dev/null 2>&1; exit 0 ;; esac
case "$event" in PreToolUse|UserPromptSubmit) ;; *) cat >/dev/null 2>&1; exit 0 ;; esac
dir="$HOME/Library/Application Support/Keel/guard"
# Fast path: nothing is paused when the folder is missing or has no (non-hidden) file.
any=""
for f in "$dir"/*; do
  if [ -e "$f" ]; then any=1; break; fi
done
if [ -z "$any" ]; then cat >/dev/null 2>&1; exit 0; fi
# The agent's profile folder, and the key Keel names its file with: "_" -> "_u", "/" -> "_s", " " -> "_w"
# (one-to-one, so two folders never share a file). Keep in step with GuardFileRules.key(forFolder:).
if [ "$tool" = "claude" ]; then folder="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"; else folder="${CODEX_HOME:-$HOME/.codex}"; fi
while [ "${#folder}" -gt 1 ] && [ "${folder%/}" != "$folder" ]; do folder="${folder%/}"; done
key=$(printf '%s' "$folder" | sed -e 's/_/_u/g' -e 's|/|_s|g' -e 's/ /_w/g')
input=$(cat)
# First match only, like keel-hook.sh, so text inside a prompt can never be mistaken for the field.
sid=$(printf '%s' "$input" | grep -o '"session_id"[[:space:]]*:[[:space:]]*"[^"]*"' | head -n 1 \
  | sed 's/^[^:]*:[[:space:]]*"//; s/"$//' | tr -cd 'A-Za-z0-9_-')
now=$(date +%s)
reason=""
# live FILE: succeeds when the file holds a pause that has not expired, and then sets $reason.
live() {
  [ -f "$1" ] || return 1
  expiry=$(sed -n '1p' "$1" 2>/dev/null | tr -cd '0-9')
  [ -n "$expiry" ] && [ "${#expiry}" -le 12 ] || return 1
  [ "$expiry" -gt "$now" ] 2>/dev/null || return 1
  # Keel never writes an expiry more than 10 minutes ahead. A file that says more than 20 is not Keel's (or the clock
  # jumped back; Keel rewrites its file at the next tick): it is ignored, so no file can hold an agent for good.
  [ "$expiry" -le $((now + 1200)) ] 2>/dev/null || return 1
  reason=$(sed -n '2p' "$1" 2>/dev/null | tr -d '"\\' | tr -d '\000-\037\177' | cut -c 1-300)
  [ -n "$reason" ] || reason="Keel paused this agent. Resume it in Keel."
  return 0
}
# A limit pause: this folder's file, or this one conversation's file.
limit_live() {
  live "$dir/$tool-$key" && return 0
  [ -n "$sid" ] && live "$dir/session-$sid" && return 0
  return 1
}
if ! limit_live; then
  # No limit pause. A live memory hold (Keel's "Pause agents when memory is tight") makes a TOOL CALL wait,
  # then lets it run, so the agent carries on by itself. A prompt never waits: the person is right there.
  if [ "$event" = "PreToolUse" ] && live "$dir/memory"; then
    max="$3"
    case "$max" in ''|*[!0-9]*) max=540 ;; esac
    [ "${#max}" -le 4 ] || max=540
    [ "$max" -le 3600 ] || max=3600
    waited=0
    while [ "$waited" -lt "$max" ]; do
      sleep 2
      waited=$((waited + 2))
      now=$(date +%s)
      limit_live && break                 # a limit pause began meanwhile: it wins, fall through to stop
      live "$dir/memory" || exit 0        # the hold ended (file gone or expired): go on
    done
    # The cap was reached (one step runs, the next one waits again), or a limit pause now holds.
    limit_live || exit 0
  else
    exit 0
  fi
fi
case "$tool:$event" in
  claude:PreToolUse)
    printf '{"continue":false,"stopReason":"%s","hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$reason" "$reason" ;;
  claude:UserPromptSubmit)
    printf '{"continue":false,"stopReason":"%s","decision":"block","reason":"%s"}\n' "$reason" "$reason" ;;
  codex:PreToolUse)
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s Do not retry. Stop now and tell the user."}}\n' "$reason" ;;
  codex:UserPromptSubmit)
    printf '{"decision":"block","reason":"%s"}\n' "$reason" ;;
esac
exit 0
"""#

    /// The ask script ("Answer permission prompts in Keel"). Claude Code and Codex run it as a `PermissionRequest`
    /// hook, with the hook JSON on stdin, when they are about to ask the person for permission. It decides in
    /// this order, and on ANY doubt it prints nothing and exits 0, which means "show the normal prompt":
    ///   1. `KEEL_ASK_OFF=1` in the environment, an unknown agent or event: nothing.
    ///   2. Keel is not running, or the setting is off: the heartbeat file `ask/.alive` (two lines: unix
    ///      seconds, Keel's pid) is missing, older than 45 seconds, or Keel's pid is gone: nothing.
    ///   3. The tool is `AskUserQuestion` (answering a question through a hook is not supported): nothing.
    ///   4. Otherwise the whole hook JSON goes into `ask/<id>.json` (owner-only folder, written atomically,
    ///      never leaves the Mac), and the script polls every half second for `ask/<id>.answer`:
    ///        allow    -> prints the allow decision
    ///        deny     -> prints the deny decision with the message "Denied in Keel."
    ///        terminal -> nothing (the agent asks in its terminal as usual)
    ///      The wait ends, with nothing printed, at the cap (3rd argument, 1 to 540 seconds, 120 when not
    ///      given), as soon as Keel's heartbeat stops, or as soon as the request file is gone with no answer
    ///      (Keel writes the answer before it deletes the request, so a deleted request is never answered).
    /// Its request and answer files are always removed when it exits (a trap). It never uses the network and
    /// never exits with a non-zero status (a status of 2 would be read as a blocking error).
    /// The hook entries give it a timeout above the cap (`AskHookEditor.timeoutSeconds`).
    public static let askScript = #"""
#!/bin/sh
# Keel ask: lets you allow or deny a Claude Code or Codex permission prompt from Keel.
# Usage: keel-ask.sh <claude|codex> PermissionRequest [max-wait-seconds]   (hook JSON on stdin)
# It writes ONE small request file inside Keel's own ask folder (never anywhere else, never the network),
# waits for Keel's answer file, prints the agent's allow or deny answer and removes its files again.
# No answer, Keel not running, any doubt: it prints nothing and exits 0, so the agent asks in its terminal
# as usual. It never denies on its own and never allows on its own.
# Escape hatch: start the agent with KEEL_ASK_OFF=1 in its environment to skip it.
tool="$1"
event="$2"
if [ "$KEEL_ASK_OFF" = "1" ]; then cat >/dev/null 2>&1; exit 0; fi
case "$tool" in claude|codex) ;; *) cat >/dev/null 2>&1; exit 0 ;; esac
[ "$event" = "PermissionRequest" ] || { cat >/dev/null 2>&1; exit 0; }
umask 077
dir="$HOME/Library/Application Support/Keel/ask"
# alive: Keel wrote its heartbeat (line 1: unix seconds, line 2: its pid) in the last 45 seconds and that
# process still exists. Digits only and no leading zero, so the arithmetic below can never fail.
alive() {
  hb_t=""
  hb_pid=""
  [ -r "$dir/.alive" ] || return 1
  { IFS= read -r hb_t; IFS= read -r hb_pid; } < "$dir/.alive" 2>/dev/null
  case "$hb_t" in ''|*[!0-9]*|0*) return 1 ;; esac
  case "$hb_pid" in ''|*[!0-9]*|0*) return 1 ;; esac
  [ "${#hb_t}" -le 12 ] && [ "${#hb_pid}" -le 10 ] || return 1
  hb_now=$(date +%s)
  [ $((hb_now - hb_t)) -le 45 ] && [ $((hb_t - hb_now)) -le 45 ] || return 1
  kill -0 "$hb_pid" 2>/dev/null || return 1
  return 0
}
if ! alive; then cat >/dev/null 2>&1; exit 0; fi
input=$(cat)
case "$input" in '{'*) ;; *) exit 0 ;; esac
[ "${#input}" -le 262144 ] || exit 0
# First match only (like keel-hook.sh), so text inside a command can never be mistaken for the field.
name=$(printf '%s' "$input" | grep -o '"tool_name"[[:space:]]*:[[:space:]]*"[^"]*"' | head -n 1 \
  | sed 's/^[^:]*:[[:space:]]*"//; s/"$//')
# A question the agent asks you cannot be answered through a hook: the normal flow.
case "$name" in ''|AskUserQuestion) exit 0 ;; esac
cap="$3"
case "$cap" in
  ''|*[!0-9]*|0*)
    cap=120
    # Codex shows its own prompt only after this hook returns (in a terminal, the editor and the Codex app alike), and
    # so does a background Claude subagent: a long wait here would hide it. 30 seconds for those.
    if [ "$tool" = "codex" ]; then cap=30; else case "$input" in *'"agent_id"'*) cap=30 ;; esac; fi
    # No terminal above the hook (Claude Code in an editor's panel or another app): its own prompt may wait for this
    # hook too, so the same 30 seconds. The agent is the parent or, through a shell, the grandparent.
    if [ "$cap" = "120" ]; then
      t1=$(ps -o tty= -p "$PPID" 2>/dev/null | tr -d ' ')
      t2=$(ps -o tty= -p "$(ps -o ppid= -p "$PPID" 2>/dev/null | tr -cd '0-9')" 2>/dev/null | tr -d ' ')
      case "$t1$t2" in ''|'?'|'??'|'?'*'?') cap=30 ;; esac
    fi ;;
esac
[ "${#cap}" -le 4 ] || cap=120
[ "$cap" -le 540 ] || cap=540
id=$(od -An -N8 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')
case "$id" in ''|*[!0-9a-f]*) id="$(date +%s)$$" ;; esac
mkdir -p "$dir" 2>/dev/null || exit 0
req="$dir/$id.json"
ans="$dir/$id.answer"
tmp="$dir/.$id.tmp"
cleanup() { rm -f "$req" "$ans" "$tmp"; }
trap cleanup EXIT
trap 'exit 0' HUP INT TERM
# The parent (or grandparent, when the agent runs the hook through a shell) is the agent process.
gp=$(ps -o ppid= -p "$PPID" 2>/dev/null | tr -cd '0-9')
now=$(date +%s)
printf '{"t":%s,"id":"%s","tool":"%s","pid":%s,"gpid":%s,"cap":%s,"payload":%s}\n' \
  "$now" "$id" "$tool" "${PPID:-0}" "${gp:-0}" "$cap" "$input" > "$tmp" && mv -f "$tmp" "$req" || exit 0
deadline=$((now + cap))
gone=""
while :; do
  # Keel writes its answer first and then deletes the request, so a request that is gone with no answer will never
  # get one (Keel could not write it, or cleared its folder): stop waiting. Looked at before the answer, so an answer
  # written just before the request went is still read.
  [ -f "$req" ] || gone=1
  if [ -f "$ans" ]; then
    answer=""
    IFS= read -r answer < "$ans" 2>/dev/null
    case "$answer" in
      allow) printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}' ;;
      deny) printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"Denied in Keel."}}}' ;;
    esac
    exit 0
  fi
  [ -z "$gone" ] || exit 0                 # the request was deleted unanswered: the agent asks in its terminal
  now=$(date +%s)
  [ "$now" -lt "$deadline" ] || exit 0     # the cap: the agent asks in its terminal
  alive || exit 0                          # Keel quit or crashed: the agent asks in its terminal
  sleep 0.5 2>/dev/null || sleep 1
done
"""#

    /// The subagent script ("Tell me when a subagent may be stuck"). Claude Code runs it for `SubagentStart`,
    /// `SubagentStop`, `PreToolUse`, `PostToolUse` and `PostToolUseFailure` (every tool), Codex for `SubagentStart`
    /// and `SubagentStop` only (its tool events carry no subagent). The hook JSON is on stdin, the agent (`claude` or
    /// `codex`) and the event name are the arguments.
    ///   - A tool event whose JSON has no `"agent_id"` (every tool call of the main session) exits at once, after
    ///     one `case` on the raw text: a few milliseconds, nothing else done.
    ///   - `SubagentStart` writes `subagents/<session id>.<agent id>.json`; `PreToolUse`, `PostToolUse` and
    ///     `PostToolUseFailure` (a tool that failed: it ends the tool in flight like `PostToolUse`) only
    ///     update a file that exists (so a late event cannot bring a finished subagent back); `SubagentStop`
    ///     deletes it.
    ///   - The file is one line: agent (`src`), session id, agent id and type, folder, the path of the subagent's
    ///     own log (never read for its text; Keel looks at when it last changed), the process ids, when it
    ///     started, when its last event came, and the tool in flight (name, `tool_use_id`, start time and, for
    ///     Bash, the first 80 characters of the command: one line, plain ASCII, no quotes or backslashes, credentials
    ///     replaced by `***` by the script's `mask`). Never a prompt, a tool's output or the model's reply. See
    ///     `SubagentParser` for the format.
    /// It prints nothing and always exits 0. Its hook entries have a 5 second timeout (`SubagentHookEditor`).
    public static let subagentScript = #"""
#!/bin/sh
# Keel subagent: records what each Claude Code (or Codex) subagent is doing, so Keel can tell when one may be stuck.
# Usage: keel-subagent.sh <claude|codex> <SubagentStart|SubagentStop|PreToolUse|PostToolUse|PostToolUseFailure>
# (hook JSON on stdin)
# Writes ONE small file per running subagent into Keel's own subagents folder and deletes it on SubagentStop.
# Saves only: the session id, the subagent's id and type, the folder, where its log file is (a path, never read
# for its text), the process ids, times, and the name of the tool it is in (for Bash the first 80 characters of the
# command, on one line, plain ASCII, credentials masked). Never a prompt, a tool's output, the model's reply or any
# transcript text.
# Prints nothing and always exits 0. A tool event with no "agent_id" (every tool call of the main session) exits at
# once, before any other work.
src="$1"
event="$2"
# An early exit still reads stdin first (like keel-guard.sh), so the agent never writes into a closed pipe.
case "$src" in claude|codex) ;; *) cat >/dev/null 2>&1; exit 0 ;; esac
case "$event" in
  SubagentStart|SubagentStop) ;;
  PreToolUse|PostToolUse|PostToolUseFailure) [ "$src" = "claude" ] || { cat >/dev/null 2>&1; exit 0; } ;;
  *) cat >/dev/null 2>&1; exit 0 ;;
esac
input=$(cat)
# The fast path: only a subagent's events carry "agent_id" (a quote after the name cannot appear inside a JSON string).
case "$input" in *'"agent_id"'*) ;; *) exit 0 ;; esac
umask 077
dir="$HOME/Library/Application Support/Keel/subagents"
# First match only, like keel-hook.sh, so text inside a tool's input can never be mistaken for the field.
field() {
  printf '%s' "$input" | grep -o "\"$1\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | head -n 1 \
    | sed 's/^[^:]*:[[:space:]]*"//; s/"$//; s/\\*$//'
}
# A value that goes into the file as text: no quote, backslash or control character, so the file stays valid JSON.
clean() { tr -d '"\\' | tr -d '\000-\037\177'; }
sid=$(field session_id | tr -cd 'A-Za-z0-9_-' | cut -c 1-64)
aid=$(field agent_id | tr -cd 'A-Za-z0-9_-' | cut -c 1-64)
[ -n "$sid" ] && [ -n "$aid" ] || exit 0
file="$dir/$sid.$aid.json"
if [ "$event" = "SubagentStop" ]; then rm -f "$file"; exit 0; fi
now=$(date +%s)
prev=""
if [ "$event" != "SubagentStart" ]; then
  # A tool event only updates a subagent that was announced by SubagentStart: it never creates a file, so a late
  # event after SubagentStop cannot bring a finished subagent back.
  [ -f "$file" ] || exit 0
  prev=$(head -c 4000 "$file" 2>/dev/null)
fi
pnum() { printf '%s' "$prev" | grep -o "\"$1\":[0-9]*" | head -n 1 | tr -cd '0-9'; }
# (Cleaned again: the old file is only trusted to be ours, so a backslash put into it can never break the new one.)
pstr() { printf '%s' "$prev" | grep -o "\"$1\":\"[^\"]*\"" | head -n 1 | sed 's/^[^:]*:"//; s/"$//' | clean; }
# mask: the command with anything that looks like a credential replaced by ***, so no key or password is kept on disk
# (Keel masks again when it shows the text: LibraryRedaction.maskTokens). Masked: the value of NAME=..., --name=... and
# name:... when the name says key, token, auth, secret, password, cookie or session; the word after Bearer / Basic /
# token, after such a header ("Authorization:") or flag (--api-key), after -u / --user when it holds a colon, after -p
# of mysql, docker and sshpass, and -pSECRET of mysql; the password in scheme://user:pass@host; well-known key shapes
# (sk-..., ghp_..., AKIA..., a JWT ...); and any later word of 32+ letters and digits with both in it.
mask() {
  LC_ALL=C awk '
function rep(c, n,   s) { s = ""; while (n-- > 0) s = s c; return s }
function secret(n) { n = tolower(n); return n ~ /key|token|auth|secret|passw|pwd|cookie|session|credential/ }
function opaque(w) { return length(w) >= 32 && w ~ /^[A-Za-z0-9_-]+$/ && w ~ /[0-9]/ && w ~ /[A-Za-z]/ }
BEGIN {
  a = "[A-Za-z0-9]"; u = "[A-Za-z0-9_-]"
  shape = "[^A-Za-z0-9_](sk-" rep(u, 10) "|[sr]k_live_" rep(a, 10) "|[sr]k_test_" rep(a, 10) "|gh[pousr]_" rep(a, 16) \
    "|github_pat_" rep("[A-Za-z0-9_]", 20) "|glpat-" rep(u, 16) "|xox[abprs]-" rep("[A-Za-z0-9-]", 10) \
    "|AKIA" rep("[0-9A-Z]", 12) "|AIza" rep(u, 30) "|eyJ" rep(u, 10) u "*[.]" rep(u, 10) "|tvly-" rep("[A-Za-z0-9-]", 10) \
    "|hf_" rep(a, 20) "|npm_" rep(a, 30) "|pplx-" rep(a, 20) ")"
}
{
  out = ""; nx = 0
  prog = tolower($1); sub("^.*/", "", prog)
  for (i = 1; i <= NF; i++) {
    w = $i; lw = tolower(w); m = nx; nx = 0
    if (m == 1 && lw !~ /^-/) {
      if (lw == "bearer" || lw == "basic") nx = 1; else w = "***"
    } else if (m == 2 && index(w, ":") > 0) {
      w = "***"
    } else {
      if (lw == "bearer" || lw == "basic" || lw == "token") nx = 1
      else if (lw == "-u" || lw == "--user") nx = 2
      else if (lw == "-p" && (prog ~ /^mysql/ || prog == "mariadb" || prog == "docker" || prog == "sshpass")) nx = 1
      else if (i > 1 && index(lw, "=") == 0 && index(lw, ":") == 0 && secret(lw) && (lw ~ /^-/ || lw ~ /_/)) nx = 1
      else if (lw ~ /:$/ && secret(lw)) nx = 1
      if (i > 1 && lw ~ /^-p./ && (prog ~ /^mysql/ || prog == "mariadb")) w = "-p***"
      sub("://[^/@:]*:[^/@]*@", "://***@", w)
      p = index(w, "=")
      if (p > 1 && secret(substr(w, 1, p - 1))) w = substr(w, 1, p) "***"
      else if (p > 0 && opaque(substr(w, p + 1))) w = substr(w, 1, p) "***"
      else {
        p = index(w, ":")
        if (p > 1 && substr(w, p + 1) != "" && substr(w, p + 1, 2) != "//" && secret(substr(w, 1, p - 1))) {
          if (tolower(substr(w, p + 1)) == "bearer" || tolower(substr(w, p + 1)) == "basic") nx = 1
          else w = substr(w, 1, p) "***"
        }
      }
      if ((" " w) ~ shape || (i > 1 && opaque(w))) w = "***"
    }
    out = (i == 1) ? w : out " " w
  }
  print out
}'
}
atype=$(field agent_type | tr -cd 'A-Za-z0-9_.:-' | cut -c 1-60)
[ -n "$atype" ] || atype=$(pstr type)
cwd=$(field cwd | clean)
[ -n "$cwd" ] || cwd=$(pstr cwd)
[ "${#cwd}" -le 1000 ] || cwd=""
tfile=""
pids=""
started="$now"
tool=""
tid=""
since=0
cmd=""
if [ "$event" = "SubagentStart" ]; then
  # Where the subagent's own log lives. Keel only looks at when that file last changed.
  tfile=$(field agent_transcript_path | clean)
  if [ -z "$tfile" ] && [ "$src" = "claude" ]; then
    tp=$(field transcript_path | clean)
    # The log is "<session>/subagents/agent-<agent id>.jsonl" (an id that already starts with "agent-" keeps it once).
    case "$aid" in agent-*) log="$aid" ;; *) log="agent-$aid" ;; esac
    case "$tp" in *.jsonl) tfile="${tp%.jsonl}/subagents/$log.jsonl" ;; esac
  fi
  [ "${#tfile}" -le 1000 ] || tfile=""
  # The parent (or grandparent, when the agent runs the hook through a shell) is the agent process.
  gp=$(ps -o ppid= -p "$PPID" 2>/dev/null | tr -cd '0-9')
  pid="${PPID:-0}"
  gpid="${gp:-0}"
else
  tfile=$(pstr tfile)
  pid=$(pnum pid)
  gpid=$(pnum gpid)
  started=$(pnum started)
  tool=$(pstr tool)
  tid=$(pstr tid)
  since=$(pnum since)
  cmd=$(pstr cmd)
fi
for n in pid gpid started since; do
  eval "v=\$$n"
  case "$v" in ''|*[!0-9]*) v=0 ;; esac
  [ "${#v}" -le 12 ] || v=0
  eval "$n=\$v"
done
[ "$started" -gt 0 ] || started="$now"
if [ "$event" = "PreToolUse" ]; then
  tool=$(field tool_name | tr -cd 'A-Za-z0-9_.-' | cut -c 1-80)
  tid=$(field tool_use_id | tr -cd 'A-Za-z0-9_-' | cut -c 1-64)
  since="$now"
  cmd=""
  if [ "$tool" = "Bash" ] && [ "${#input}" -le 200000 ]; then
    # The command's first 80 characters: escapes turned into spaces, quotes and backslashes dropped, ASCII only,
    # credentials masked (see mask).
    cmd=$(printf '%s' "$input" | grep -oE '"command"[[:space:]]*:[[:space:]]*"(\\.|[^"\\])*"' | head -n 1 \
      | sed 's/^[^:]*:[[:space:]]*"//; s/"$//; s/\\[nrt]/ /g; s/\\u[0-9a-fA-F]\{4\}/ /g' \
      | tr -d '"\\' | LC_ALL=C tr -cd '\040-\176' | tr -s ' ' | sed 's/^ //' | cut -c 1-400 | mask | cut -c 1-80)
  fi
elif [ "$event" = "PostToolUse" ] || [ "$event" = "PostToolUseFailure" ]; then
  # The tool that finished is the one in flight (or the file knows of none): nothing is in flight now. A different
  # tool's end (two ran at once) leaves the newer one in flight.
  done_id=$(field tool_use_id | tr -cd 'A-Za-z0-9_-' | cut -c 1-64)
  if [ -z "$tid" ] || [ -z "$done_id" ] || [ "$done_id" = "$tid" ]; then
    tool=""
    tid=""
    since=0
    cmd=""
  fi
fi
mkdir -p "$dir" 2>/dev/null || exit 0
tmp="$dir/.$sid.$aid.$$"
printf '{"v":1,"src":"%s","sid":"%s","aid":"%s","type":"%s","cwd":"%s","tfile":"%s","pid":%s,"gpid":%s,"started":%s,"last":%s,"tool":"%s","tid":"%s","since":%s,"cmd":"%s"}\n' \
  "$src" "$sid" "$aid" "$atype" "$cwd" "$tfile" "$pid" "$gpid" "$started" "$now" "$tool" "$tid" "$since" "$cmd" \
  > "$tmp" || { rm -f "$tmp" 2>/dev/null; exit 0; }
# A tool event updates only a file that still exists: SubagentStop may have deleted it while this ran.
if [ "$event" = "SubagentStart" ] || [ -f "$file" ]; then mv -f "$tmp" "$file"; fi
rm -f "$tmp" 2>/dev/null
exit 0
"""#
}
