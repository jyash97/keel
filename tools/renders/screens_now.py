# screens_now.py — 01, 02, 03 and the menu bar sheet (12).
from lib import *
from chrome import *
from now import *

# 14 days ending today, Wednesday 18 Nov. veryShortWeekdaySymbols; compact shows today and every other day back.
WEEK = ["S", "M", "T", "W", "T", "F", "S"]
# index 0 = Thu 5 Nov ... index 13 = Wed 18 Nov
_days = [4, 5, 6, 0, 1, 2, 3, 4, 5, 6, 0, 1, 2, 3]   # weekday index (0 = Sunday) for each bar
LETTERS = [WEEK[d] if (13 - i) % 2 == 0 else "&nbsp;" for i, d in enumerate(_days)]

CLAUDE_BARS = [{"p": v} for v in [9, 12, 6, None, 11, 14, 8, 10, 13, 7, 15, 17, 14, 12]]
CLAUDE_BARS[11]["dot"] = True        # Sunday: the 5-hour limit passed 90%
CLAUDE_BARS[13]["today"] = True
CODEX_BARS = [{"p": v} for v in [2, 4, 3, 1, 5, 3, 2, 4, 6, 3, 5, 8, 8, 7]]
CODEX_BARS[13]["today"] = True


def claude_card(sessions_html="", meters=((41, "5-hour", "resets 4:10 pm"), (58, "week", "resets Sat")),
                headline="58% of week used · on pace"):
    return account_card(badge("C", "filled"), "Claude · Work", "var(--profile0)", meters,
                        ("Pause at 90%", "Budget $5 a chat"), headline, usage_bars(CLAUDE_BARS, LETTERS, pace=14),
                        sessions_html)


def codex_card(sessions_html="", meters=((12, "5-hour", "resets 6:05 pm"), (23, "week", "resets Mon")),
               headline="23% of week used · plenty left"):
    return account_card(badge("X", "outlined"), "Codex", None, meters, ("Pause at 90%", "No chat budget"),
                        headline, usage_bars(CODEX_BARS, LETTERS, pace=None), sessions_html)


def busy_content():
    ask = ask_section([ask_row("Claude Code · web", "wants to run", "pnpm prisma migrate dev --name add_sessions")])
    sessions = session_list([
        session_row("orbit", "Asking you a question",
                    "Should I keep the old /v1 routes while migrating, or remove them now?", "needs",
                    btn("Jump", "primary")),
        session_row("web", "Needs you", "Waiting for your answer, above.", "needs", btn("Jump", "secondary")),
        session_row("api", "Working", "feat/login · 1 h 12 m", "working",
                    amount_trailing("$3.10 of $5", 0.62, "neutral", "62% context"),
                    subagent="1 subagent may be stuck · 14 min", stuck=True),
    ])
    codex_sessions = session_list([], "1 idle", False)
    accounts = accounts_section("2 need you · 1 working · 1 idle", [claude_card(sessions), codex_card(codex_sessions)])
    worth = worth_section([
        worth_row("cpu", "2.4 GB · 3 left running by agents", "Idle and no longer needed"),
        worth_row("arrow.triangle.branch", "14.2 GB · 6 old worktrees", "Merged, or untouched for a while"),
    ])
    return now_tab([ask, accounts, worth])


def mb_busy(theme):
    ink = "#fff" if theme == "dark" else "#111"
    return menubar_usage([("C", "filled", 58), ("X", "outlined", 23)], "warning", ink)


