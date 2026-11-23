# screens_more.py — 08/09 Settings, 10 Onboarding, 11 Notifications.
import math
from lib import *
from lib import _ids
from chrome import *
from screens_now import mb_busy


# ---------------------------------------------------------------- Settings
def hint(text):
    return f'<div class="t-meta c-text2 ls2" style="padding-top:10px">{esc(text)}</div>'


def settings_content(advanced=True):
    title = f'<div class="hs"><span class="t-title c-text">Settings</span><span class="sp"></span>{btn("Done", "secondary")}</div>'
    acct_row = (f'<div class="hs" style="gap:8px;padding:12px"><div class="hs" style="gap:10px;flex:1;min-width:0">{status_dot("var(--profile0)", 10)}'
                f'<div class="vs" style="gap:2px"><span class="t-name c-text">Work</span><span class="t-meta c-text3">Claude signed in · Limits on</span></div></div>'
                f'{pill("Current")}<span style="width:20px;height:28px;display:flex;align-items:center;justify-content:center">{chevron(False, width=20)}</span></div>')
    add = row_group(f'<div class="hs" style="gap:8px;padding:12px"><span class="t-body c-text3 hs" style="flex:1;height:28px;padding:0 10px;border-radius:7px;background:var(--bg)">New account name, for example Client X</span>{btn("Add", "secondary")}</div>')
    accounts = (f'<div class="vs" style="gap:20px" id="accounts"><div class="vs">{section_header("Accounts")}{row_group(acct_row)}<div style="padding-top:10px">{add}</div></div>'
                + row_group(setting_row("New terminals use the selected account", "Every new terminal starts with the account you pick. Terminals that are already open keep theirs.", switch(True)))
                + "</div>")
    alerts_rows = [
        setting_row("Notifications are on", "Sends one banner the way “an agent needs you” does.", btn("Send test", "secondary")),
        setting_row("An agent finishes", "When Claude Code or Codex ends a turn and waits for you.", switch(False)),
        setting_row("Something stays quiet for a while", "When quiet processes or idle agent sessions hold a lot of memory.", switch(True)),
        setting_row("Tell me when a subagent may be stuck", "When a helper agent has made no progress for a while. The Now tab shows it either way.", switch(True)),
        setting_row("Answer permission prompts in Keel", "Allow or deny what an agent wants to run from Keel or its notification. Without an answer, the agent asks in its terminal as usual.", switch(True)),
        setting_block("Memory alert", "Tell me when memory gets tight.", segmented(["Off", "When very tight", "When it gets tight"], "When it gets tight", full=True)),
    ]
    alerts = (f'<div class="vs" id="alerts">{section_header("Alerts and prompts")}{row_group(divided(alerts_rows, 12))}'
              + hint("One more step for Codex: in a Codex session, type /hooks and choose Trust for Keel. Until then Codex asks in its terminal.")
              + f'<div style="padding-top:2px">{details_disclosure()}</div>'
              + footnote("Keel always tells you when an agent needs you.") + "</div>")
    pause_rows = (setting_block("Near a limit", "When you reach a limit, Claude Code and Codex pause before their next step.", segmented(["Off", "At 90%", "Custom"], "Custom", full=True))
                  + f'<div style="padding:0 12px 8px 12px">{details_disclosure("Custom levels and budgets")}</div>'
                  + hairline(12)
                  + setting_block("When memory is tight", "Agents wait before their next step and carry on when memory frees up.",
                                  segmented(["Off", "When very tight", "As soon as it gets tight"], "When very tight", full=True))
                  + hairline(12)
                  + setting_row("Also freeze running commands", "When memory is very tight, builds and servers your agents started pause for up to 90 s at a time.", switch(True)))
    pause = (f'<div class="vs" id="pause">{section_header("Pause agents")}{row_group(pause_rows)}'
             + footnote("Agents finish their current step, then pause. Resume them on the Now tab.")
             + f'<div style="padding-top:2px">{details_disclosure()}</div></div>')
    mac_rows = (setting_row("Open at login", None, switch(True)) + hairline(12)
                + setting_row("Let the Mac sleep below", "Agent Awake lets your Mac sleep at or below this battery level. A lid-closed run keeps the level it started with.", stepper("25%"))
                + hairline(12)
                + setting_row("Keep running with the lid closed", "Asks for your password when a run starts. Works with Agent Awake. Use it on a desk with airflow, never in a bag.", switch(True))
                + hairline(12)
                + setting_row("Longest run", "Normal sleep comes back after this long.", stepper("4 h"))
                + hairline(12)
                + '<div class="t-meta c-text2 ls2" style="padding:12px">Lid-closed mode starts when an agent works</div>'
                + hairline(12)
                + '<div class="vs" style="gap:4px;padding:12px"><span class="t-meta c-text2 ls2">Last lid-closed run: passed today 1:52 pm · 1 h 12 min</span>'
                  '<span class="t-meta c-text3 ls2">To test it: start an agent, close the lid for a minute, then open it. Keel checks it.</span></div>')
    mac = (f'<div class="vs" id="mac">{section_header("Mac")}{row_group(mac_rows)}'
           + footnote("Closing the lid puts a MacBook to sleep unless lid-closed mode is running, or it has power, an external display and a keyboard or mouse attached.")
           + f'<div style="padding-top:2px">{details_disclosure()}</div></div>')
    appearance = (f'<div class="vs" id="appearance">{section_header("Appearance")}'
                  + row_group(setting_block("Theme", "Applies right away. The menu bar icon always follows the menu bar.", segmented(["Match system", "Light", "Dark"], "Match system", full=True))
                              + hairline(12)
                              + setting_block("Menu bar shows", "Memory draws three blocks that fill as memory is used.", segmented(["AI limits", "Memory"], "AI limits", full=True)))
                  + "</div>")
    adv = f'<div id="advanced">{row_group(disclosure_row("Advanced", advanced))}</div>'
    blocks = [title, accounts, alerts, pause, mac, appearance, adv]
    if advanced:
        resets = (f'<div class="vs">{section_header("Usage limit resets")}'
                  + row_group(setting_row("Usage limits reset early", "When Codex or Claude usage falls back before its window was due.", switch(True)) + hairline(12)
                              + setting_row("Scheduled resets too", "A reset at the time the window was due.", switch(False)) + hairline(12)
                              + '<div class="vs" style="gap:6px;padding:12px"><div class="hs"><span class="t-body c-text">Recent resets</span></div><span class="t-meta c-text3">None noticed yet</span></div>')
                  + footnote("Keel notices a reset the next time Codex or Claude reports usage.") + "</div>")
        line = 'if [ -f "$HOME/Library/Application Support/Keel/active-account.sh" ]; then . "$HOME/Library/Application Support/Keel/active-account.sh"; fi'
        terms = (f'<div class="vs">{section_header("Terminals and apps")}'
                 + row_group(setting_row("Apps opened from the Dock use the selected account too", "VS Code, Cursor and other apps do not read your shell files. This sets the account for every app you open next. Apps that are already open keep theirs until restarted. Off by default.", switch(False))
                             + hairline(12)
                             + setting_block("Open terminal in", "Automatic uses iTerm2 only when most of your sessions run there. The first time, macOS asks if Keel may control the terminal.", segmented(["Automatic", "Terminal", "iTerm2"], "Automatic", full=True))
                             + hairline(12)
                             + f'<div class="vs" style="gap:6px;padding:12px"><span class="t-body c-text">New terminals: Connected</span><span class="t-meta c-text3">Or add this line yourself to ~/.zshrc</span>'
                               f'<span class="t-monoS c-text2" style="padding:8px;border-radius:8px;background:var(--bg);overflow-wrap:anywhere">{esc(line)}</span><div class="hs">{btn("Copy line", "ghost")}</div></div>')
                 + footnote("The selected account is the one new terminals use. Switching never touches a sign-in: Keel only sets CLAUDE_CONFIG_DIR and CODEX_HOME.") + "</div>")
        thresholds = (f'<div class="vs" id="thresholds">{section_header("Thresholds")}'
                      + row_group(setting_row("Fast-growth alert", "Tell me when something grows by 2 GB in about 11 minutes", stepper("2 GB")) + hairline(12)
                                  + setting_block("Offer to stop after quiet for", "How long something an agent left running stays quiet before Keel offers to stop it.", segmented(["30 min", "1 hour", "2 hours"], "1 hour", full=True))
                                  + hairline(12)
                                  + setting_block("Counts as stuck after", "No progress for this long, with no tool running.", segmented(["5 min", "10 min", "20 min", "30 min"], "10 min", full=True)))
                      + "</div>")
        updates = (f'<div class="vs" id="updates">{section_header("Updates")}'
                   + row_group(setting_row("Check for updates", "Once a day Keel fetches one small file that names the newest version. Nothing is sent but the request. Keel never downloads or installs anything.", switch(True))) + "</div>")
        blocks += [resets, terms, thresholds, updates]
    return f'<div class="vs" style="gap:20px">{"".join(blocks)}</div>'


