# video.py — builds src/walkthrough.html: one stage (1536 x 864 CSS px, filmed at deviceScaleFactor 1.25 = 1920 x 1080)
# holding the desktop, the menu bar, Keel's panel and every state the walkthrough passes through, plus a JS timeline
# (WAAPI animations, all paused; seek(ms) sets every animation's time) that film.py steps frame by frame.
# Motion follows Sources/Keel/DesignSystem/Motion.swift (HEAD b8bfeba): open 250 ms, close 150 ms, press 100 ms to 96 %,
# one curve cubic-bezier(0.22, 1, 0.36, 1); reveal = fade + 4 pt drop; listItem leave = fade + 98 %; rise = 6 pt.
import os, re
from lib import *
from chrome import menubar, menubar_usage, menubar_keel, awake_footer, SRC, SCRIPT
from now import (tab_subtitle, SUBTITLE_NOW, session_row, amount_trailing, session_list, controls_line, ask_row,
                 ask_section, memory_pause_section, worth_section, worth_row)
from screens_now import LETTERS, CLAUDE_BARS, codex_card
import screens_tabs as T
import screens_more as M

W, H = 1536, 864
EASE = "cubic-bezier(0.22, 1, 0.36, 1)"


def wrap(id_, html, extra=""):
    return f'<div id="{id_}" style="{extra}">{html}</div>'


def xstack(id_, variants, shown=0, align="start", extra=""):
    """Variants of one thing stacked in one grid cell; the shown one has opacity 1. Crossfaded by the timeline."""
    items = "".join(f'<div class="xv" data-v="{i}" style="grid-area:1/1;justify-self:{align};opacity:{1 if i == shown else 0}">{v}</div>'
                    for i, v in enumerate(variants))
    return f'<div id="{id_}" style="display:grid;{extra}">{items}</div>'


def fold(id_, html, open_=False):
    st = "" if open_ else "height:0px;"
    return f'<div id="{id_}" class="fold" style="{st}overflow:hidden"><div class="fin">{html}</div></div>'


# ---------------------------------------------------------------- header, tab bar
def main_header():
    pill_html = (f'<span class="acct-pill">{status_dot("var(--profile0)", 8)}<span class="lbl t-label c-text ell">Work</span>'
                 f'{icon("chevron.down", 9, "var(--text2)")}</span>')
    mem = lambda txt, tone: (f'<span class="mem">{status_dot(tone_fill(tone), 7)}<span class="t-meta c-text2">{esc(txt)}</span></span>')
    return (f'<div class="hdr">{keel_mark(15)}<span class="appname t-title c-text">Keel</span>{pill_html}'
            f'<span class="sp" style="min-width:4px"></span>'
            f'{xstack("hmem", [mem("Memory is fine", "good"), mem("Memory is very tight", "crit")], align="end")}'
            f'<span class="gear" id="gear">{icon("slider.horizontal.3", 15)}</span></div>')


TABS = ["Now", "Memory", "Cleanup", "Skills"]


def tab_bar():
    segs = "".join(f'<span class="s" id="tab-{t}" style="position:relative;z-index:1;{"color:var(--text)" if t == "Now" else ""}">'
                   f'<span class="ell">{t}</span></span>' for t in TABS)
    pill_ = ('<span id="tabpill" style="position:absolute;top:3px;left:0;height:26px;border-radius:7px;background:var(--segOn);'
             'box-shadow:inset 0 0 0 1px var(--line);z-index:0"></span>')
    return f'<div class="tabbar"><div class="seg bar full" id="tabs" style="position:relative">{pill_}{segs}</div></div>'


# ---------------------------------------------------------------- Now tab
def meter_row_v(id_, p0, p1, window, reset, pause_at=0.9):
    num = lambda p: f'<span class="t-name" style="color:var(--text)">{p}%</span>'
    return (f'<div class="hs" id="{id_}" style="gap:8px">{xstack(id_ + "-n", [num(p0), num(p1)], align="end", extra="width:40px")}'
            f'<span class="t-meta c-text2" style="width:44px">{esc(window)}</span>{limit_meter(p0 / 100, "neutral", pause_at, 120)}'
            f'<span class="t-meta c-text3 nw">{esc(reset)}</span><span class="sp"></span></div>')


