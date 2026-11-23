# screens_tabs.py — 04 Memory, 05/06 Cleanup, 07 Skills.
from lib import *
from chrome import *
from now import tab_subtitle
from screens_now import mb_busy

NAME_INDENT = 50


# ---------------------------------------------------------------- Memory
def swatch_fill(sw):
    if sw == "leftovers":
        return ("background:repeating-linear-gradient(135deg, var(--critFill) 0 1.2px, transparent 1.2px 2.83px),"
                "color-mix(in srgb, var(--critFill) 35%, transparent);")
    return f"background:{sw};"


def swatch_dot(sw, size=8):
    return f'<span style="width:{size}px;height:{size}px;border-radius:50%;flex:none;{swatch_fill(sw)}"></span>'


def group_row(title, subtitle, size, fraction, sw, expanded=False, rows="", flag=None, tone="neutral",
              jump=False, action="stop.circle", one_line=False, more=None, gid=None, body_hidden=False):
    """GroupRowView header: the title has the layout priority and is cut at its end (never in the middle); when it
    would be cut beside the small bar, the bar is left out (ViewThatFits) and the size keeps its 56 pt column."""
    sub = f'<span class="c-text3">{esc(subtitle)}</span>'
    if flag:
        sub = f'<span style="color:{tone_text(tone)}">{esc(flag)}</span><span class="c-text3"> · </span>' + sub
    bar_col = "var(--text3)" if tone == "neutral" else tone_fill(tone)
    size_col = "var(--text)" if tone == "neutral" else tone_text(tone)
    gid_attr = f' id="{gid}"' if gid else ""
    hdr = (f'<div class="hs ghdr"{gid_attr} style="gap:4px"><div class="hs vtf" style="gap:10px;padding:10px 0 10px 12px;flex:1;min-width:0">'
           f'{chevron(expanded, 9, "var(--text3)", 10, 2.6)}{swatch_dot(sw)}'
           f'<div class="vs" style="gap:2px;flex:1 1 auto;min-width:0"><span class="t-name c-text ell gt">{esc(title)}</span>'
           f'<span class="t-caption {"ell" if one_line else "l2"}" style="width:0;min-width:100%">{sub}</span></div><span style="width:8px;flex:none"></span>'
           f'<span class="vtf-bar" style="display:flex;flex:none">{minibar(fraction, color=bar_col, width=40)}</span><span class="t-label nw" style="width:56px;flex:none;text-align:right;color:{size_col}">{esc(size)}</span></div>'
           f'{icon_button("arrow.up.forward.app") if jump else "<span class=slot28></span>"}'
           f'<span style="margin-right:6px">{icon_button(action) if action else "<span class=slot28></span>"}</span></div>')
    body = ""
    if expanded or body_hidden:
        parts = []
        for i, r in enumerate(rows):
            parts.append(f'<div class="hl" style="margin:0 12px 0 {12 if i == 0 else NAME_INDENT}px"></div>{r}')
        if more:
            parts.append(f'<div class="t-caption c-text3" style="padding:0 0 10px {NAME_INDENT}px">{esc(more)}</div>')
        hid = ' style="display:none"' if body_hidden and not expanded else ""
        body = f'<div class="gbody"{hid}><div style="padding-bottom:6px">{"".join(parts)}</div></div>'
    return hdr + body


