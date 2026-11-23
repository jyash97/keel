# chrome.py — the panel shell (PanelView: header, tab bar, content, footer), the menu bar item
# (MenuBarIcon) and the desktop + NSPopover framing for screenshots.
import os
from lib import *
from lib import _ids

ROOT = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(ROOT, "src")

AMBER = "#F5B53D"   # MenuBarIcon.amber (0.96, 0.71, 0.24)
RED = "#F0544A"     # MenuBarIcon.red (0.94, 0.33, 0.29)


# ---------------------------------------------------------------- menu bar item
def attention_mark(kind):
    if kind == "warning":
        return f'<svg width="5" height="5" viewBox="0 0 5 5" style="margin-left:4px"><circle cx="2.5" cy="2.5" r="2.5" fill="{AMBER}"/></svg>'
    if kind == "critical":
        n = next(_ids)
        return (f'<svg width="8" height="8" viewBox="0 0 8 8" style="margin-left:4px"><defs><mask id="am{n}"><rect width="8" height="8" fill="#fff"/>'
                f'<text x="4" y="6.6" text-anchor="middle" font-family="Inter, sans-serif" font-weight="900" font-size="7" fill="#000">!</text></mask></defs>'
                f'<circle cx="4" cy="4" r="4" fill="{RED}" mask="url(#am{n})"/></svg>')
    return ""


def menubar_usage(usages, attention=None, ink="#fff", more=0):
    """usages: list of (letter, style, percent)."""
    parts = []
    for i, (letter, style, pct) in enumerate(usages):
        tone = tone_for(pct)
        col = RED if tone == "crit" else (AMBER if tone == "warn" else ink)
        parts.append(f'<span style="display:inline-flex;align-items:center;margin-right:{8 if i < len(usages) - 1 or more else 0}px">'
                     f'{badge(letter, style, 14, ink)}<span style="margin-left:3px;font:500 12px/16px var(--font);font-variant-numeric:tabular-nums;color:{col}">{pct}%</span></span>')
    if more:
        parts.append(f'<span style="font:500 10px/16px var(--font);color:{ink};opacity:.75">+{more}</span>')
    return f'<span style="display:inline-flex;align-items:center;height:16px">{"".join(parts)}{attention_mark(attention)}</span>'


def menubar_keel(attention=None, ink="#fff"):
    return f'<span style="display:inline-flex;align-items:center;height:16px">{keel_mark_menubar(ink)}{attention_mark(attention)}</span>'


def menubar_memory(fraction, pressure="normal", attention=None, ink="#fff"):
    col = {"normal": ink, "warning": AMBER, "critical": RED}[pressure]
    blocks = []
    bh, gap = 3.6, 1.6
    oy = (16 - (3 * bh + 2 * gap)) / 2
    for i in range(3):
        y = 16 - (oy + i * (bh + gap)) - bh   # block 0 is the bottom one
        part = min(max(fraction * 3 - i, 0), 1)
        n = next(_ids)
        blocks.append(f'<clipPath id="mc{n}"><rect x="2" y="{y:.2f}" width="12" height="{bh}" rx="1.2"/></clipPath>'
                      f'<rect x="2" y="{y:.2f}" width="12" height="{bh}" rx="1.2" fill="{col}" fill-opacity=".28"/>'
                      f'<rect x="2" y="{y:.2f}" width="{12 * part:.2f}" height="{bh}" fill="{col}" clip-path="url(#mc{n})"/>')
    return (f'<span style="display:inline-flex;align-items:center;height:16px"><svg width="16" height="16" viewBox="0 0 16 16">{"".join(blocks)}</svg>'
            f'{attention_mark(attention)}</span>')