def settings_header():
    return header(settings_on=True)


# ---------------------------------------------------------------- Onboarding
def water_svg(w=380, colors=None):
    c = colors
    H, S = 92, 54
    waves = [(60, 3, 0, 1.3, .85, 14), (40, 2, 1, 1, .55, 31), (88, 3.6, -.5, .9, .4, 52), (32, 1.4, 2, .8, .35, 7)]
    wl = []
    for length, amp, off, width, op, shift in waves:
        pts = []
        x = -length
        while x <= w + length:
            pts.append(f"{x:.1f},{S + off + amp * math.sin((x + shift) / length * 2 * math.pi):.2f}")
            x += 2
        wl.append(f'<polyline points="{" ".join(pts)}" fill="none" stroke="{c["wave"]}" stroke-opacity="{op}" stroke-width="{width}" stroke-linecap="round"/>')
    above = [
        ("M110.6 17 C97 41 72 76 47 96.6 L110.6 96.6 Z", "sail", "ink", 1.4, 1),
        ("M110.6 44 C101 60 88 77 74 89", None, "ink", .8, .3),
        ("M110.6 70 C105 78 99 85 92 91", None, "ink", .8, .3),
        ("M115.4 21 C128.6 47 151 74 175.4 94.6 L116.8 96 Z", "sail2", "ink", 1.4, 1),
        ("M111.6 8 L113.4 8 L113.6 101 L111.4 101 Z", "ink", None, 0, 1),
        ("M113.4 8.6 C118 9.4 122 10.2 127 11.8 C122 13.2 118 14.2 113.4 15 Z", "flag", "ink", 1, 1),
        ("M18 90.6 L31 93.2 C31.8 93.4 31.8 94.6 31 94.6 L18 92.6 Z", "ink", None, 0, 1),
        ("M18.6 96.4 L23.4 96.8 L23.8 102 L19.2 101.6 Z", "ink", None, 0, 1),
        ("M10.6 98.4 L15.8 98.4 L15.2 121 L11.2 121 Z", "metal", "ink", 1, 1),
        ("M20.4 90.4 C20.4 87.6 18.6 86 15.6 86 L9.6 86.4 C7 86.6 5.6 88.4 5.8 91 L6.4 95.8 C6.6 97.6 7.8 98.6 9.6 98.6 L18.4 98.6 C19.8 98.6 20.4 97.8 20.4 96.4 Z", "hull", "ink", 1.2, 1),
        ("M8 90.4 C8.6 88.8 9.8 88.2 11.6 88.1 L15.6 88", None, "trim", 1, .8),
        ("M20 99 C70 102.4 130 102.4 182 94 C181.2 101.6 177.4 108.6 170 113 C140 120.4 70 120.4 36 113 L20 99 Z", "hull", "ink", 1.4, 1),
        ("M24.5 104.4 C70 106.8 132 106.6 179.4 99.8", None, "trim", 2.2, 1),
        ("M30 109.6 C70 112.6 132 112.2 174 106.2", None, "ink", .8, .25),
    ]
    below = ["M20 99 C70 102.4 130 102.4 182 94 C181.2 101.6 177.4 108.6 170 113 C140 120.4 70 120.4 36 113 L20 99 Z",
             "M101 117.6 L117 117 L108.6 152.4 L101.4 152.4 Z",
             "M123 156 C123 152.2 117 151 111 151 L92 152 C87.5 152.6 84 154.6 81 156 C84 157.4 87.5 159.4 92 160 L111 161 C117 161 123 159.8 123 156 Z",
             "M46 115 L54 115 L52.2 138 C51.8 140.6 48.6 140.6 48.2 138 Z",
             "M10.6 98.4 L15.8 98.4 L15.2 121 L11.2 121 Z", "M6.2 120.6 L19 120.6 L19 122 L6.2 122 Z",
             "M8.4 123.6 C8.4 122.6 10 122 12.4 122 L18.6 122.3 C20.6 122.6 21.4 123.8 21.4 125 C21.4 126.2 20.6 127.3 18.6 127.6 L12.4 127.9 C10 127.9 8.4 127.4 8.4 126.4 Z",
             "M13.2 127.6 L16.4 127.6 L15 133.6 L14 133.6 Z"]
    ab = "".join(f'<path d="{d}" fill="{c[f] if f else "none"}" stroke="{c[s] if s else "none"}" stroke-width="{lw}" opacity="{op}" stroke-linejoin="round" stroke-linecap="round"/>'
                 for d, f, s, lw, op in above)
    bl = "".join(f'<path d="{d}" fill="{c["under"]}"/>' for d in below)
    ox = w * 0.66 - 100 * 0.5
    oy = S - 110 * 0.5
    n = next(_ids)
    return f'''<svg width="{w}" height="{H}" viewBox="0 0 {w} {H}" style="display:block">
<defs><linearGradient id="wg{n}" x1="0" y1="{S}" x2="0" y2="{H}" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="{c['waterTop']}"/><stop offset=".88" stop-color="{c['bg']}"/></linearGradient>
<radialGradient id="gl{n}" cx="{w/2}" cy="{S}" r="{w*0.6}" gradientUnits="userSpaceOnUse" gradientTransform="translate(0 {S}) scale(1 {((H-S)*0.75)/(w*0.6):.4f}) translate(0 {-S})"><stop offset="0" stop-color="{c['glow']}" stop-opacity="{c['glowA']}"/><stop offset=".72" stop-color="{c['glow']}" stop-opacity="0"/></radialGradient>
<clipPath id="ca{n}"><rect x="-20" y="-20" width="240" height="130"/></clipPath><clipPath id="cb{n}"><rect x="-20" y="110" width="240" height="80"/></clipPath>
<linearGradient id="fm{n}" x1="0" y1="110" x2="0" y2="165" gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="#fff" stop-opacity=".9"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></linearGradient>
<mask id="mk{n}" maskUnits="userSpaceOnUse" x="-20" y="100" width="240" height="90"><rect x="-20" y="100" width="240" height="90" fill="url(#fm{n})"/></mask></defs>
<rect x="0" y="0" width="{w}" height="{S}" fill="{c['bg']}"/>
<rect x="0" y="{S}" width="{w}" height="{H-S}" fill="url(#wg{n})"/><rect x="0" y="{S}" width="{w}" height="{H-S}" fill="url(#gl{n})"/>
{"".join(wl)}
<g transform="translate({ox:.1f} {oy:.1f}) scale(.5)"><g clip-path="url(#ca{n})">{ab}</g><g clip-path="url(#cb{n})" mask="url(#mk{n})">{bl}</g></g></svg>'''