def claude_card_v(sessions):
    hdr = (f'<div class="hs" style="gap:8px;padding:10px 12px 8px 12px">{badge("C", "filled")}{status_dot("var(--profile0)", 8)}'
           f'<span class="t-name c-text ell">Claude · Work</span><span class="sp"></span></div>')
    meters = f'<div class="vs" style="gap:6px">{meter_row_v("m5h", 36, 41, "5-hour", "resets 4:10 pm")}{meter_row_v("mwk", 58, 58, "week", "resets Sat")}</div>'
    limits = f'<div class="vs" style="gap:8px;padding:0 12px 10px 12px">{meters}{controls_line("Pause at 90%", "Budget $5 a chat")}</div>'
    bars = [dict(b) for b in CLAUDE_BARS]
    bars[13]["p"] = 10
    chart = usage_bars(bars, LETTERS, pace=14)
    chart = re.sub(r'<span style="(width:[^"]*border:1px solid var\(--text2\)[^"]*)"', r'<span id="todaybar" style="\1"', chart, count=1)
    usage = (f'<div class="vs" style="gap:6px;padding:0 12px 10px 12px"><div class="hs base" style="gap:8px">'
             f'<span class="t-meta c-text2">58% of week used · on pace</span><span class="sp"></span>{text_button("Last 14 days")}</div>{chart}</div>')
    return row_group(hdr + limits + usage + hairline() + sessions)


def now_layer():
    api_t = amount_trailing("$3.10 of $5", 0.62, "neutral", "62% context")
    api = xstack("row-api", [
        session_row("api", "Working", "feat/login · 1 h 12 m", "working", api_t, subagent="1 subagent working"),
        session_row("api", "Working", "feat/login · 1 h 12 m", "working", api_t, subagent="1 subagent may be stuck · 14 min", stuck=True),
    ], align="stretch")
    orbit = wrap("row-orbit", session_row("orbit", "Working", "main · 52 m", "working", amount_trailing("$1.24 of $5", 0.25, "neutral", "31% context")))
    web = xstack("row-web", [
        session_row("web", "Working", "feat/onboarding · 25 m", "working", amount_trailing("$0.62 of $5", 0.12, "neutral", "18% context")),
        session_row("web", "Needs you", "Waiting for your answer, above.", "needs", btn("Jump", "secondary")),
    ], align="stretch")
    sessions = divided([api, orbit, web])
    summary = xstack("sum", [f'<span class="t-meta c-text3 nw">{s}</span>' for s in
                             ["3 working · 1 idle", "1 needs you · 2 working · 1 idle"]], align="end")
    accounts = (f'<div class="vs"><div class="sh"><span class="t-section c-text">Your accounts</span><span style="margin-left:auto">{summary}</span></div>'
                f'<div class="vs" style="gap:10px">{claude_card_v(sessions)}{codex_card(session_list([], "1 idle", False))}</div></div>')
    ask = ask_section([wrap("askrow", ask_row("Claude Code · web", "wants to run", "pnpm prisma migrate dev --name add_sessions"))])
    ask = ask.replace('<span class="btn primary" style="">Allow</span>', '<span id="allow" class="btn primary" style="">Allow</span>')
    pause = memory_pause_section("Agents paused", "Memory is very tight. They carry on by themselves when memory frees up.",
                                 "3 working sessions are on hold. This stops agents starting new work. It does not free memory they already use.")
    worth = worth_section([
        worth_row("cpu", "2.4 GB · 3 left running by agents", "Idle and no longer needed"),
        worth_row("arrow.triangle.branch", "14.2 GB · 6 old worktrees", "Merged, or untouched for a while"),
    ])
    blk = lambda h: f'<div style="padding-bottom:20px">{h}</div>'
    body = (f'<div class="vs" style="gap:10px">{tab_subtitle(SUBTITLE_NOW)}<div class="vs">'
            f'{fold("f-ask", wrap("ask-sec", blk(ask)))}{fold("f-pause", blk(pause))}{blk(accounts)}{blk(worth)}</div></div>')
    return body