def process_row(name, tag, tag_tone, mem, summary, details=(), command="", stop=True, lock=False,
                details_open=False, rid=None, details_hidden=False):
    """ProcessRowView (b8bfeba): two lines (name, pill, size and the stop icon; then the one most useful fact) with a
    small "Details" fold at the end of line 2 holding the rest (plain lines, then the command in monospace)."""
    trailing = icon_button("stop.circle") if stop else (f'<span class="slot28" style="display:flex;align-items:center;justify-content:center">{icon("lock", 13, "var(--text3)")}</span>' if lock else '<span class="slot28"></span>')
    has_details = bool(details) or bool(command)
    toggle = ""
    if has_details:
        toggle = (f'<span class="hs dtoggle" style="gap:3px;padding:2px 0 2px 4px;flex:none"><span class="t-caption c-text2">Details</span>'
                  f'{chevron(details_open, 8, "var(--text3)", 8, 1.9)}</span>')
    det = ""
    if has_details and (details_open or details_hidden):
        lines = "".join(f'<span class="t-caption c-text2 l2">{esc(l)}</span>' for l in details)
        cmd = f'<span class="t-monoS c-text2 ell">{esc(command)}</span>' if command else ""
        hid = ' style="display:none"' if not details_open else ""
        det = f'<div class="dfold"{hid}><div class="vs" style="gap:2px;padding-top:6px">{lines}{cmd}</div></div>'
    rid_attr = f' id="{rid}"' if rid else ""
    return (f'<div class="hs top prow"{rid_attr} style="gap:6px;padding:8px {6 + 32}px 8px {NAME_INDENT}px">'
            f'<div class="vs" style="flex:1;min-width:0;padding-top:4px"><div class="hs" style="gap:6px">'
            f'<span class="t-name c-text ell">{esc(name)}</span>{pill(tag, tag_tone)}<span class="sp" style="min-width:4px"></span>'
            f'<span class="t-label c-text2 nw">{esc(mem)}</span></div>'
            f'<div class="hs" style="gap:6px;margin-top:4px"><span class="t-caption c-text3 ell">{esc(summary)}</span><span class="sp" style="min-width:4px"></span>{toggle}</div>'
            f'{det}</div>'
            f'{trailing}</div>')


def idle_row(name, kind, mem, detail):
    return (f'<div class="hs top" style="gap:6px;padding:8px {6 + 32}px 8px 12px"><div class="vs" style="gap:4px;flex:1;min-width:0;padding-top:4px">'
            f'<div class="hs" style="gap:6px"><span class="t-name c-text ell">{esc(name)}</span>{pill(kind)}<span class="sp" style="min-width:4px"></span>'
            f'<span class="t-label c-text2 nw">{esc(mem)}</span></div><span class="t-caption c-text3 l2">{esc(detail)}</span></div>'
            f'{icon_button("stop.circle")}</div>')


def owner_bar(segments):
    segs = "".join(f'<span style="width:{max(348 * f - 2, 2):.1f}px;height:10px;flex:none;{swatch_fill(sw)}"></span>' for _, f, _, sw in segments)
    return f'<div style="width:348px;height:10px;border-radius:5px;overflow:hidden;background:var(--track);display:flex;gap:2px">{segs}</div>'


def owner_legend(segments):
    cells = "".join(f'<div class="hs" style="gap:6px;min-width:0"><span style="width:8px;height:8px;border-radius:2px;flex:none;{swatch_fill(sw)}"></span>'
                    f'<span class="t-meta c-text2 ell">{esc(n)}</span><span class="t-meta c-text3 nw">{esc(b)}</span></div>' for n, _, b, sw in segments)
    return f'<div style="display:grid;grid-template-columns:1fr 1fr;row-gap:6px;column-gap:8px">{cells}</div>'


def leftover_rows(open_first=False, hidden=False):
    """MemoryViewModel.leftoverRow: line 2 "Quiet for 1h 36m · port 3000" (or the kind without a port); Details holds
    CPU and running time, "<kind> :<port> · Started by node", the reason, then the command."""
    return [
        process_row("next-server", "Left running", "warn", "1.4 GB", "Quiet for 1h 36m · port 3000",
                    ["CPU 0% · running 3h 12m", "Dev server :3000 · Started by node", "Claude Code has closed · quiet for 1h 36m"],
                    "node node_modules/.bin/next dev -p 3000", details_open=open_first, rid="p-next", details_hidden=hidden),
        process_row("vitest", "Left running", "warn", "512 MB", "Quiet for 1h 36m · Test runner",
                    ["CPU 0% · running 2h 5m", "Test runner · Started by node", "Claude Code has closed · quiet for 1h 36m"],
                    "node node_modules/.bin/vitest --watch", rid="p-vitest", details_hidden=hidden),
    ]