BOAT = {
    "dark": dict(sail="#EBD3C6", sail2="#D8B3A2", ink="#06123A", flag="#E9B43C", metal="#8E9BC4", hull="#E8694A", trim="#F6E9E0",
                 under="rgba(206,214,228,0.5)", wave="#8EC1FF", waterTop="#173A5E", glow="rgb(52,110,178)", glowA=.42, bg="#17181B"),
    "light": dict(sail="#FFEDE3", sail2="#FFD2BE", ink="#0B2A72", flag="#FFC43D", metal="#C5D0F2", hull="#FF7550", trim="#FFFFFF",
                  under="rgba(26,32,44,0.24)", wave="#3D7CC4", waterTop="#D7E5F3", glow="rgb(150,196,240)", glowA=.45, bg="#F7F7F5"),
}


def screen_heading(eyebrow, title, subtitle):
    return (f'<div class="vs"><span class="t-monoS c-text3" style="padding-bottom:6px">{eyebrow}</span>'
            f'<span class="c-text" style="font:600 20px/24px var(--font);letter-spacing:-0.3px">{esc(title)}</span>'
            f'<span class="t-body c-text2 ls2" style="padding-top:6px">{esc(subtitle)}</span></div>')


def goal_row(title, caption, on):
    return (f'<div class="hs top" style="gap:12px;padding:10px 12px"><span style="padding-top:1px">{checkbox(on)}</span>'
            f'<div class="vs" style="gap:2px;flex:1"><span class="t-name c-text">{esc(title)}</span><span class="t-caption c-text3">{esc(caption)}</span></div></div>')


