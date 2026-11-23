# lib.py — HTML builders for Keel's SwiftUI components (one function per DesignSystem view).
import html as _h
import itertools

DOT = "·"
_ids = itertools.count(1)


def esc(s):
    return _h.escape(s, quote=True)


# ---------------------------------------------------------------- icons (SF Symbols drawn as simple SVG)
_I = {
    "chevron.right": '<path d="M6 3.2 10.8 8 6 12.8" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"/>',
    "chevron.down": '<path d="M3.2 6 8 10.8 12.8 6" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"/>',
    "chevron.up": '<path d="M3.2 10 8 5.2 12.8 10" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"/>',
    "slider.horizontal.3": '<g stroke="currentColor" stroke-width="1.3" stroke-linecap="round" fill="none"><path d="M1.8 3.8h12.4M1.8 8h12.4M1.8 12.2h12.4"/></g>'
                           '<g fill="currentColor"><rect x="9" y="2" width="2.2" height="3.6" rx="1.1"/><rect x="4.2" y="6.2" width="2.2" height="3.6" rx="1.1"/><rect x="10.2" y="10.4" width="2.2" height="3.6" rx="1.1"/></g>',
    "laptopcomputer": '<g fill="none" stroke="currentColor" stroke-width="1.3" stroke-linejoin="round"><rect x="3" y="3.2" width="10" height="7.4" rx="1.1"/><path d="M0.9 12.4h14.2l-.6 1H1.5z"/></g>',
    "hand.raised": '<path d="M5.6 8.2V3.6a1 1 0 0 1 2 0v4M7.6 7.4V2.6a1 1 0 0 1 2 0v4.8M9.6 7.6V3.8a1 1 0 0 1 2 0v5.4M5.6 8.4V6.1a1 1 0 0 0-2 0v3.8c0 2.9 1.9 4.7 4.6 4.7 2.5 0 4-1.6 4-4.3V7.4a1 1 0 0 0-2 0" fill="none" stroke="currentColor" stroke-width="1.25" stroke-linecap="round" stroke-linejoin="round"/>',
    "stop.circle": '<circle cx="8" cy="8" r="6.4" fill="none" stroke="currentColor" stroke-width="1.25"/><rect x="5.6" y="5.6" width="4.8" height="4.8" rx="1" fill="currentColor"/>',
    "power": '<g fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"><path d="M8 1.8v6"/><path d="M4.6 4.2a5.2 5.2 0 1 0 6.8 0"/></g>',
    "arrow.up.forward.app": '<g fill="none" stroke="currentColor" stroke-width="1.25" stroke-linecap="round" stroke-linejoin="round"><rect x="2.2" y="2.2" width="11.6" height="11.6" rx="3"/><path d="M6 10l4.2-4.2M6.8 5.8h3.4v3.4"/></g>',
    "lock": '<g fill="none" stroke="currentColor" stroke-width="1.3" stroke-linejoin="round"><rect x="3.6" y="7" width="8.8" height="7" rx="1.6"/><path d="M5.4 7V5.1a2.6 2.6 0 0 1 5.2 0V7"/></g>',
    "terminal": '<g fill="none" stroke="currentColor" stroke-width="1.25" stroke-linecap="round" stroke-linejoin="round"><rect x="1.4" y="2.4" width="13.2" height="11.2" rx="2.2"/><path d="M4.4 6.2l2 1.8-2 1.8M7.8 10.4h3.6"/></g>',
    "pause": '<g fill="currentColor"><rect x="4.4" y="3" width="2.4" height="10" rx="0.8"/><rect x="9.2" y="3" width="2.4" height="10" rx="0.8"/></g>',
    "moon.zzz": '<path d="M7.6 2.6a5.6 5.6 0 1 0 5.8 7.6 4.6 4.6 0 0 1-5.8-7.6z" fill="none" stroke="currentColor" stroke-width="1.25" stroke-linejoin="round"/><path d="M10.2 2h2.6l-2.6 2.8h2.6" fill="none" stroke="currentColor" stroke-width="1" stroke-linecap="round" stroke-linejoin="round"/>',
    "cpu": '<g fill="none" stroke="currentColor" stroke-width="1.2" stroke-linecap="round"><rect x="3.6" y="3.6" width="8.8" height="8.8" rx="1.6"/><rect x="6" y="6" width="4" height="4" rx="0.6"/><path d="M6 1.6v2M10 1.6v2M6 12.4v2M10 12.4v2M1.6 6h2M1.6 10h2M12.4 6h2M12.4 10h2"/></g>',
    "arrow.triangle.branch": '<g fill="none" stroke="currentColor" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round"><path d="M5 14V3.2M3.2 5 5 3.2 6.8 5"/><path d="M5 10.4c0-3 6-2.4 6-6.6M9.2 5.4 11 3.6 12.8 5.4"/></g>',
    "checkmark": '<path d="M3.2 8.6l3 3 6.6-7.4" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>',
    "minus": '<path d="M3.4 8h9.2" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"/>',
    "plus": '<path d="M8 3.4v9.2M3.4 8h9.2" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"/>',
    "xmark": '<path d="M4 4l8 8M12 4l-8 8" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>',
    "exclamationmark.triangle": '<path d="M8 2.2 14.4 13.4H1.6z" fill="none" stroke="currentColor" stroke-width="1.3" stroke-linejoin="round"/><path d="M8 6.4v3.4" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"/><circle cx="8" cy="11.6" r=".85" fill="currentColor"/>',
    "exclamationmark.triangle.fill": '<path d="M8 1.6 15 14H1z" fill="currentColor" stroke="currentColor" stroke-width="1" stroke-linejoin="round"/><path d="M8 6.2v3.6" stroke="var(--bg)" stroke-width="1.6" stroke-linecap="round"/><circle cx="8" cy="11.7" r="0.95" fill="var(--bg)"/>',
    "magnifyingglass": '<g fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round"><circle cx="6.8" cy="6.8" r="4.6"/><path d="M10.2 10.2l3.8 3.8"/></g>',
    "square.stack.3d.up": '<g fill="none" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round"><path d="M8 1.8 14 4.8 8 7.8 2 4.8z"/><path d="M2 8l6 3 6-3M2 11.2l6 3 6-3"/></g>',
    "folder.badge.plus": '<g fill="none" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round"><path d="M1.6 4.2a1 1 0 0 1 1-1h3.2l1.4 1.4h3.2a1 1 0 0 1 1 1V7M1.6 4.6v7.6a1 1 0 0 0 1 1H8"/><circle cx="12" cy="11.4" r="3"/><path d="M12 10v2.8M10.6 11.4h2.8" stroke-linecap="round"/></g>',
    "chart.line.uptrend.xyaxis": '<g fill="none" stroke="currentColor" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round"><path d="M2 2v12h12"/><path d="M4.4 10.6l3-3 2 2 4.2-4.6"/></g>',
    "arrow.right.circle": '<g fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"><circle cx="8" cy="8" r="6.3"/><path d="M5 8h6M8.6 5.6 11 8l-2.4 2.4"/></g>',
    "shippingbox": '<g fill="none" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round"><path d="M8 1.8 14 4.6v6.8L8 14.2 2 11.4V4.6z"/><path d="M2 4.6 8 7.4l6-2.8M8 7.4v6.8"/></g>',
    "exclamationmark.circle.fill": '<circle cx="8" cy="8" r="7" fill="currentColor"/><path d="M8 4.2v4.6" stroke="var(--raise3)" stroke-width="1.7" stroke-linecap="round"/><circle cx="8" cy="11.4" r="1" fill="var(--raise3)"/>',
    "apple": '<path d="M11.2 8.5c0-1.6 1.3-2.4 1.4-2.5-.8-1.1-2-1.3-2.4-1.3-1-.1-2 .6-2.5.6s-1.3-.6-2.2-.6C4.4 4.7 3.3 5.4 2.7 6.5c-1.2 2.1-.3 5.2.9 6.9.6.8 1.2 1.7 2.1 1.7.8 0 1.2-.5 2.2-.5s1.3.5 2.2.5 1.5-.8 2-1.7c.6-.9.9-1.8.9-1.9 0 0-1.8-.7-1.8-3zM9.6 3.6c.4-.6.8-1.3.7-2.1-.7 0-1.5.5-2 1-.4.5-.8 1.3-.7 2 .8.1 1.5-.4 2-.9z" fill="currentColor"/>',
    "wifi": '<g fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"><path d="M1.6 6.2a9.2 9.2 0 0 1 12.8 0M3.8 8.6a6 6 0 0 1 8.4 0M6 11a2.8 2.8 0 0 1 4 0"/></g><circle cx="8" cy="13" r="1" fill="currentColor"/>',
    "cc": '<g fill="none" stroke="currentColor" stroke-width="1.3"><rect x="1.5" y="3" width="13" height="4.2" rx="2.1"/><rect x="1.5" y="8.8" width="13" height="4.2" rx="2.1"/></g><circle cx="11.9" cy="5.1" r="1.3" fill="currentColor"/><circle cx="4.1" cy="10.9" r="1.3" fill="currentColor"/>',
}


