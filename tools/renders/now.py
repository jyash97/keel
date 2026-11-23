# now.py — the Now tab (Sources/Keel/Now/NowView.swift) as HTML.
from lib import *

SUBTITLE_NOW = "What your agents are doing and how much of your limits is left."


def tab_subtitle(text):
    return f'<div class="t-meta c-text3 ls2">{esc(text)}</div>'


def meter_row(percent, window, reset, pause_at=0.9):
    tone = tone_for(percent)
    col = "var(--text)" if tone == "neutral" else tone_text(tone)
    return (f'<div class="hs" style="gap:8px"><span class="t-name" style="width:40px;text-align:right;color:{col}">{percent}%</span>'
            f'<span class="t-meta c-text2" style="width:44px">{esc(window)}</span>{limit_meter(percent / 100, tone, pause_at, 120)}'
            f'<span class="t-meta c-text3 nw">{esc(reset)}</span><span class="sp"></span></div>')


def controls_line(pause_label, budget_label):
    return (f'<div class="hs" style="gap:6px">{inline_menu(pause_label)}<span class="t-meta c-text3">{DOT}</span>'
            f'{inline_menu(budget_label)}<span class="sp"></span></div>')


def session_row(name, word, subtitle, kind, trailing="", subagent=None, stuck=False):
    """kind: needs / working / idle."""
    dot = {"needs": status_dot("var(--warnFill)"), "working": status_dot("var(--goodFill)"), "idle": hollow_dot()}[kind]
    name_col = "var(--text2)" if kind == "idle" else "var(--text)"
    if kind == "needs":
        head = f'<span class="t-name" style="color:{name_col}">{esc(name)}</span><span class="t-name c-warn"> {DOT} {esc(word)}</span>'
    else:
        head = f'<span class="t-name" style="color:{name_col}">{esc(name)}</span><span class="t-body c-text3"> {DOT} {esc(word)}</span>'
    sub_col = "c-text3" if kind == "idle" else "c-text2"
    clamp = "l3" if kind == "needs" else "l2"
    sa = ""
    if subagent:
        sa = f'<span class="t-meta {"c-warn" if stuck else "c-text3"} ell">{esc(subagent)}</span>'
    tr = ""
    if trailing:
        tr = f'<div class="vs" style="width:84px;align-items:flex-end;gap:4px;margin-right:12px;flex:none">{trailing}</div>'
    bg = "background:var(--warnSoft);" if kind == "needs" else ""
    return (f'<div class="hs" style="gap:10px;{bg}"><div class="hs" style="gap:10px;padding:10px 0 10px 12px;flex:1;min-width:0">{dot}'
            f'<div class="vs" style="gap:2px;min-width:0;flex:1"><div class="ell">{head}</div>'
            f'<span class="t-meta {sub_col} {clamp}">{esc(subtitle)}</span>{sa}</div></div>{tr}</div>')


def amount_trailing(amount, fraction=None, tone="neutral", context=None, context_tone="neutral"):
    col = "var(--text2)" if tone == "neutral" else tone_text(tone)
    out = f'<span class="t-meta nw" style="color:{col}">{esc(amount)}</span>'
    if fraction is not None:
        out += minibar(fraction, tone, 64)
    if context:
        ccol = "var(--text3)" if context_tone == "neutral" else tone_text(context_tone)
        out += f'<span class="t-caption nw" style="color:{ccol}">{esc(context)}</span>'
    return out


def session_list(active, idle_title=None, idle_open=False, idle_rows=()):
    out = divided(active)
    if idle_title:
        if active:
            out += hairline()
        out += disclosure_row(idle_title, idle_open, "hollow")
        if idle_open:
            out += hairline() + divided(list(idle_rows))
    return out


def account_card(badge_html, name, color=None, meters=(), controls=None, headline=None, chart=None, sessions="",
                 note=None):
    hdr = (f'<div class="hs" style="gap:8px;padding:10px 12px 8px 12px">{badge_html}'
           f'{status_dot(color, 8) if color else ""}<span class="t-name c-text ell">{esc(name)}</span><span class="sp"></span></div>')
    lim = []
    if meters:
        lim.append(f'<div class="vs" style="gap:6px">{"".join(meter_row(*m) for m in meters)}</div>')
    if controls:
        lim.append(controls_line(*controls))
    limits = f'<div class="vs" style="gap:8px;padding:0 12px 10px 12px">{"".join(lim)}</div>'
    usage = ""
    if headline:
        usage = (f'<div class="vs" style="gap:6px;padding:0 12px 10px 12px"><div class="hs base" style="gap:8px">'
                 f'<span class="t-meta c-text2">{esc(headline)}</span><span class="sp"></span>{text_button("Last 14 days")}</div>{chart}</div>')
    elif chart is None and note:
        usage = f'<div style="padding:0 12px 10px 12px" class="t-meta c-text2 ls2">{esc(note)}</div>'
    sess = (hairline() + sessions) if sessions else ""
    return row_group(hdr + limits + usage + sess)