def build():
    for theme in ["dark", "light"]:
        suffix = "" if theme == "dark" else "-light"
        panel_page(f"01-now-busy{suffix}", panel(busy_content()), mb_busy(theme), theme)
        if theme == "dark":
            panel_page("01-now-busy-full", panel(busy_content(), full=True), mb_busy(theme), theme)

    # 02a calm: accounts with numbers, no sessions
    calm = now_tab([
        accounts_section("", [claude_card(meters=((8, "5-hour", "resets 6:40 pm"), (31, "week", "resets Sat")),
                                          headline="31% of week used · plenty left"),
                              codex_card()]),
    ])
    calm_footer = awake_footer(on=True, holding=False)
    panel_page("02-now-calm", panel(calm, footer=calm_footer),
               menubar_usage([("C", "filled", 31), ("X", "outlined", 23)], None, "#fff"), "dark")
    # 02b empty: no agent found at all (fresh Mac): the real empty-state note
    empty = now_tab([
        f'<div class="vs">{section_header("Your accounts")}{row_group(empty_note("terminal", "No agents running", "Start Claude Code or Codex in a terminal and it shows up here."))}</div>',
        worth_section([worth_row("arrow.triangle.branch", "Old copies of your projects", "Not checked yet", "Check now")]),
    ])
    panel_page("02-now-empty", panel(empty, hdr=header(pill_label=None), footer=awake_footer(on=False, holding=False)),
               menubar_keel(None, "#fff"), "dark")

    # 03 memory held
    for theme in ["dark", "light"]:
        suffix = "" if theme == "dark" else "-light"
        held = now_tab([
            memory_pause_section("Agents paused",
                                 "Memory is very tight. They carry on by themselves when memory frees up.",
                                 "2 working sessions are on hold. 3 commands frozen. This stops agents starting new work. It does not free memory they already use."),
            lid_check_card("Passed", "passed",
                           "Lid closed 1 h 12 min. Your Mac stayed awake and Claude Code in orbit kept working."),
            accounts_section("2 working", [claude_card(session_list([
                session_row("api", "Working", "feat/login · 1 h 40 m", "working", amount_trailing("$3.10 of $5", 0.62, "neutral", "64% context")),
                session_row("orbit", "Working", "main · 52 m", "working", amount_trailing("$1.24 of $5", 0.25, "neutral", "31% context")),
            ])), codex_card()]),
            worth_section([worth_row("cpu", "2.4 GB · 3 left running by agents", "Idle and no longer needed")]),
        ])
        ink = "#fff" if theme == "dark" else "#111"
        panel_page(f"03-now-memory-held{suffix}",
                   panel(held, hdr=header(mem_text="Memory is very tight", mem_tone="crit")),
                   menubar_usage([("C", "filled", 58), ("X", "outlined", 23)], "critical", ink), theme)
        if theme == "dark":
            panel_page("03-now-memory-held-full",
                       panel(held, hdr=header(mem_text="Memory is very tight", mem_tone="crit"), full=True),
                       menubar_usage([("C", "filled", 58), ("X", "outlined", 23)], "critical", ink), theme)


def build_menubar_sheet():
    rows = [
        ("Normal: AI limits, nothing needs you", lambda ink: menubar_usage([("C", "filled", 41), ("X", "outlined", 12)], None, ink)),
        ("Warning: a number past 70% (amber) and a session needs you (amber dot)", lambda ink: menubar_usage([("C", "filled", 74), ("X", "outlined", 12)], "warning", ink)),
        ("Critical: a number past 90% (red) and memory very tight (red disc with !)", lambda ink: menubar_usage([("C", "filled", 93), ("X", "outlined", 23)], "critical", ink)),
        ("Two Claude accounts and Codex: at most 2 drawn, then +N", lambda ink: menubar_usage([("W", "filled", 58), ("P", "filled", 17)], None, ink, more=1)),
        ("No limits known yet: the Keel mark", lambda ink: menubar_keel(None, ink)),
        ("Keel mark + warning dot", lambda ink: menubar_keel("warning", ink)),
        ("Menu bar shows Memory: normal / getting tight / very tight", lambda ink: menubar_memory(0.55, "normal", None, ink) + '<span style="width:18px"></span>' + menubar_memory(0.78, "warning", "warning", ink) + '<span style="width:18px"></span>' + menubar_memory(0.94, "critical", "critical", ink)),
    ]
    out = []
    for theme in ["dark", "light"]:
        ink = "#fff" if theme == "dark" else "#111"
        bar_bg = "rgba(22,22,28,0.70)" if theme == "dark" else "rgba(246,246,248,0.80)"
        items = []
        for label, f in rows:
            items.append(f'<div class="hs" style="gap:18px;height:40px"><div style="width:250px;display:flex;justify-content:flex-end">'
                         f'<div class="hs" style="height:24px;padding:0 10px;border-radius:6px;background:{bar_bg};gap:14px">'
                         f'<span class="hs" style="height:22px;padding:0 6px">{f(ink)}</span>{icon("wifi", 15, ink)}</div></div>'
                         f'<span style="font:500 12px/15px var(--font);color:{"rgba(255,255,255,.85)" if theme == "dark" else "rgba(0,0,0,.7)"}">{esc(label)}</span></div>')
        out.append(f'<div class="desk {theme}" data-theme="{theme}" style="padding:16px 20px;width:760px">{"".join(items)}</div>')
    body = "".join(out)
    write_page("12-menubar-item", body, "dark", 760, 2 * (len(rows) * 40 + 32),
               extra_css="#shot{background:none!important}")


if __name__ == "__main__":
    build()
    build_menubar_sheet()