def icon(name, size=14, color=None, style=""):
    c = f"color:{color};" if color else ""
    return f'<svg width="{size}" height="{size}" viewBox="0 0 16 16" style="{c}{style}">{_I[name]}</svg>'


# ---------------------------------------------------------------- Keel mark and agent badges
KEEL_PATHS = [
    "M5 22.5 H60 Q57.6 29.6 51 32.8 Q46.6 34.6 40 34.6 H17.5 Q10.4 34 7.6 28.6 Z",
    "M31.5 34.2 H40 L35 47.6 H29.6 Z",
    "M23.5 49.6 Q23.5 47 26.6 47 H37.8 Q41.6 47 42.2 49.4 Q41.6 52.2 37.8 52.2 H26.6 Q23.5 52.2 23.5 49.6 Z",
    "M11.6 32.6 H15.4 L14.4 40.2 Q13.4 41.4 12.4 40.2 Z",
]


def keel_mark(size=15, color="currentColor", cls="mark"):
    """KeelMark(): the 64x64 viewBox centred and scaled to fit the frame (SwiftUI shape)."""
    p = "".join(f'<path d="{d}"/>' for d in KEEL_PATHS)
    return f'<svg class="{cls}" width="{size}" height="{size}" viewBox="0 0 64 64" fill="{color}">{p}</svg>'


