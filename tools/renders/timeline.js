// timeline.js — the walkthrough's deterministic timeline. Every animation is a paused WAAPI animation; seek(ms)
// runs the events due (in time order, with every animation set to that event's time first, so layout reads are
// the same however the time is reached) and then sets every animation's currentTime. Discrete changes (display,
// visibility, a class) are made directly by events; anything that moves goes through A().
const E = 'cubic-bezier(0.22, 1, 0.36, 1)';          // Motion.open / close / press / fade curve
const MV = 'cubic-bezier(0.42, 0, 0.18, 1)';         // pointer moves
const TL = { ev: [], an: [], now: 0, cur: 0, seq: 0 };
const $ = s => (typeof s === 'string' ? document.querySelector(s) : (typeof s === 'function' ? s() : s));
function q(s) { const e = $(s); if (!e) throw new Error('missing ' + s); return e; }
function at(t, fn) { TL.ev.push({ t, fn, i: TL.seq++, done: false }); }
function A(el, kf, dur, o = {}) {
  el = q(el);
  const a = el.animate(kf, { duration: Math.max(1, dur), easing: o.easing || E, fill: 'both' });
  a.pause();
  const st = TL.now + (o.delay || 0);
  a.currentTime = Math.max(0, TL.cur - st);
  TL.an.push({ a, st });
  return a;
}
function setAll(t) { for (const x of TL.an) x.a.currentTime = Math.max(0, t - x.st); }
function seek(t) {
  for (;;) {
    let best = null;
    for (const e of TL.ev) if (!e.done && e.t <= t && (!best || e.t < best.t || (e.t === best.t && e.i < best.i))) best = e;
    if (!best) break;
    setAll(best.t); TL.now = TL.cur = best.t; best.done = true; best.fn();
  }
  TL.cur = t; setAll(t);
}