def onboarding_panels(theme):
    goals = [("Don’t run out of usage", "See your limits in the menu bar. Agents pause at 90% so work isn’t cut off.", True),
             ("Know when an agent needs me", "A notification when an agent waits or asks a question, with a jump to it.", True),
             ("Keep my Mac fast", "Pause agents when memory is very tight.", True),
             ("Free up disk space", "Find old copies of projects agents made. Nothing is removed without you.", False),
             ("Keep the Mac awake on long runs", "Only while an agent works. Stops at 25% battery.", False)]
    s1 = (f'<div class="vs" style="flex:1;min-height:0"><div class="introscroll"><div style="padding:16px 20px 8px 20px">'
          f'{screen_heading("1 of 3", "What do you want Keel to do?", "Pick what helps. You can change any of it later.")}'
          f'<div class="t-meta c-text2" style="padding-top:14px">Found Claude Code and Codex · 2 agents running</div>'
          f'<div style="padding-top:10px">{row_group(divided([goal_row(*g) for g in goals], 12))}</div></div><div class="introfade"></div></div>'
          f'<div style="padding:12px 20px;flex:none">{btn("Set up 3 things", "primary", full=True)}</div>'
          f'<div style="flex:none">{water_svg(380, BOAT[theme])}</div></div>')
    bullets = ["Adds a status line and hooks to Claude Code (a backup is kept)",
               "Pauses agents at 90% of a limit",
               "Pauses agents when memory is very tight, and alerts you only then",
               "Asks macOS to allow notifications"]
    bl = "".join(f'<div class="hs top" style="gap:10px"><span style="width:5px;height:5px;border-radius:50%;background:var(--text3);margin-top:6px;flex:none"></span>'
                 f'<span class="t-body c-text">{esc(b)}</span></div>' for b in bullets)
    s2 = (f'<div class="vs" style="flex:1;min-height:0"><div class="introscroll"><div style="padding:16px 20px 8px 20px">'
          f'{screen_heading("2 of 3", "Here’s what changes", "Keel does only what is listed here. You can undo each change in Settings.")}'
          f'<div class="vs" style="gap:10px;padding:14px;margin-top:16px;background:var(--raise);border-radius:10px">{bl}</div>'
          f'<div style="padding-top:12px">{details_disclosure()}</div></div><div class="introfade"></div></div>'
          f'<div class="hs" style="padding:16px 20px;flex:none">{btn("Back", "ghost")}<span class="sp"></span>{btn("Turn on", "primary", large=True)}</div></div>')
    done = [("Don’t run out of usage", "Limits on for Claude Code · numbers appear after Claude’s next reply"),
            ("Know when an agent needs me", "Notifications on · Keel tells you when an agent waits or asks"),
            ("Keep my Mac fast", "Agents pause when memory is very tight")]
    dr = [f'<div class="hs top" style="gap:10px;padding:10px 12px"><span style="width:14px;height:16px;display:flex;align-items:center;justify-content:center">{icon("checkmark", 11, "var(--goodFill)")}</span>'
          f'<div class="vs" style="gap:2px;flex:1"><span class="t-name c-text">{esc(a)}</span><span class="t-caption c-text3">{esc(b)}</span></div></div>' for a, b in done]
    switches = row_group(f'<div class="hs" style="gap:12px;padding:10px 12px"><div class="vs" style="gap:2px;flex:1"><span class="t-body c-text">Open at login</span><span class="t-caption c-text3">Keel starts when you log in, so limits are always in view.</span></div>{switch(True)}</div>'
                         + hairline(12)
                         + f'<div class="hs" style="gap:12px;padding:10px 12px"><div class="vs" style="gap:2px;flex:1"><span class="t-body c-text">Share anonymous usage stats</span><span class="t-caption c-text3">Off by default. No names, paths or code. You can change it in Settings.</span></div>{switch(False)}</div>')
    codex = (f'<div class="hs top" style="gap:8px;padding:12px;margin-top:10px;background:var(--warnSoft);border-radius:10px">'
             f'<span style="padding-top:1px">{icon("arrow.right.circle", 13, "var(--warnText)")}</span>'
             f'<span class="t-meta c-text">One more step for Codex: in a Codex session, type /hooks and choose Trust for Keel.</span></div>')
    s3 = (f'<div class="vs" style="flex:1;min-height:0"><div class="introscroll"><div style="padding:16px 20px 8px 20px">'
          f'{screen_heading("3 of 3", "You’re set.", "Here is what happened.")}<div style="padding-top:16px">{row_group(divided(dr, 12))}</div>{codex}'
          f'<div style="padding-top:14px">{switches}</div>'
          f'<div class="t-caption c-text3" style="padding-top:14px">Now: limits and sessions · Memory: what uses RAM · Cleanup: old worktrees · Skills: what agents can use</div>'
          f'<div style="padding-top:14px;display:flex;flex-direction:column;gap:8px"><div class="t-caption c-text3">Keel is free and needs no sign-up.</div>'
          f'<div class="t-caption c-text2" style="line-height:1.35">If Keel helps, a star on GitHub helps other people find it. And if you’re feeling generous, you can sponsor its work.</div>'
          f'<div style="display:flex;gap:8px">{btn("☆&nbsp; Star on GitHub")}{btn("♡&nbsp; Sponsor")}</div></div>'
          f'</div><div class="introfade"></div></div>'
          f'<div style="padding:12px 20px;flex:none">{btn("Open Keel", "primary", full=True)}</div>'
          f'<div style="flex:none">{water_svg(380, BOAT[theme])}</div></div>')
    global ONBOARDING_BODIES
    ONBOARDING_BODIES = [s1, s2, s3]
    out = []
    for i, body in enumerate([s1, s2, s3]):
        hdr = header(onboarding=True, skip=i < 2)
        out.append(f'<div class="panel">{hdr}{body}</div>')
    return out