def keel_mark_menubar(color, width=18, height=16):
    """MenuBarIcon.keelMark: cropped to the outline (x 5..60, y 22.5..52.2), fitted 18 pt wide in a 16 pt bar."""
    p = "".join(f'<path d="{d}"/>' for d in KEEL_PATHS)
    return (f'<svg width="{width}" height="{height}" viewBox="5 {22.5 - (55 * height / width - 29.7) / 2:.2f} 55 {55 * height / width:.2f}" '
            f'fill="{color}">{p}</svg>')


def badge(letter="C", style="filled", size=16, color="var(--text)"):
    """MenuBarIcon.drawBadge: filled square with the C cut out (Claude Code) or outlined square with X (Codex)."""
    n = next(_ids)
    if style == "filled":
        if letter == "C":
            cut = '<path d="M9.157 4.843 A3.05 3.05 0 1 0 9.157 9.157" fill="none" stroke="#000" stroke-width="1.75" stroke-linecap="round"/>'
        else:
            cut = f'<text x="7" y="9.6" text-anchor="middle" font-family="Inter, sans-serif" font-weight="800" font-size="8.9" fill="#000">{esc(letter)}</text>'
        return (f'<svg width="{size}" height="{size}" viewBox="0 0 14 14"><defs><mask id="bm{n}"><rect width="14" height="14" fill="#fff"/>{cut}</mask></defs>'
                f'<rect width="14" height="14" rx="3.5" fill="{color}" mask="url(#bm{n})"/></svg>')
    return (f'<svg width="{size}" height="{size}" viewBox="0 0 14 14"><rect x=".65" y=".65" width="12.7" height="12.7" rx="2.9" fill="none" stroke="{color}" stroke-width="1.3"/>'
            f'<path d="M4.6 4.6 9.4 9.4M9.4 4.6 4.6 9.4" stroke="{color}" stroke-width="1.55" stroke-linecap="round"/></svg>')