# ---------------------------------------------------------------- Memory tab
def memory_layer():
    rows = T.leftover_rows(hidden=True)
    api = T.group_row("api", "Claude Code · 2 processes", "1.9 GB", 1.0, "leftovers", False, rows, gid="gh-api", body_hidden=True)
    api = api.replace('<div class="gbody" style="display:none">', '<div class="gbody fold" id="gb-api" style="height:0px;overflow:hidden">')
    web = T.group_row("web", "Codex · 1 process", "512 MB", 0.27, "leftovers", gid="gh-web")
    groups = (api + web).replace('<div class="dfold" style="display:none">', '<div class="dfold fold" style="height:0px;overflow:hidden">')
    leftovers = (f'<div class="vs">{section_header("Left running by agents", "2.4 GB can be freed")}'
                 f'<div class="t-meta c-text3 ls2" style="padding-bottom:10px">Processes an agent or terminal started that are quiet and no longer needed.</div>'
                 f'{row_group(groups, 4)}<div class="vs" style="gap:8px;padding-top:12px">{btn("Stop 3 processes · 2.4 GB", "primary", full=True)}'
                 f'<div class="t-meta c-text3" style="text-align:center;padding-top:2px">Nothing is stopped until you confirm.</div></div></div>')
    idle_rows = [T.idle_row("orbit", "Session", "2.2 GB", "Claude Code · iTerm2 · quiet for 3 h"),
                 T.idle_row("vite :5173", "Dev server", "880 MB", "Codex · web · quiet for 2 h")]
    idle = (f'<div class="vs">{section_header("Quiet for a while", "3.1 GB")}'
            f'<div class="t-meta c-text3 ls2" style="padding-bottom:10px">Still open, but they have not done anything for a while.</div>'
            f'{row_group(divided(idle_rows, 12), 4)}</div>')
    state = section_header("Memory", "30.1 of 32 GB used", "Very tight", "crit")
    return (f'<div class="vs" style="gap:10px">{tab_subtitle("What is using your Mac’s memory, and what agents left running.")}'
            f'<div class="vs" style="gap:20px">{state}{leftovers}{idle}{row_group(disclosure_row("What’s using memory", False))}</div></div>')


# ---------------------------------------------------------------- Cleanup tab
def cleanup_layer():
    big = (f'<div class="vs" style="gap:6px"><div><span class="t-big c-text">14.2 GB</span><span class="t-title c-text2"> in 6 old worktrees</span></div>'
           f'<span class="t-meta c-text3">9 worktrees in 3 repos · scanned 2 min ago</span></div>')
    done = (f'<div class="vs" style="gap:6px"><span class="t-title c-text">Nothing to clean up</span>'
            f'<span class="t-meta c-text2 ls2">Everything is in use, recent, or has work that is not saved elsewhere.</span>'
            f'<span class="t-meta c-text3">3 worktrees in 3 repos · scanned 2 min ago</span></div>')
    summary = (f'<div class="hs top"><div id="csum" class="xs" style="flex:1"><div class="xa" id="csum-a">{big}</div>'
               f'<div class="xa" id="csum-b" style="opacity:0">{done}</div></div>'
               f'<span style="width:8px"></span>{btn("Check again", "secondary")}</div>')
    sel_all = (f'<div class="hs" style="gap:12px;padding:8px 12px">{checkbox(True)}<span class="t-name c-text">Select all</span>'
               f'<span class="sp"></span><span class="t-caption c-text3">6 of 6 selected</span></div>')
    rows = "".join(f'<div class="srow" id="srow{i}">{T.stale_row(*s)}</div>' for i, s in enumerate(T.STALE))
    stale = (f'<div class="vs" style="padding-bottom:20px">{section_header("Old worktrees")}'
             + row_group(sel_all + hairline(12) + rows, 4)
             + '<div class="vs t-meta c-text3 ls2" style="gap:4px;padding-top:10px"><span>Folders go to the Trash. Empty the Trash to free the space.</span>'
               '<span>node_modules folders hold installed packages; npm install brings them back.</span></div></div>')
    prot = row_group(disclosure_row("Kept safe: 2 — unsaved work, or open right now", False, "lock"))
    folders = details_disclosure("Folders and age")
    body = (f'<div class="vs" style="gap:10px">{tab_subtitle("Old copies of your projects that agents made (git worktrees), and the space they use.")}'
            f'<div class="vs"><div style="padding-bottom:20px">{summary}</div>{fold("f-stale", stale, open_=True)}'
            f'<div class="vs" style="gap:20px">{prot}{folders}</div></div></div>')
    bar = (f'<div id="cbar" style="position:absolute;left:0;right:0;bottom:0;background:var(--raise)">{hairline()}<div class="vs" style="gap:8px;padding:12px">'
           f'{segmented(["Move to Trash", "Delete for good"], "Move to Trash", full=True)}'
           f'<span id="mainbtn" style="display:block">{btn("Move 6 to Trash · 14.2 GB", "primary", full=True)}</span>'
           f'<div class="hs" style="justify-content:center">{btn("Remove node_modules · 3.8 GB", "ghost")}</div></div></div>')
    return body, bar