def memory_content(explorer_open, details_open=False):
    lft_rows = leftover_rows(open_first=details_open)
    groups = (group_row("api", "Claude Code · 2 processes", "1.9 GB", 1.0, "leftovers", True, lft_rows)
              + group_row("web", "Codex · 1 process", "512 MB", 0.27, "leftovers"))
    leftovers = (f'<div class="vs" id="leftovers">{section_header("Left running by agents", "2.4 GB can be freed")}'
                 f'<div class="t-meta c-text3 ls2" style="padding-bottom:10px">Processes an agent or terminal started that are quiet and no longer needed.</div>'
                 f'{row_group(groups, 4)}<div class="vs" style="gap:8px;padding-top:12px">{btn("Stop 3 processes · 2.4 GB", "primary", full=True)}'
                 f'<div class="t-meta c-text3" style="text-align:center;padding-top:2px">Nothing is stopped until you confirm.</div></div></div>')
    idle_rows = [
        idle_row("orbit", "Session", "2.2 GB", "Claude Code · iTerm2 · quiet for 3 h"),
        idle_row("vite :5173", "Dev server", "880 MB", "Codex · web · quiet for 2 h"),
    ]
    idle = (f'<div class="vs" id="idle">{section_header("Quiet for a while", "3.1 GB")}'
            f'<div class="t-meta c-text3 ls2" style="padding-bottom:10px">Still open, but they have not done anything for a while.</div>'
            f'{row_group(divided(idle_rows, 12), 4)}'
            f'<div class="t-meta c-text3 ls2" style="padding-top:10px">Stop one only if you no longer need it; nothing stops until you confirm.</div>'
            f'{details_disclosure()}</div>')
    offer = (f'<div class="hs base" style="gap:6px"><span class="t-meta c-text2 ls2">Protect your Mac: pause agents when memory is tight</span>'
             f'<span class="t-meta c-text3">{DOT}</span>{text_button("Turn on")}<span class="sp"></span></div>')
    state = section_header("Memory", "21.4 of 32 GB used", "Getting tight", "warn")
    explorer = row_group(disclosure_row("What’s using memory", explorer_open))
    blocks = [state, offer, leftovers, idle]
    if explorer_open:
        segs = [("Google Chrome", 0.16, "5.1 GB", "var(--cat0)"), ("Cursor", 0.11, "3.5 GB", "var(--cat1)"),
                ("Slack", 0.05, "1.6 GB", "var(--cat2)"), ("Claude", 0.04, "1.2 GB", "var(--cat3)"),
                ("AI agents", 0.13, "4.3 GB", "var(--agentsOwner)"), ("Left running", 0.075, "2.4 GB", "leftovers"),
                ("Everything else", 0.10, "3.3 GB", "var(--otherOwner)")]
        breakdown = f'<div class="vs" style="gap:10px">{owner_bar(segs)}{owner_legend(segs)}{details_disclosure()}</div>'
        agent_rows = [
            process_row("claude", "Session", "neutral", "1.1 GB", "CPU 4% · running 1h 40m", ["Started by zsh"], "claude --continue"),
            process_row("github-mcp", "Connected tool", "neutral", "96 MB", "CPU 0% · running 1h 40m", ["Started by claude"], "npx -y @modelcontextprotocol/server-github"),
            process_row("pnpm test", "Process", "neutral", "640 MB", "CPU 31% · running 14m", ["Started by claude"], "pnpm test --watch"),
        ]
        agents = (f'<div class="vs">{section_header("AI agents", "4.3 GB")}' + row_group(
            group_row("api", "Claude Code · Work · iTerm2 · feat/login · 1 h 40 m · 1 connected tool", "2.6 GB", 1.0,
                      "var(--agentsOwner)", True, agent_rows, flag="over 2 GB", tone="warn", jump=True, one_line=True)
            + group_row("orbit", "Claude Code · Work · iTerm2 · main · 52 m", "1.1 GB", 0.42, "var(--agentsOwner)", jump=True, one_line=True)
            + group_row("web", "Codex · Terminal · main · 25 m", "640 MB", 0.25, "var(--agentsOwner)", jump=True, one_line=True), 4) + "</div>")
        ai_apps = (f'<div class="vs">{section_header("AI apps")}' + row_group(
            group_row("Cursor", "14 processes", "3.5 GB", 1.0, "var(--cat1)", flag="over 2 GB", tone="warn", action="power")
            + group_row("Claude", "6 processes", "1.2 GB", 0.34, "var(--cat3)", action="power"), 4) + "</div>")
        other = (f'<div class="vs">{section_header("Other apps")}' + row_group(
            group_row("Google Chrome", "38 processes", "5.1 GB", 1.0, "var(--cat0)", flag="over 4 GB", tone="crit", action="power")
            + group_row("Slack", "7 processes", "1.6 GB", 0.31, "var(--cat2)", action="power")
            + group_row("Docker", "4 processes", "1.1 GB", 0.22, "var(--otherOwner)", action="power"), 4) + "</div>")
        explorer = f'<div class="vs" style="gap:20px">{explorer}<div class="vs" style="gap:20px">{breakdown}{agents}{ai_apps}{other}</div></div>'
    blocks.append(explorer)
    return (f'<div class="vs" style="gap:10px">{tab_subtitle("What is using your Mac’s memory, and what agents left running.")}'
            f'<div class="vs" style="gap:20px">{"".join(blocks)}</div></div>')