# ---------------------------------------------------------------- small views
def t(text, cls="t-body c-text", extra="", tag="span"):
    return f'<{tag} class="{cls}" style="{extra}">{text}</{tag}>'


def status_dot(color, size=8):
    return f'<span class="dot" style="width:{size}px;height:{size}px;background:{color}"></span>'


def hollow_dot(size=8):
    return f'<span class="hollow" style="width:{size}px;height:{size}px"></span>'


def hairline(inset=0, extra=""):
    return f'<div class="hl" style="margin:0 {inset}px;{extra}"></div>'


def tone_fill(tone):
    return {"neutral": "var(--text)", "good": "var(--goodFill)", "warn": "var(--warnFill)", "crit": "var(--critFill)"}[tone]


def tone_text(tone):
    return {"neutral": "var(--text)", "good": "var(--goodText)", "warn": "var(--warnText)", "crit": "var(--critText)"}[tone]


def tone_for(p):
    return "crit" if p >= 90 else ("warn" if p >= 70 else "neutral")


def minibar(fraction, tone="neutral", width=56, color=None):
    f = max(0.0, min(1.0, fraction))
    w = max(f * width, 3 if f > 0 else 0)
    c = color or tone_fill(tone)
    return (f'<span class="minibar" style="width:{width}px"><span class="tk"></span>'
            f'<span class="fl" style="width:{w:.2f}px;background:{c}"></span></span>')


def limit_meter(fraction, tone="neutral", pause_at=None, width=120):
    tick = ""
    if pause_at:
        tick = f'<span class="tick" style="left:{pause_at * width - 0.75:.2f}px"></span>'
    return f'<span class="meter" style="width:{width}px">{minibar(fraction, tone, width)}{tick}</span>'


def pill(text, tone="neutral"):
    cls = "" if tone == "neutral" else tone
    return f'<span class="pill {cls}">{esc(text)}</span>'


def tile(name):
    return f'<span class="tile">{icon(name, 15)}</span>'


def chevron(open_=False, size=10, color="var(--text2)", width=12, weight=2.1):
    svg = icon("chevron.right", size, color).replace('stroke-width="2.1"', f'stroke-width="{weight}"')
    return f'<span class="chev{" open" if open_ else ""}" style="width:{width}px">{svg}</span>'


def btn(label, kind="secondary", large=False, full=False, disabled=False, extra=""):
    cls = ["btn", "disabled" if disabled and kind != "ghost" else kind]
    if kind == "ghost" and disabled:
        cls.append("ghost disabled")
    if large or full:
        cls.append("lg")
    if full:
        cls.append("full")
    return f'<span class="{" ".join(cls)}" style="{extra}">{label}</span>'


def text_button(label, extra=""):
    return f'<span class="tbtn" style="{extra}">{esc(label)}</span>'


def icon_button(name, disabled=False):
    return f'<span class="iconbtn{" disabled" if disabled else ""}">{icon(name, 15)}</span>'


def switch(on, dim=False):
    return f'<span class="sw{" on" if on else ""}{" dim" if dim else ""}"></span>'


def checkbox(on=False, mixed=False):
    if on or mixed:
        return f'<span class="cb on">{icon("checkmark" if on else "minus", 9)}</span>'
    return '<span class="cb"></span>'