def ask_row(who, action, detail, mono=True):
    det = f'<span class="{"t-monoS" if mono else "t-meta"} c-text" style="word-break:break-word">{esc(detail)}</span>' if detail else ""
    return (f'<div class="vs" style="gap:10px;padding:12px"><div class="hs top" style="gap:12px">{tile("hand.raised")}'
            f'<div class="vs" style="gap:4px;flex:1;min-width:0"><span class="t-name c-text ell">{esc(who)}</span>'
            f'<span class="t-meta c-text2">{esc(action)}</span>{det}</div></div>'
            f'<div class="hs" style="gap:8px">{text_button("Answer in terminal")}<span class="sp"></span>'
            f'{btn("Deny", "secondary")}{btn("Allow", "primary")}</div></div>')


def ask_section(rows, hint="Allow lets the agent do exactly this once. Without an answer the agent asks in its terminal."):
    return (f'<div class="vs">{section_header("Waiting for you")}{row_group(divided(rows))}'
            f'<div class="t-meta c-text2 ls2" style="padding-top:10px">{esc(hint)}</div></div>')


def worth_row(icon_name, title, subtitle, button="Review"):
    return (f'<div class="hs" style="gap:12px;padding:12px">{tile(icon_name)}<div class="vs" style="gap:2px;flex:1;min-width:0">'
            f'<span class="t-name c-text l2">{esc(title)}</span><span class="t-meta c-text3 l2">{esc(subtitle)}</span></div>'
            f'<span style="width:8px"></span><span class="t-label c-text2 nw">{esc(button)}</span></div>')


def worth_section(rows):
    return f'<div class="vs">{section_header("Worth a look")}{row_group(divided(rows))}</div>'


def memory_pause_section(title, detail, hint):
    row = (f'<div class="hs" style="gap:12px;padding:12px">{tile("pause")}<div class="vs" style="gap:2px;flex:1;min-width:0">'
           f'<span class="t-name c-text ell">{esc(title)}</span><span class="t-meta c-text2 l3">{esc(detail)}</span></div>'
           f'<span style="width:8px;flex:none"></span><span id="resume" style="flex:none">{btn("Resume now", "secondary")}</span></div>')
    return (f'<div class="vs">{section_header("Paused for memory")}{row_group(row)}'
            f'<div class="t-meta c-text2 ls2" style="padding-top:10px">{esc(hint)}</div></div>')


def lid_check_card(word, verdict, summary, detail=None, settings_button=None):
    dot = {"passed": status_dot("var(--goodFill)"), "failed": status_dot("var(--warnFill)"), "inconclusive": hollow_dot()}[verdict]
    wcol = {"passed": "c-good", "failed": "c-warn", "inconclusive": "c-text3"}[verdict]
    det = f'<span class="t-meta c-text2 ls2">{esc(detail)}</span>' if detail else ""
    sb = text_button(settings_button) if settings_button else ""
    inner = (f'<div class="vs" style="gap:10px;padding:12px"><div class="hs top" style="gap:12px">{tile("laptopcomputer")}'
             f'<div class="vs" style="gap:4px;flex:1"><div class="hs" style="gap:6px"><span class="t-name c-text">Lid check</span>{dot}'
             f'<span class="t-meta {wcol}">{esc(word)}</span></div><span class="t-meta c-text2 ls2">{esc(summary)}</span>{det}</div></div>'
             f'<div class="hs" style="gap:8px">{sb}<span class="sp"></span>{btn("Dismiss", "secondary")}</div></div>')
    return row_group(inner)


def accounts_section(summary, cards):
    return f'<div class="vs">{section_header("Your accounts", summary)}<div class="vs" style="gap:10px">{"".join(cards)}</div></div>'


def now_tab(blocks, subtitle=True):
    sub = tab_subtitle(SUBTITLE_NOW) if subtitle else ""
    return f'<div class="vs" style="gap:10px">{sub}<div class="vs" style="gap:20px">{"".join(b for b in blocks if b)}</div></div>'