# ---------------------------------------------------------------- Cleanup
STALE = [("feat/login", "api · Merged and untouched for 12 days", "3.1 GB"),
         ("fix/rate-limit", "api · Merged and untouched for 9 days", "2.8 GB"),
         ("agent/refactor-auth", "orbit · Untouched for 21 days", "2.6 GB"),
         ("feat/onboarding", "web · Merged and untouched for 8 days", "2.3 GB"),
         ("chore/deps-bump", "web · Merged and untouched for 15 days", "1.9 GB"),
         ("spike/streaming", "orbit · Untouched for 30 days", "1.5 GB")]


def stale_row(title, sub, size):
    return (f'<div class="hs" style="gap:12px;padding:8px 12px">{checkbox(True)}<div class="vs" style="gap:2px;flex:1;min-width:0">'
            f'<span class="t-mono c-text ell midtrunc">{esc(title)}</span><span class="t-caption c-text3 l2">{esc(sub)}</span></div>'
            f'<span style="width:8px"></span><span class="t-label c-text nw">{esc(size)}</span></div>')


def protected_row(title, reason, meta, selectable, blocked=None):
    lead = checkbox(False) if selectable else f'<span style="width:16px;height:16px;display:flex;align-items:center;justify-content:center;flex:none">{icon("lock", 13, "var(--warnFill)")}</span>'
    bl = f'<span class="t-caption c-warn">{esc(blocked)}</span>' if blocked else ""
    return (f'<div class="vs" style="gap:6px;padding:10px 12px"><div class="hs top" style="gap:10px">{lead}'
            f'<div class="vs" style="gap:2px;flex:1;min-width:0"><span class="t-mono c-text ell midtrunc">{esc(title)}</span>'
            f'<span class="t-caption c-text3 l2">{esc(reason)}</span><span class="t-caption c-text3 ell">{esc(meta)}</span>{bl}</div></div>'
            f'<div class="hs" style="gap:4px;padding-left:26px">{btn("Show in Finder", "ghost")}{btn("Open in Terminal", "ghost")}</div></div>')


def cleanup_content():
    summary = (f'<div class="hs top"><div class="vs" style="gap:6px;flex:1"><div><span class="t-big c-text">14.2 GB</span>'
               f'<span class="t-title c-text2"> in 6 old worktrees</span></div>'
               f'<span class="t-meta c-text3">9 worktrees in 3 repos · scanned 2 min ago</span></div>'
               f'<span style="width:8px"></span>{btn("Check again", "secondary")}</div>')
    sel_all = (f'<div class="hs" style="gap:12px;padding:8px 12px">{checkbox(True)}<span class="t-name c-text">Select all</span>'
               f'<span class="sp"></span><span class="t-caption c-text3">6 of 6 selected</span></div>')
    stale = (f'<div class="vs">{section_header("Old worktrees")}'
             + row_group(sel_all + hairline(12) + "".join(stale_row(*s) for s in STALE), 4)
             + '<div class="vs t-meta c-text3 ls2" style="gap:4px;padding-top:10px"><span>Folders go to the Trash. Empty the Trash to free the space.</span>'
               '<span>node_modules folders hold installed packages; npm install brings them back.</span></div></div>')
    prot = row_group(disclosure_row("Kept safe: 2 — unsaved work, or open right now", True, "lock") + hairline()
                     + divided([protected_row("feat/payments", "Has 2 commits you haven’t pushed — kept", "web · 1.1 GB · edited 9 d ago", True),
                                protected_row("feat/search", "Open in a terminal or editor — kept", "orbit · 740 MB · edited today", False, "In use by Cursor")], 12))
    folders = details_disclosure("Folders and age")
    return (f'<div class="vs" style="gap:10px">{tab_subtitle("Old copies of your projects that agents made (git worktrees), and the space they use.")}'
            f'<div class="vs" style="gap:20px">{summary}{stale}{prot}{folders}</div></div>')