def stepper(value, can_dec=True, can_inc=True):
    m = icon("minus", 10)
    p = icon("plus", 10)
    return (f'<span class="stepper">{btn(m, "secondary", disabled=not can_dec)}'
            f'<span class="val t-name c-text">{esc(value)}</span>{btn(p, "secondary", disabled=not can_inc)}</span>')


def segmented(choices, selected, style="inset", full=False, disabled=False):
    segs = "".join(f'<span class="s{" on" if c == selected else ""}"><span class="ell">{esc(c)}</span></span>' for c in choices)
    cls = "seg" + (" bar" if style == "bar" else "") + (" full" if full else "") + (" disabled" if disabled else "")
    return f'<div class="{cls}">{segs}</div>'


def inline_menu(title):
    return (f'<span class="hs nw" style="gap:3px;padding:4px 0"><span class="t-label c-text">{esc(title)}</span>'
            f'{icon("chevron.down", 8, "var(--text3)")}</span>')


def section_header(title, trailing=None, word=None, word_tone="neutral", action=None):
    head = f'<span class="t-section c-text">{esc(title)}</span>'
    if word:
        head = f'<span class="t-section"><span class="c-text">{esc(title)}</span><span style="color:{tone_text(word_tone)}"> {DOT} {esc(word)}</span></span>'
    right = ""
    if action:
        right = text_button(action, "margin-left:auto")
    elif trailing:
        right = f'<span class="t-meta c-text3 tr">{esc(trailing)}</span>'
    return f'<div class="sh">{head}{right}</div>'


def row_group(inner, vpad=0, extra=""):
    return f'<div class="rg" style="padding:{vpad}px 0;{extra}"><div class="vs">{inner}</div></div>'


def divided(items, inset=0):
    out = []
    for i, it in enumerate(items):
        if i:
            out.append(hairline(inset))
        out.append(it)
    return "".join(out)


def disclosure_row(title, expanded=False, leading=None, trailing=None):
    lead = ""
    if leading == "hollow":
        lead = hollow_dot()
    elif leading:
        lead = f'<span style="width:8px;display:flex;justify-content:center;overflow:visible">{icon(leading, 12, "var(--warnFill)")}</span>'
    tr = f'<span class="t-caption c-text3 nw">{esc(trailing)}</span>' if trailing else ""
    return (f'<div class="dr">{lead}<span class="ttl t-meta c-text2 ell">{esc(title)}</span>{tr}'
            f'{chevron(expanded)}</div>')


def details_disclosure(title="Details", open_=False, content=""):
    body = f'<div style="margin-top:8px">{content}</div>' if open_ else ""
    return (f'<div class="vs"><div class="hs" style="gap:6px;padding:4px 0"><span class="t-label c-text2">{esc(title)}</span>'
            f'{chevron(open_)}</div>{body}</div>')


def empty_note(icon_name, title, subtitle=None, tone="neutral"):
    col = "var(--text3)" if tone == "neutral" else tone_fill(tone)
    sub = f'<span class="t-meta c-text2 ls2">{esc(subtitle)}</span>' if subtitle else ""
    return (f'<div class="hs top" style="gap:10px;padding:12px"><span style="width:16px;height:18px;display:flex;align-items:center;justify-content:center">{icon(icon_name, 15, col)}</span>'
            f'<div class="vs" style="gap:2px;flex:1"><span class="t-name c-text">{esc(title)}</span>{sub}</div></div>')


def setting_row(title, caption, control):
    cap = f'<span class="t-meta c-text3 ls2">{caption}</span>' if caption else ""
    return (f'<div class="hs" style="gap:12px;padding:12px"><div class="vs" style="gap:2px;flex:1;min-width:0">'
            f'<span class="t-body c-text">{title}</span>{cap}</div>{control}</div>')


def setting_block(title, caption, control):
    cap = f'<span class="t-meta c-text3 ls2">{caption}</span>' if caption else ""
    return (f'<div class="vs" style="gap:10px;padding:12px"><div class="vs" style="gap:2px">'
            f'<span class="t-body c-text">{title}</span>{cap}</div>{control}</div>')