# ---------------------------------------------------------------- Skills tab
def skills_layer():
    top = (f'<div class="vs" style="gap:4px"><div class="hs base" style="gap:12px"><span class="t-section c-text">Skills</span><span class="sp"></span>'
           f'{text_button("Rescan")}<span class="hs" style="gap:3px;padding:4px 0"><span class="t-label c-text2">Snapshot</span>{icon("chevron.down", 8, "var(--text3)")}</span></div>'
           f'<span class="t-meta c-text2">Instructions your agents can use, like ‘how we write tests here’.</span>'
           f'<div class="hs base" style="gap:8px;padding-top:2px"><span class="t-caption c-text3">3 skills · 5 connected tools · 4 commands · 2 sub-agents · 3 hooks · 1 plugin</span>'
           f'<span class="sp" style="min-width:4px"></span><span style="padding:2px 0">{pill("1 needs a look", "warn")}</span></div></div>')
    explainer = row_group(disclosure_row("How skills work", False))
    rows = [T.skill_row("write-tests", "How we write tests here: vitest, one file per module, no snapshots.", "Works in: Claude Code, Codex", "on"),
            T.skill_row("release-notes", "Drafts release notes from merged PRs since the last tag.", "Works in: Claude Code, Codex", "on"),
            T.skill_row("db-migrations", "Steps for writing and checking a Prisma migration.", "Works in: only Claude Code", "off")]
    end = (f'<div class="vs" style="gap:4px;padding:12px"><div class="hs" style="gap:10px"><span class="t-name c-text">Keep every account up to date</span>'
           f'<span class="sp"></span>{switch(True)}</div><span class="t-caption c-text3">Adds the skills you use everywhere to any Claude account that lacks them, including accounts you add later.</span>'
           f'{text_button("Use all mine everywhere…")}</div>')
    skills_body = (f'{hairline()}<div class="t-caption c-text3" style="padding:8px 12px">Use everywhere is on for 2 of 3 skills.</div>{hairline()}'
                   f'{divided(rows, 12)}{hairline()}{end}')
    kh = lambda *a, **k: T.kind_header(*a, **k)
    secs = [row_group(wrap("kh-skills", kh("Skills", "Folders that teach an agent how to do one job.", "3", False)) + fold("f-skills", skills_body)),
            row_group(kh("Connected tools (MCP)", "Apps and services your agents can call.", "5", False, True)),
            row_group(kh("Commands", "Shortcuts you type to start a job, like /review.", "4")),
            row_group(kh("Sub-agents", "Helper agents your main agent can hand work to.", "2")),
            row_group(kh("Hooks", "Scripts that run at certain moments.", "3")),
            row_group(kh("Plugins", "Bundles of skills and tools you installed.", "1")),
            row_group(kh("Instruction files", "The notes each agent reads first (CLAUDE.md, AGENTS.md).", "6"))]
    sections = f'<div class="vs" style="gap:8px">{"".join(secs)}</div>'
    return f'<div class="vs" style="gap:20px"><div class="vs" style="gap:10px">{top}{explainer}</div>{sections}</div>'


def settings_layer():
    return M.settings_content(False)