def cleanup_bar():
    return (f'<div style="background:var(--raise);flex:none">{hairline()}<div class="vs" style="gap:8px;padding:12px">'
            f'{segmented(["Move to Trash", "Delete for good"], "Move to Trash", full=True)}'
            f'<span id="mainbtn" style="display:block">{btn("Move 6 to Trash · 14.2 GB", "primary", full=True)}</span>'
            f'<div class="hs" style="justify-content:center">{btn("Remove node_modules · 3.8 GB", "ghost")}</div></div></div>')


def trash_confirm_details():
    """WorkspaceViewModel.detailLine for each worktree, then the Trash long tail."""
    out = [f"{size} · {sub.split(' ')[0]} / {sub.split(' ')[0]}-{title.replace('/', '-')}" + (f" · deletes branch {title}" if "Merged" in sub else "")
           for title, sub, size in STALE]
    out.append("Keel then removes git’s records for them and deletes branches that are fully merged (git branch -d, never -D). The default branch is never deleted. Disk space is only freed when you empty the Trash.")
    return out


def trash_confirm_card():
    """WorkspaceViewModel.requestTrash in Trash mode (the default since b8bfeba): 6 worktrees > 5, so the list sits
    behind a closed Details fold (ConfirmRequest.listDetails); the confirm button is primary, not destructive."""
    return confirm_card("Move 6 old worktrees to the Trash?",
                        "They use 14.2 GB, and you can put them back until you empty the Trash. 4 merged branches are deleted too. Branches are deleted only if fully merged; your main branch never is.",
                        trash_confirm_details(), "Move 6 to Trash · 14.2 GB", destructive=False, folded=True)


# ---------------------------------------------------------------- Skills
def kind_header(title, subtitle, count, open_=False, problem=False):
    p = pill("Needs a look", "warn") if problem else ""
    return (f'<div class="hs top" style="gap:10px;padding:10px 12px"><div class="vs" style="gap:2px;flex:1;min-width:0">'
            f'<div class="hs" style="gap:8px"><span class="t-name c-text">{esc(title)}</span>{p}</div>'
            f'<span class="t-caption c-text3">{esc(subtitle)}</span></div><span class="t-meta c-text2">{esc(count)}</span>'
            f'<span style="padding-top:3px">{chevron(open_)}</span></div>')


def skill_row(name, detail, works, state="off", status=None, problem=None):
    if state == "fix":
        tr = text_button("Fix")
    else:
        tr = f'<span class="hs" style="gap:8px"><span class="t-caption c-text2 nw">Use everywhere</span>{switch(state == "on")}</span>'
    st = pill(status, "warn") if status else ""
    pr = f'<span class="t-caption c-text3">{esc(problem)}</span>' if problem else ""
    return (f'<div class="vs" style="gap:3px;padding:8px 12px"><div class="hs" style="gap:8px"><span class="t-name c-text ell midtrunc">{esc(name)}</span>{st}'
            f'<span class="sp" style="min-width:4px"></span>{tr}</div><span class="t-caption c-text2 ell">{esc(detail)}</span>'
            f'<div class="hs base" style="gap:8px"><span class="t-caption c-text3">{esc(works)}</span><span class="sp"></span>{text_button("Details")}</div>{pr}</div>')