def build_onboarding():
    theme = "dark"
    panels = onboarding_panels(theme)
    bg = "#17181B"
    items = []
    for i, p in enumerate(panels):
        x = 30 + i * 410
        arrow = f'<svg class="arrow" style="left:179px" viewBox="0 0 22 10"><path d="M0 10 C5 10 8 1 11 1 C14 1 17 10 22 10Z" fill="{bg}"/></svg>'
        items.append(f'<div class="pop" style="left:{x}px;top:20px;width:380px">{arrow}<div class="body">{p}</div></div>')
    write_page("10-onboarding", "".join(items), theme, 30 * 2 + 410 * 2 + 380, 20 + 9 + 600 + 30)


# ---------------------------------------------------------------- Notifications
def banner(title, body, actions=None, menu=None, theme="dark", hover=False, time="now"):
    dark = theme == "dark"
    bg = "rgba(48,48,52,0.86)" if dark else "rgba(246,246,248,0.88)"
    tc = "#fff" if dark else "#111"
    bc = "rgba(255,255,255,0.86)" if dark else "rgba(0,0,0,0.80)"
    sub = "rgba(255,255,255,0.5)" if dark else "rgba(0,0,0,0.45)"
    border = "rgba(255,255,255,0.14)" if dark else "rgba(0,0,0,0.10)"
    btn_bg = "rgba(255,255,255,0.14)" if dark else "rgba(0,0,0,0.07)"
    act = ""
    if actions and hover:
        chev = f'<svg width="9" height="9" viewBox="0 0 16 16" style="margin-left:4px">{_chev_down(tc)}</svg>' if menu else ""
        act = (f'<div style="flex:none;align-self:center;margin-left:10px"><div style="display:flex;align-items:center;height:24px;padding:0 10px;border-radius:7px;'
               f'background:{btn_bg};font:500 12px/15px var(--font);color:{tc}">{esc(actions)}{chev}</div></div>')
    close = ""
    if hover:
        close = (f'<div style="position:absolute;left:-7px;top:-7px;width:20px;height:20px;border-radius:50%;background:{"#4a4a4f" if dark else "#e6e6ea"};'
                 f'box-shadow:0 0 0 .5px {border};display:flex;align-items:center;justify-content:center">{icon("xmark", 9, sub)}</div>')
    menu_html = ""
    if menu:
        mi = "".join(f'<div style="padding:3px 10px;border-radius:5px;{("background:#2f6fed;color:#fff" if j == 0 else "")}">{esc(m)}</div>' for j, m in enumerate(menu))
        menu_html = (f'<div style="position:absolute;right:8px;top:62px;min-width:120px;padding:5px;border-radius:9px;background:{"rgba(40,40,44,0.97)" if dark else "rgba(250,250,252,0.98)"};'
                     f'box-shadow:0 8px 24px rgba(0,0,0,.35),0 0 0 .5px {border};font:400 13px/17px var(--font);color:{tc};z-index:2">{mi}</div>')
    return (f'<div style="position:relative;width:360px;padding:12px 12px 12px 12px;border-radius:18px;background:{bg};box-shadow:0 0 0 .5px {border},0 10px 30px rgba(0,0,0,.30);'
            f'display:flex;gap:10px;align-items:flex-start">{close}'
            f'<img src="assets/appicon.png" style="width:38px;height:38px;flex:none;margin-top:1px">'
            f'<div style="flex:1;min-width:0"><div style="display:flex;align-items:baseline;gap:8px"><span style="font:600 13px/17px var(--font);color:{tc};flex:1">{esc(title)}</span>'
            f'<span style="font:400 11px/14px var(--font);color:{sub};flex:none">{time}</span></div>'
            f'<div style="font:400 13px/17px var(--font);color:{bc};display:-webkit-box;-webkit-line-clamp:4;-webkit-box-orient:vertical;overflow:hidden;word-break:break-word">{esc(body)}</div></div>'
            f'{act}{menu_html}</div>')