# ---------------------------------------------------------------- onboarding panel
def onboarding_panel():
    M.onboarding_panels("dark")
    s1_, s2, s3 = M.ONBOARDING_BODIES
    goals = [("Don’t run out of usage", "See your limits in the menu bar. Agents pause at 90% so work isn’t cut off.", True),
             ("Know when an agent needs me", "A notification when an agent waits or asks a question, with a jump to it.", True),
             ("Keep my Mac fast", "Pause agents when memory is very tight.", None),
             ("Free up disk space", "Find old copies of projects agents made. Nothing is removed without you.", False),
             ("Keep the Mac awake on long runs", "Only while an agent works. Stops at 25% battery.", False)]

    def grow(title, caption, on):
        cb = checkbox(on) if on is not None else xstack("tick", [checkbox(False), checkbox(True)])
        rid = ' id="goal-fast"' if on is None else ""
        return (f'<div class="hs top"{rid} style="gap:12px;padding:10px 12px"><span style="padding-top:1px">{cb}</span>'
                f'<div class="vs" style="gap:2px;flex:1"><span class="t-name c-text">{esc(title)}</span><span class="t-caption c-text3">{esc(caption)}</span></div></div>')
    setup = xstack("setup-l", ["Set up 2 things", "Set up 3 things"], align="center")
    s1 = (f'<div class="vs" style="flex:1;min-height:0"><div class="introscroll"><div style="padding:16px 20px 8px 20px">'
          f'{M.screen_heading("1 of 3", "What do you want Keel to do?", "Pick what helps. You can change any of it later.")}'
          f'<div class="t-meta c-text2" style="padding-top:14px">Found Claude Code and Codex · 2 agents running</div>'
          f'<div style="padding-top:10px">{row_group(divided([grow(*g) for g in goals], 12))}</div></div><div class="introfade"></div></div>'
          f'<div style="padding:12px 20px;flex:none"><span id="ob-setup" style="display:block">{btn(setup, "primary", full=True)}</span></div>'
          f'<div style="flex:none">{M.water_svg(380, M.BOAT["dark"])}</div></div>')
    s2 = s2.replace('{}', '').replace('<span class="btn primary lg" style="">Turn on</span>', '<span id="ob-turnon" class="btn primary lg" style="">Turn on</span>')
    s3 = s3.replace('<span class="btn primary lg full" style="">Open Keel</span>', '<span id="ob-open" class="btn primary lg full" style="">Open Keel</span>')
    layers = "".join(f'<div class="oblayer" id="ob{i + 1}" style="position:absolute;inset:0;display:flex;flex-direction:column;opacity:{1 if i == 0 else 0}">{b}</div>'
                     for i, b in enumerate([s1, s2, s3]))
    hdr = (f'<div class="hdr" style="margin:12px 16px 0 16px;gap:6px">{keel_mark(15, "currentColor", "")}'
           f'<span class="t-title c-text">Keel</span><span class="sp"></span><span id="ob-skip">{text_button("Skip for now")}</span></div>')
    return f'<div class="panel" id="obpanel">{hdr}<div style="position:relative;flex:1;min-height:0">{layers}</div></div>'


# ---------------------------------------------------------------- main panel
def main_panel():
    clean, cbar = cleanup_layer()
    layers = {"Now": now_layer(), "Memory": memory_layer(), "Cleanup": clean, "Skills": skills_layer(), "Settings": settings_layer()}
    ls = "".join(f'<div class="layer" id="L-{k}" style="opacity:{1 if k == "Now" else 0}"><div class="inner">{v}</div>{cbar if k == "Cleanup" else ""}</div>'
                 for k, v in layers.items())
    toast = ('<div id="toast" style="position:absolute;left:0;right:0;bottom:64px;display:flex;justify-content:center;opacity:0;z-index:5">'
             '<div class="t-meta c-text ls2" style="max-width:340px;padding:8px 12px;border-radius:8px;background:var(--raise3);box-shadow:0 6px 24px var(--shadow)">'
             'Moved 6 worktrees to the Trash. Empty the Trash to free 14.2 GB.</div></div>')
    card = T.trash_confirm_card().replace('<span class="btn primary lg" style="">Move 6', '<span id="cconfirm" class="btn primary lg" style="">Move 6')
    card = card.replace('<div class="ccard">', '<div class="ccard" id="ccard">')
    confirm = f'<div id="confirm" style="position:absolute;inset:0;z-index:10;opacity:0;visibility:hidden">{card}</div>'
    return (f'<div class="panel" id="mainpanel">{main_header()}{tab_bar()}<div class="content" id="content">{ls}</div>'
            f'{awake_footer()}{toast}{confirm}</div>')


# ---------------------------------------------------------------- stage
CAPTIONS = [
    "On first launch, Keel asks what you want help with. It sets up only what you pick.",
    "Your limits sit in the menu bar. One click opens the panel.",
    "The Now tab shows how much of each limit is used, and whether you are on pace.",
    "When an agent asks to run something, you can answer here. Allow lets it do exactly this once.",
    "If a helper agent stops making progress, its session says so. Keel can tell you with a notification too.",
    "When memory gets very tight, Keel pauses agents before their next step. Resume now lets them go at once.",
    "The Memory tab shows what agents left running. Each process keeps its details one click away.",
    "Cleanup finds old copies of your projects. They go to the Trash, so you can put them back.",
    "Skills shows what your agents can use. In Settings you choose which alerts you get.",
]