def menubar(theme, keel_item, open_=True, app="Terminal", clock="Wed 18 Nov  2:40 PM"):
    ink = "#fff" if theme == "dark" else "#111"
    menus = "".join(f"<span>{m}</span>" for m in ["Shell", "Edit", "View", "Window", "Help"])
    battery = (f'<svg width="25" height="12" viewBox="0 0 25 12"><rect x=".5" y=".5" width="21" height="11" rx="3" fill="none" stroke="{ink}" stroke-opacity=".5"/>'
               f'<rect x="2" y="2" width="14" height="8" rx="1.6" fill="{ink}"/><rect x="22.6" y="4" width="1.6" height="4" rx=".8" fill="{ink}" fill-opacity=".5"/></svg>')
    return (f'<div class="mbar">{icon("apple", 15, ink)}<b>{app}</b>{menus}'
            f'<div class="right"><span class="keel{" open" if open_ else ""}" id="keelitem">{keel_item}</span>'
            f'{battery}{icon("wifi", 15, ink)}{icon("cc", 15, ink)}<span class="nw">{clock}</span></div></div>')


# ---------------------------------------------------------------- panel pieces
def header(pill_label="Work", pill_color="var(--profile0)", mem_text="Memory is fine", mem_tone="good",
           settings_on=False, onboarding=False, skip=True):
    if onboarding:
        sk = text_button("Skip for now") if skip else ""
        return (f'<div class="hdr" style="margin:12px 16px 0 16px;gap:6px">{keel_mark(15, "currentColor", "")}'
                f'<span class="t-title c-text">Keel</span><span class="sp"></span>{sk}</div>')
    pill_html = ""
    if pill_label:
        pill_html = (f'<span class="acct-pill">{status_dot(pill_color, 8)}<span class="lbl t-label c-text ell">{esc(pill_label)}</span>'
                     f'{icon("chevron.down", 9, "var(--text2)")}</span>')
    return (f'<div class="hdr">{keel_mark(15)}<span class="appname t-title c-text">Keel</span>{pill_html}'
            f'<span class="sp" style="min-width:4px"></span><span class="mem">{status_dot(tone_fill(mem_tone), 7)}'
            f'<span class="t-meta c-text2">{esc(mem_text)}</span></span>'
            f'<span class="gear{" on" if settings_on else ""}">{icon("slider.horizontal.3", 15)}</span></div>')


def tabbar(selected):
    return f'<div class="tabbar">{segmented(["Now", "Memory", "Cleanup", "Skills"], selected, style="bar", full=True)}</div>'


def awake_footer(on=True, holding=True, line=None, subline=None):
    if line is None:
        line = ("Keeping your Mac awake while agents work · stops at 25% battery" if holding
                else ("Agent Awake is on · no agent is working" if on else "Agent Awake is off"))
    lit = on and holding
    sub = f'<span class="t-caption c-text3">{esc(subline)}</span>' if subline else ""
    return (f'{hairline()}<div class="hs" style="gap:12px;padding:12px 14px 12px 16px;background:var(--bg);flex:none">'
            f'<span style="width:18px;display:flex;justify-content:center">{icon("laptopcomputer", 17, "var(--goodFill)" if lit else "var(--text2)")}</span>'
            f'<div class="vs" style="gap:2px;flex:1;min-width:0"><span class="t-meta" style="color:{"var(--text)" if lit else "var(--text2)"}">{esc(line)}</span>{sub}</div>'
            f'<span style="width:8px"></span>{switch(on)}</div>')


def panel(content, tab="Now", hdr=None, footer=None, overlay="", full=False, scroll_to=None, scroll_px=None, scroll_add=None,
          sticky="", onboarding=False, extra_style=""):
    hdr = hdr if hdr is not None else header()
    footer = footer if footer is not None else awake_footer()
    tb = "" if onboarding else tabbar(tab)
    attrs = ""
    if scroll_to:
        attrs += f' data-scroll-to="{scroll_to}"'
    if scroll_add:
        attrs += f' data-scroll-add="{scroll_add}"'
    if scroll_px:
        attrs += f' data-scroll-px="{scroll_px}"'
    if onboarding:
        body = content
    else:
        body = f'<div class="content"{attrs}><div class="inner">{content}</div></div>{sticky}{footer}'
    return f'<div class="panel{" full" if full else ""}" style="{extra_style}">{hdr}{tb}{body}{overlay}</div>'