def footnote(text):
    return f'<div class="t-meta c-text3 ls2" style="padding-top:10px">{text}</div>'


def stack(items, gap):
    return f'<div class="vs" style="gap:{gap}px">{"".join(i for i in items if i)}</div>'


# ---------------------------------------------------------------- UsageBars (compact, 300 pt wide)
def usage_bars(bars, letters, pace=None, width=300, compact=True):
    """bars: list of dicts {p: percent or None, today: bool, dot: bool}."""
    plot = 48 if compact else 96
    lane = 7
    n = len(bars)
    slot = width / n
    bw = max(slot - 4, 2)
    readings = [b["p"] for b in bars if b["p"] is not None]
    top = max(max(readings or [0]), pace or 0)
    ymax = max(20, -(-top // 5) * 5)
    cols = []
    for b in bars:
        if b["p"] is None:
            shape = f'<span style="width:{bw:.2f}px;height:1px;background:var(--text3);opacity:.4"></span>'
        else:
            h = max(min(b["p"], ymax) / ymax * plot, 2)
            if b.get("today"):
                shape = f'<span style="width:{bw:.2f}px;height:{h:.2f}px;border:1px solid var(--text2);border-radius:2px;box-sizing:border-box"></span>'
            else:
                shape = f'<span style="width:{bw:.2f}px;height:{h:.2f}px;background:var(--text3);border-radius:2px"></span>'
        dot = '<span style="width:5px;height:5px;border-radius:50%;background:var(--text2);margin-bottom:2px"></span>' if b.get("dot") else ""
        cols.append(f'<span style="width:{slot:.3f}px;height:{plot + lane}px;display:flex;flex-direction:column;align-items:center;justify-content:flex-end">{dot}{shape}</span>')
    pace_html = ""
    if pace:
        y = lane + plot - min(pace, ymax) / ymax * plot
        pace_html = (f'<svg width="{width}" height="{plot + lane}" style="position:absolute;left:0;top:0">'
                     f'<path d="M0 {y:.2f}H{width}" stroke="var(--text2)" stroke-width="1" stroke-dasharray="3 3"/></svg>')
    plot_html = (f'<div style="position:relative;width:{width}px;height:{plot + lane}px">'
                 f'<span style="position:absolute;left:0;bottom:0;width:{width}px;height:1px;background:var(--line)"></span>'
                 f'<div style="position:absolute;left:0;top:0;display:flex;align-items:flex-end">{"".join(cols)}</div>{pace_html}</div>')
    lets = "".join(f'<span class="t-caption c-text3" style="width:{slot:.3f}px;text-align:center">{l}</span>' for l in letters)
    return f'<div class="vs" style="gap:6px;width:{width}px">{plot_html}<div class="hs">{lets}</div></div>'


# ---------------------------------------------------------------- ConfirmCard
def confirm_card(title, message, details, confirm_label, destructive=False, folded=False):
    lines = "".join(f'<div class="hs base t-meta" style="gap:6px"><span class="c-text3">•</span><span class="c-text2">{esc(l)}</span></div>' for l in details)
    lines_box = f'<div class="vs" style="gap:4px">{lines}</div>'
    if len(details) > 4:
        lines_box = f'<div class="scroll">{lines_box}</div>'
    dl = f'<div class="dl">{lines_box}</div>' if details else ""
    if folded and details:
        dl = details_disclosure("Details", False)
    return (f'<div class="scrim"><div class="ccard"><div class="vs" style="gap:4px"><span class="t-title c-text">{esc(title)}</span>'
            f'<span class="t-body c-text2 ls2">{esc(message)}</span></div>{dl}'
            f'<div class="hs" style="gap:8px"><span class="sp"></span>{btn("Cancel", "secondary", large=True)}'
            f'{btn(esc(confirm_label), "destructive" if destructive else "primary", large=True)}</div></div></div>')