def _chev_down(c):
    return f'<path d="M3.2 6 8 10.8 12.8 6" fill="none" stroke="{c}" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>'


def build_notifications():
    for theme in ["dark"]:
        items = [
            banner("api needs you", "Claude needs your permission to use Bash", theme=theme, time="now"),
            banner("Claude Code in orbit is asking you a question",
                   "Should I keep the old /v1 routes while migrating, or remove them now?", theme=theme, time="now"),
            banner("Claude Code in web wants to run", "pnpm prisma migrate dev --name add_sessions", "Options",
                   ["Allow", "Deny"], theme=theme, hover=True, time="now"),
            banner("A subagent may be stuck",
                   "general-purpose in api · no progress for 14 min · running `pnpm test --watch`", theme=theme, time="2m ago"),
            banner("Memory is very tight", "Agents left things running that use 2.4 GB. Review them in Keel.", "Review",
                   theme=theme, hover=True, time="5m ago"),
            banner("Agents paused", "Memory is very tight. They'll carry on when memory frees up. Agents left things running that use 2.4 GB. Review them in Keel.",
                   "Review", theme=theme, time="5m ago"),
        ]
        stack_html = "".join(f'<div style="margin-bottom:{70 if i == 2 else 12}px">{b}</div>' for i, b in enumerate(items))
        mb = menubar(theme, mb_busy(theme), open_=False)
        body = mb + f'<div style="position:absolute;right:14px;top:40px">{stack_html}</div>'
        write_page("11-notifications", body, theme, 860, 760)


def build():
    mb = mb_busy("dark")
    panel_page("08-settings-alerts", panel(settings_content(False), hdr=settings_header(), tab=None, scroll_to="alerts"), mb)
    panel_page("08-settings-alerts-b", panel(settings_content(False), hdr=settings_header(), tab=None, scroll_to="alerts", scroll_add=300), mb)
    panel_page("09a-settings-accounts-pause-mac", panel(settings_content(True), hdr=settings_header(), tab=None,
               extra_style="height:1180px"), mb)
    panel_page("09b-settings-mac-appearance-advanced", panel(settings_content(True), hdr=settings_header(), tab=None,
               scroll_to="mac", extra_style="height:1180px"), mb)
    panel_page("09c-settings-advanced-thresholds", panel(settings_content(True), hdr=settings_header(), tab=None,
               scroll_to="thresholds", scroll_add=-520, extra_style="height:1180px"), mb)
    build_onboarding()
    build_notifications()


if __name__ == "__main__":
    build()