CSS = """
html, body { background: #000; }
#shot { width: 1536px; height: 864px; }
.layer { position: absolute; inset: 0; overflow: hidden; }
.layer > .inner { padding: 4px 16px 16px 16px; }
.xs { position: relative; } .xs > .xa { position: absolute; left: 0; right: 0; top: 0; }
#caption { position: absolute; left: 196px; top: 0; width: 560px; height: 864px; }
.cap { position: absolute; left: 0; right: 0; top: 262px; opacity: 0; }
.cap .step { font: 600 15px/18px Inter, sans-serif; letter-spacing: .06em; color: rgba(255,255,255,.55); font-variant-numeric: tabular-nums; }
.cap .txt { margin-top: 16px; font: 500 31px/41px Inter, sans-serif; letter-spacing: -0.012em; color: rgba(255,255,255,.94); text-wrap: pretty; }
#cursor { position: absolute; left: 0; top: 0; width: 22px; height: 32px; z-index: 100; pointer-events: none;
          filter: drop-shadow(0 1px 1.5px rgba(0,0,0,.45)); transform-origin: 2px 2px; }
#banner { position: absolute; right: 14px; top: 34px; z-index: 50; transform: translateX(400px); opacity: 0; }
#endcard { position: absolute; inset: 0; display: flex; flex-direction: column; align-items: center; justify-content: center;
           gap: 22px; opacity: 0; z-index: 40; }
#endcard .line { font: 600 34px/42px Inter, sans-serif; letter-spacing: -0.015em; color: rgba(255,255,255,.95); }
#endcard .line span { color: rgba(255,255,255,.6); font-weight: 500; }
.pop { display: block; }
"""

CURSOR = ('<svg viewBox="0 0 22 32" width="22" height="32"><path d="M2 2 L2 25.5 L7.6 20.2 L11.3 29 L15.1 27.4 L11.5 18.8 L19.2 18.8 Z" '
          'fill="#0b0b0c" stroke="#fff" stroke-width="1.7" stroke-linejoin="round"/></svg>')


def build():
    mb_variants = {
        "mark": menubar_keel(None, "#fff"),
        "u0": menubar_usage([("C", "filled", 58), ("X", "outlined", 23)], None, "#fff"),
        "uw": menubar_usage([("C", "filled", 58), ("X", "outlined", 23)], "warning", "#fff"),
        "uc": menubar_usage([("C", "filled", 58), ("X", "outlined", 23)], "critical", "#fff"),
    }
    item = "".join(f'<span class="miv" id="mi-{k}" style="display:{"inline-flex" if k == "mark" else "none"}">{v}</span>' for k, v in mb_variants.items())
    mb = menubar("dark", item, open_=False)
    bg = "#17181B"
    arrow = f'<svg class="arrow" style="left:179px" viewBox="0 0 22 10"><path d="M0 10 C5 10 8 1 11 1 C14 1 17 10 22 10Z" fill="{bg}"/></svg>'
    pop = (f'<div class="pop" id="pop" style="left:0;top:26px;width:380px;visibility:hidden">{arrow}<div class="body">'
           f'<div id="obwrap">{onboarding_panel()}</div><div id="mainwrap" style="display:none">{main_panel()}</div></div></div>')
    caps = "".join(f'<div class="cap" id="cap{i + 1}"><div class="step">{i + 1} / {len(CAPTIONS)}</div><div class="txt">{esc(c)}</div></div>'
                   for i, c in enumerate(CAPTIONS))
    banner = f'<div id="banner">{M.banner("A subagent may be stuck", "general-purpose in api · no progress for 14 min · running `pnpm test --watch`", theme="dark", time="now")}</div>'
    end = (f'<div id="endcard"><div id="endmark">{keel_mark(76, "#fff", "")}</div>'
           f'<div class="line">Keel <span>· keeps Claude Code and Codex running</span></div></div>')
    body = f'{mb}<div id="caption">{caps}</div>{pop}{banner}{end}<div id="cursor">{CURSOR}</div>'
    js = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "timeline.js")).read()
    html = f"""<!doctype html><html><head><meta charset="utf-8">
<link rel="stylesheet" href="tokens.css"><link rel="stylesheet" href="keel.css">
<style>{CSS}</style></head>
<body data-theme="dark"><div id="shot" class="desk dark" data-theme="dark">{body}</div>{SCRIPT}
<script>{js}</script></body></html>"""
    path = os.path.join(SRC, "walkthrough.html")
    with open(path, "w") as f:
        f.write(html)
    print("wrote", path)


if __name__ == "__main__":
    build()