// ---------------------------------------------------------------- helpers
const set = (el, props) => A(el, [props, props], 1);
const fadeTo = (el, a, b, d = 150) => A(el, [{ opacity: a }, { opacity: b }], d);
function xswap(id, from, to, d = 150) {
  fadeTo(`#${id} > [data-v="${from}"]`, 1, 0, d); fadeTo(`#${id} > [data-v="${to}"]`, 0, 1, d);
}
function reveal(sel, d = 250) {
  const el = q(sel), inner = el.firstElementChild, h = inner.offsetHeight;
  A(el, [{ height: '0px' }, { height: h + 'px' }], d);
  A(inner, [{ opacity: 0, transform: 'translateY(-4px)' }, { opacity: 1, transform: 'translateY(0px)' }], d);
  at(TL.now + d + 1, () => set(el, { height: 'auto' }));
}
function collapse(sel, d = 250) {
  const el = q(sel), h = el.offsetHeight;
  A(el, [{ height: h + 'px' }, { height: '0px' }], d);
  A(el.firstElementChild, [{ opacity: 1 }, { opacity: 0 }], 150);
}
const turn = (sel, d = 250) => A(sel, [{ transform: 'rotate(0deg)' }, { transform: 'rotate(90deg)' }], d);
function press(el) {   // KeelButtonStyle: 96 % over 100 ms while held, back over 100 ms
  A(el, [{ scale: 1, easing: E }, { scale: 0.96, offset: 0.4, easing: E }, { scale: 0.96, offset: 0.52, easing: E }, { scale: 1 }],
    250, { easing: 'linear' });
}
let cur = { x: 760, y: 610 };
const tr = p => `translate(${p.x - 2}px, ${p.y - 2}px)`;
function moveXY(t, x, y, d = 420) {
  at(t, () => { const to = { x, y }; A('#cursor', [{ transform: tr(cur) }, { transform: tr(to) }], d, { easing: MV }); cur = to; });
}
function moveTo(t, target, dx = 0, dy = 0, d = 420, ax = 0.5) {
  at(t, () => {
    const r = q(target).getBoundingClientRect();
    const to = { x: Math.round(r.left + r.width * ax + dx), y: Math.round(r.top + r.height / 2 + dy) };
    A('#cursor', [{ transform: tr(cur) }, { transform: tr(to) }], d, { easing: MV }); cur = to;
  });
}
// Move to a target, then click it: a KeelButtonStyle button is pressed (scale) and acts on release.
function click(t, target, action, o = {}) {
  moveTo(t, target, o.dx || 0, o.dy || 0, o.d || 420, o.ax ?? 0.5);
  const down = t + (o.d || 420) + 70;
  if (o.press) at(down, () => press(o.pressEl || target));
  at(down + (o.press ? 120 : 30), action);
}
function capSwap(t, from, to) {
  at(t, () => { if (from) fadeTo('#cap' + from, 1, 0); if (to) fadeTo('#cap' + to, 0, 1); });
}
function item(v) { document.querySelectorAll('.miv').forEach(e => e.style.display = 'none'); q('#mi-' + v).style.display = 'inline-flex'; }
function placePop() {
  const it = q('#keelitem').getBoundingClientRect();
  q('#pop').style.left = Math.round(it.left + it.width / 2 - 190) + 'px';
}
function openPanel(which) {
  q('#obwrap').style.display = which === 'ob' ? 'block' : 'none';
  q('#mainwrap').style.display = which === 'main' ? 'block' : 'none';
  placePop(); q('#pop').style.visibility = 'visible'; q('#keelitem').classList.add('open');
  if (which === 'main' && !TL.measured) {   // first open: the tab pill on Now, the cleanup summary's height
    TL.measured = true;
    q('#tabpill').style.width = q('#tab-Now').getBoundingClientRect().width + 'px';
    q('#tabpill').style.transform = `translateX(${pillX('Now')}px)`;
    q('#csum').style.height = q('#csum-a').offsetHeight + 'px';
  }
}
const SC = {};
function scrollTo(t, layer, y, d = 520) {   // a trackpad scroll of the panel's content
  at(t, () => { const from = SC[layer] || 0;
    A(`#L-${layer} .inner`, [{ transform: `translateY(${-from}px)` }, { transform: `translateY(${-y}px)` }], d,
      { easing: 'cubic-bezier(0.25, 0.8, 0.3, 1)' }); SC[layer] = y; });
}
function closePanel() { q('#pop').style.visibility = 'hidden'; q('#keelitem').classList.remove('open'); }
function pillX(tab) { const s = q('#tab-' + tab), t = q('#tabs'); return s.getBoundingClientRect().left - t.getBoundingClientRect().left; }
function tabTo(from, to) {   // the pill slides (250 ms, open), labels follow, content crossfades (150 ms)
  A('#tabpill', [{ transform: `translateX(${pillX(from)}px)` }, { transform: `translateX(${pillX(to)}px)` }], 250);
  A('#tab-' + from, [{ color: 'var(--text)' }, { color: 'var(--text2)' }], 250);
  A('#tab-' + to, [{ color: 'var(--text2)' }, { color: 'var(--text)' }], 250);
  fadeTo('#L-' + from, 1, 0); fadeTo('#L-' + to, 0, 1);
}

// ---------------------------------------------------------------- scenes
const S = [0, 8800, 14300, 20800, 30300, 37300, 44800, 52800, 62300, 71300, 74300];
const SCENES = ['01-onboarding', '02-menubar', '03-limits', '04-ask', '05-stuck', '06-memory-pause', '07-memory-tab',
  '08-cleanup', '09-skills-settings', '10-end'].map((n, i) => ({ name: n, start: S[i], end: S[i + 1] }));