def skills_content():
    top = (f'<div class="vs" style="gap:4px"><div class="hs base" style="gap:12px"><span class="t-section c-text">Skills</span><span class="sp"></span>'
           f'{text_button("Rescan")}<span class="hs" style="gap:3px;padding:4px 0"><span class="t-label c-text2">Snapshot</span>{icon("chevron.down", 8, "var(--text3)")}</span></div>'
           f'<span class="t-meta c-text2">Instructions your agents can use, like ‘how we write tests here’.</span>'
           f'<div class="hs base" style="gap:8px;padding-top:2px"><span class="t-caption c-text3">3 skills · 5 connected tools · 4 commands · 2 sub-agents · 3 hooks · 1 plugin</span>'
           f'<span class="sp" style="min-width:4px"></span><span style="padding:2px 0">{pill("1 needs a look", "warn")}</span></div></div>')
    explainer = row_group(disclosure_row("How skills work", False))
    rows = [skill_row("write-tests", "How we write tests here: vitest, one file per module, no snapshots.", "Works in: Claude Code, Codex", "on"),
            skill_row("release-notes", "Drafts release notes from merged PRs since the last tag.", "Works in: Claude Code, Codex", "on"),
            skill_row("db-migrations", "Steps for writing and checking a Prisma migration.", "Works in: only Claude Code", "off")]
    end = (f'<div class="vs" style="gap:4px;padding:12px"><div class="hs" style="gap:10px"><span class="t-name c-text">Keep every account up to date</span>'
           f'<span class="sp"></span>{switch(True)}</div><span class="t-caption c-text3">Adds the skills you use everywhere to any Claude account that lacks them, including accounts you add later.</span>'
           f'{text_button("Use all mine everywhere…")}</div>')
    files = f'<div class="hs" style="gap:10px;padding:10px 12px"><span class="t-meta c-text2">Skill files by tool</span><span class="sp"></span>{chevron(False)}</div>'
    skills_body = (f'<div class="t-caption c-text3" style="padding:8px 12px">Use everywhere is on for 2 of 3 skills.</div>{hairline()}'
                   f'{divided(rows, 12)}{hairline()}{end}{hairline()}{files}')
    secs = [row_group(kind_header("Skills", "Folders that teach an agent how to do one job.", "3", True) + hairline() + skills_body),
            row_group(kind_header("Connected tools (MCP)", "Apps and services your agents can call.", "5", False, True)),
            row_group(kind_header("Commands", "Shortcuts you type to start a job, like /review.", "4")),
            row_group(kind_header("Sub-agents", "Helper agents your main agent can hand work to.", "2")),
            row_group(kind_header("Hooks", "Scripts that run at certain moments.", "3")),
            row_group(kind_header("Plugins", "Bundles of skills and tools you installed.", "1")),
            row_group(kind_header("Instruction files", "The notes each agent reads first (CLAUDE.md, AGENTS.md).", "6"))]
    sections = f'<div class="vs" style="gap:8px">{"".join(secs)}</div>'
    scan = row_group(disclosure_row("Scan details", False))
    return f'<div class="vs" style="gap:20px"><div class="vs" style="gap:10px">{top}{explainer}</div>{sections}{scan}</div>'


def build():
    mb = mb_busy("dark")
    hdr_warn = header(mem_text="Memory is getting tight", mem_tone="warn")
    panel_page("04-memory", panel(memory_content(False), "Memory", hdr_warn), mb)
    panel_page("04-memory-full", panel(memory_content(True, details_open=True), "Memory", hdr_warn, full=True), mb)
    panel_page("05-cleanup", panel(cleanup_content(), "Cleanup", sticky=cleanup_bar()), mb)
    panel_page("05-cleanup-full", panel(cleanup_content(), "Cleanup", sticky=cleanup_bar(), full=True), mb)
    card = trash_confirm_card()
    panel_page("06-cleanup-confirm", panel(cleanup_content(), "Cleanup", sticky=cleanup_bar(), overlay=card), mb)
    for theme in ["dark", "light"]:
        sfx = "" if theme == "dark" else "-light"
        panel_page(f"07-skills{sfx}", panel(skills_content(), "Skills"), mb_busy(theme), theme)
        if theme == "dark":
            panel_page("07-skills-full", panel(skills_content(), "Skills", full=True), mb_busy(theme), theme)


if __name__ == "__main__":
    build()