# ---------------------------------------------------------------- page framing
def popover(panel_html, x, y, theme, arrow_x=None, width=380):
    """An NSPopover under the status item: arrow at the top pointing to the item, then the panel."""
    bg = "#17181B" if theme == "dark" else "#F7F7F5"
    ax = arrow_x if arrow_x is not None else width / 2
    arrow = (f'<svg class="arrow" style="left:{ax - 11}px" viewBox="0 0 22 10"><path d="M0 10 C5 10 8 1 11 1 C14 1 17 10 22 10Z" fill="{bg}"/></svg>')
    return f'<div class="pop" style="left:{x}px;top:{y}px;width:{width}px">{arrow}<div class="body">{panel_html}</div></div>'


SCRIPT = """
<script>
document.querySelectorAll('.midtrunc').forEach(el => {
  const full = el.textContent; if (el.scrollWidth <= el.clientWidth) return;
  let keep = full.length - 1;
  while (keep > 2) { const a = Math.ceil(keep/2), b = Math.floor(keep/2);
    el.textContent = full.slice(0,a) + '\u2026' + full.slice(full.length-b); if (el.scrollWidth <= el.clientWidth) break; keep--; }
});
// ViewThatFits in a group header: a title cut beside the small bar drops the bar (the size keeps its column).
document.querySelectorAll('.vtf').forEach(l => { const t = l.querySelector('.gt'), b = l.querySelector('.vtf-bar');
  if (t && b && t.scrollWidth > t.clientWidth + 0.5) b.style.display = 'none'; });
// IntroScroll: the bottom fade shows only while more content is below the visible part.
document.querySelectorAll('.introscroll').forEach(sc => { const f = sc.querySelector('.introfade');
  if (f) f.style.opacity = (sc.scrollHeight - sc.scrollTop > sc.clientHeight + 2) ? 1 : 0; });
document.querySelectorAll('[data-scroll-to]').forEach(c => {
  const t = c.querySelector('#' + c.dataset.scrollTo); if (!t) return;
  const inner = c.querySelector('.inner');
  c.scrollTop = t.getBoundingClientRect().top - inner.getBoundingClientRect().top + (+c.dataset.scrollAdd || 0);
});
document.querySelectorAll('[data-scroll-px]').forEach(c => { c.scrollTop = +c.dataset.scrollPx; });
</script>"""


def write_page(name, body, theme="dark", w=900, h=700, extra_css=""):
    html = f"""<!doctype html><html><head><meta charset="utf-8">
<link rel="stylesheet" href="tokens.css"><link rel="stylesheet" href="keel.css">
<style>{extra_css}</style></head>
<body data-theme="{theme}"><div id="shot" class="desk {theme}" data-theme="{theme}" style="width:{w}px;height:{h}px">{body}</div>{SCRIPT}</body></html>"""
    path = os.path.join(SRC, name + ".html")
    with open(path, "w") as f:
        f.write(html)
    return path


def panel_page(name, panel_html, keel_item, theme="dark", h=None, w=860, extra_css=""):
    """A desktop with the menu bar and the panel open under Keel's status item (arrow centred on the item)."""
    mb = menubar(theme, keel_item)
    pop = popover(panel_html, 0, 26, theme)
    height = h or (26 + 9 + 600 + 36)
    js = """<script>
const it=document.getElementById('keelitem').getBoundingClientRect(); const pop=document.querySelector('.pop');
pop.style.left=Math.max(10, Math.round(it.left+it.width/2-190))+'px';
if (!document.querySelector('#shot').dataset.fixed) {
  const b=pop.querySelector('.body').getBoundingClientRect(); const s=document.querySelector('#shot');
  s.style.height=Math.max(parseInt(s.style.height), Math.ceil(b.bottom)+30)+'px';
}
</script>"""
    return write_page(name, mb + pop + js, theme, w, height, extra_css)