function init() {
  // Tab pill on Now, the cleanup summary's height, the cursor's first place.
  q('#cursor').style.transform = tr(cur);

  // 1 Onboarding -------------------------------------------------------------------------------------------
  at(0, () => { item('mark'); openPanel('ob'); });
  capSwap(0, 0, 1);
  click(700, '#tick', () => { xswap('tick', 0, 1, 1); xswap('setup-l', 0, 1, 1); });
  click(2000, '#ob-setup .btn', () => { fadeTo('#ob1', 1, 0); A('#ob2', [{ opacity: 0, transform: 'translateY(-4px)' }, { opacity: 1, transform: 'translateY(0px)' }], 250); },
    { press: true, ax: 0.5 });
  click(4100, '#ob-turnon', () => { fadeTo('#ob2', 1, 0); A('#ob3', [{ opacity: 0, transform: 'translateY(-4px)' }, { opacity: 1, transform: 'translateY(0px)' }], 250);
    q('#ob-skip').style.visibility = 'hidden'; }, { press: true });
  click(6900, '#ob-open', () => closePanel(), { press: true });

  // 2 Menu bar ---------------------------------------------------------------------------------------------
  let s = S[1];
  capSwap(s, 1, 2);
  at(s, () => item('u0'));
  click(s + 900, '#keelitem', () => openPanel('main'), { d: 520 });
  moveXY(s + 2600, 1060, 300, 700);

  // 3 Limits -----------------------------------------------------------------------------------------------
  s = S[2];
  capSwap(s, 2, 3);
  moveTo(s + 500, '#mwk .meter', 30, 2, 500);
  at(s + 1700, () => {
    A('#m5h .fl', [{ width: '43.2px' }, { width: '49.2px' }], 250); xswap('m5h-n', 0, 1, 1);
    A('#todaybar', [{ height: '24px' }, { height: '33.6px' }], 250);
  });
  moveTo(s + 3000, '#todaybar', 6, 24, 520);

  // 4 Ask --------------------------------------------------------------------------------------------------
  s = S[3];
  capSwap(s, 3, 4);
  moveTo(s + 200, '#row-orbit', 40, 0, 480);
  scrollTo(s + 750, 'Now', 96);
  at(s + 1500, () => { xswap('row-web', 0, 1); xswap('sum', 0, 1, 1); item('uw'); });
  at(s + 2400, () => reveal('#f-ask'));
  scrollTo(s + 3100, 'Now', 0);
  click(s + 3800, '#allow', () => {
    A('#askrow', [{ opacity: 1, transform: 'scale(1)' }, { opacity: 0, transform: 'scale(0.98)' }], 150);
    fadeTo('#ask-sec', 1, 0); collapse('#f-ask');
  }, { press: true });
  moveTo(s + 4900, '#row-orbit', 60, 10, 480);
  scrollTo(s + 5300, 'Now', 96);
  at(s + 6300, () => { xswap('row-web', 1, 0); xswap('sum', 1, 0, 1); item('u0'); });
  moveXY(s + 7400, 1150, 560, 600);

  // 5 Stuck subagent ---------------------------------------------------------------------------------------
  s = S[4];
  capSwap(s, 4, 5);
  moveTo(s + 300, '#row-api', -40, 18, 520);
  at(s + 1200, () => xswap('row-api', 0, 1));
  at(s + 2400, () => A('#banner', [{ transform: 'translateX(400px)', opacity: 1 }, { transform: 'translateX(0px)', opacity: 1 }], 450,
    { easing: 'cubic-bezier(0.16, 1, 0.3, 1)' }));
  at(s + 6200, () => A('#banner', [{ transform: 'translateX(0px)', opacity: 1 }, { transform: 'translateX(400px)', opacity: 1 }], 320,
    { easing: 'cubic-bezier(0.5, 0, 0.75, 0)' }));

  // 6 Memory runs out --------------------------------------------------------------------------------------
  s = S[5];
  capSwap(s, 5, 6);
  scrollTo(s + 200, 'Now', 0);
  moveTo(s + 300, '#hmem', 0, 26, 520);
  at(s + 1100, () => { xswap('hmem', 0, 1, 1); item('uc'); });
  at(s + 1900, () => set('#f-pause', { height: 'auto' }));                // no transition in NowView (see report)
  click(s + 3700, '#resume .btn', () => set('#f-pause', { height: '0px' }), { press: true });
  moveXY(s + 5000, 1110, 330, 600);

  // 7 Memory tab -------------------------------------------------------------------------------------------
  s = S[6];
  capSwap(s, 6, 7);
  click(s + 300, '#tab-Memory', () => tabTo('Now', 'Memory'));
  click(s + 1900, '#gh-api .gt', () => { turn('#gh-api .chev svg'); reveal('#gb-api'); }, { ax: 0.12 });
  click(s + 3700, '#p-next .dtoggle', () => { turn('#p-next .dtoggle .chev svg'); reveal('#p-next .dfold'); }, { ax: 0.35 });
  moveXY(s + 5600, 1290, 470, 600);

  // 8 Cleanup ----------------------------------------------------------------------------------------------
  s = S[7];
  capSwap(s, 7, 8);
  click(s + 300, '#tab-Cleanup', () => tabTo('Memory', 'Cleanup'));
  click(s + 1900, '#mainbtn .btn', () => {
    q('#confirm').style.visibility = 'visible';
    fadeTo('#confirm', 0, 1, 250); A('#ccard', [{ transform: 'translateY(6px)' }, { transform: 'translateY(0px)' }], 250);
  }, { press: true, ax: 0.62 });
  click(s + 4500, '#cconfirm', () => {
    fadeTo('#confirm', 1, 0, 150);
    q('#cbar').style.visibility = 'hidden';
    for (let i = 0; i < 6; i++)
      A('#srow' + i, [{ opacity: 1, transform: 'scale(1)' }, { opacity: 0, transform: 'scale(0.98)' }], 150, { delay: i * 40 });
    at(TL.now + 160, () => { q('#confirm').style.visibility = 'hidden'; });
    at(TL.now + 360, () => {
      collapse('#f-stale');
      fadeTo('#csum-a', 1, 0, 150); fadeTo('#csum-b', 0, 1, 250);
      A('#csum', [{ height: q('#csum-a').offsetHeight + 'px' }, { height: q('#csum-b').offsetHeight + 'px' }], 250);
    });
    at(TL.now + 700, () => A('#toast', [{ opacity: 0, transform: 'translateY(6px)' }, { opacity: 1, transform: 'translateY(0px)' }], 250));
    at(TL.now + 5700, () => fadeTo('#toast', 1, 0, 150));
  }, { press: true });
  moveXY(s + 6400, 1120, 600, 700);

  // 9 Skills and Settings ----------------------------------------------------------------------------------
  s = S[8];
  capSwap(s, 8, 9);
  click(s + 300, '#tab-Skills', () => tabTo('Cleanup', 'Skills'));
  click(s + 1800, '#kh-skills .t-name', () => { turn('#kh-skills .chev svg'); reveal('#f-skills'); });
  click(s + 3800, '#gear', () => {
    q('#gear').classList.add('on');
    fadeTo('#tabpill', 1, 0, 250); A('#tab-Skills', [{ color: 'var(--text)' }, { color: 'var(--text2)' }], 250);
    fadeTo('#L-Skills', 1, 0); fadeTo('#L-Settings', 0, 1);
  });
  at(s + 5300, () => {
    const off = q('#alerts').getBoundingClientRect().top - q('#L-Settings .inner').getBoundingClientRect().top - 4;
    A('#L-Settings .inner', [{ transform: 'translateY(0px)' }, { transform: `translateY(${-off}px)` }], 650,
      { easing: 'cubic-bezier(0.25, 0.8, 0.3, 1)' });
  });
  moveTo(s + 6200, () => document.querySelector('#alerts .btn'), 0, 0, 520);
  moveTo(s + 7400, () => document.querySelectorAll('#alerts .sw')[2], 0, 0, 520);

  // End card -----------------------------------------------------------------------------------------------
  s = S[9];
  at(s, () => {
    fadeTo('#cap9', 1, 0, 300); fadeTo('#pop', 1, 0, 300); fadeTo('#cursor', 1, 0, 300);
    q('#keelitem').classList.remove('open');
    A('#endcard', [{ opacity: 0, transform: 'translateY(6px)' }, { opacity: 1, transform: 'translateY(0px)' }], 500, { delay: 250 });
  });
}
init();
window.SCENES = SCENES;
