// voyage.ts: drives the features section (components/sections/Features.tsx). It never animates anything itself:
// it decides WHEN a feature's story plays and which feature has the stage, as a few attributes, and
// app/features.css plays the story on a timeline (about 4 s) from there. A story starts by itself and never
// depends on how fast you scroll; once it has played it stays finished (it never replays or runs backwards).
//
// What it writes:
// - on an illustration ([data-fx-fig]) and on the stage ([data-fx-stage]): `data-play` while its story plays (CSS
//   animates `--fx-b1`, `--fx-b2`, `--fx-b3`, how far through beat 1, 2 and 3 it is), then `data-done` (finished);
// - wide screens: on the illustration that has the stage `data-on` (it fades and rises in), on the one leaving
//   `data-out`; on the stage `data-ch` (its feature, for the shared header, tabs, menu bar...), `data-leaving`
//   during a handoff (the shared parts fade back to their usual state) and `--fx-tab` (the tab pill slides to it);
// - on the rail ([data-fx-rail]): `--fx-at`, the boat's place (0 = start, 1 = first feature...), which follows the
//   scroll continuously, and `aria-current="step"` / `data-past` on its links;
// - on the section ([data-fx-voyage]): `data-fx` (the mode) and, on wide screens, `data-fx-on` while the section
//   fills the screen and `--fx-gate` (0 to 1) to fade the rail and the stage in over the first GATE px of it (they
//   show only then, so the screen before, the end of the story, is never shared with them).
//
// Three modes, the same media queries as app/features.css:
// - 'stage' (1024 px wide and 640 px tall or more, motion allowed): the feature whose text reaches the reading
//   line (the middle of the screen) takes the stage and its story plays; the next one takes over when its text
//   gets there. One passive scroll listener, at most one requestAnimationFrame per frame (reads, then writes),
//   only while the section is near the screen.
// - 'cards' (smaller screens): each illustration plays its story once when SHOW of it is on screen.
// - Reduce motion: nothing is written, so every illustration rests in its finished state (as without JS).

const STAGE_QUERY = '(min-width: 1024px) and (min-height: 640px) and (prefers-reduced-motion: no-preference)';
const MOTION_QUERY = '(prefers-reduced-motion: no-preference)';
/** The sticky site header's height: the "screen" the reading line is the middle of starts below it. */
const HEADER = 64;
/** Wide screens: a feature takes the stage when its row's top is this share of a row below the reading line. */
const LEAD = 0.05;
/** Wide screens, a handoff: the old feature fades out (180 ms, CSS); as it is gone, the new one takes the stage. */
const SWAP = 180;
/** Wide screens: a story that had the stage for less than this (ms), because you scrolled straight past it, does not
 * count as seen: it plays from its start when you come back. */
const GLIMPSE = 1000;
/** Wide screens: the rail and the stage fade in over this much scroll (px) once the section fills the screen. */
const GATE = 80;
/** Phones and tablets: a card's story plays once this share of it is on screen. */
const SHOW = 0.4;

const clamp = (x: number, lo: number, hi: number) => Math.min(Math.max(x, lo), hi);

/** Sets (string) or removes (null) an attribute, only when it changes. */
function attr(el: Element, name: string, value: string | null): void {
  if (value === null) {
    if (el.hasAttribute(name)) el.removeAttribute(name);
  } else if (el.getAttribute(name) !== value) el.setAttribute(name, value);
}
const flag = (el: Element, name: string, on: boolean) => attr(el, name, on ? '' : null);

/** A story: playing (CSS runs its timeline), finished, or neither (waiting at its start). */
function story(el: Element, state: 'play' | 'done' | null): void {
  flag(el, 'data-play', state === 'play');
  flag(el, 'data-done', state === 'done');
}

const STATES = ['data-fx', 'data-fx-on', 'data-on', 'data-out', 'data-leaving', 'data-play', 'data-done'];
const PROPS = ['--fx-gate', '--fx-at', '--fx-tab'];

/** Starts the voyage on the features section; returns the function that stops it. */
export function startVoyage(root: HTMLElement): () => void {
  const stage = root.querySelector<HTMLElement>('[data-fx-stage]');
  const rail = root.querySelector<HTMLElement>('[data-fx-rail]');
  const rows = Array.from(root.querySelectorAll<HTMLElement>('[data-fx-row]'));
  const figs = Array.from(root.querySelectorAll<HTMLElement>('[data-fx-fig]'));
  const ways = rail ? Array.from(rail.querySelectorAll('a')) : [];
  const stageQuery = window.matchMedia(STAGE_QUERY);
  const motionQuery = window.matchMedia(MOTION_QUERY);
  // With scroll-driven animations the CSS dims the text that is not being read; otherwise `data-active` does.
  const timelines = typeof CSS !== 'undefined' && CSS.supports('animation-timeline: view()');
  /** The tab each illustration is on (`--tab`, written by FeatureBlock). */
  const tabs = figs.map((fig) => fig.style.getPropertyValue('--tab') || '0');
  // A finished timeline becomes `data-done`, which drops the will-change the moving parts have while it plays.
  const settle = (e: AnimationEvent): void => {
    if (e.animationName === 'fx-b3' && e.target instanceof Element && e.target.hasAttribute('data-play'))
      story(e.target, 'done');
  };
  let stop = (): void => {};

  const clear = (): void => {
    for (const el of [root, rail, stage, ...figs]) {
      if (!el) continue;
      for (const name of STATES) attr(el, name, null);
      for (const name of PROPS) el.style.removeProperty(name);
    }
    if (stage) attr(stage, 'data-ch', figs[0]?.dataset.ch ?? null);
    for (const row of rows) attr(row, 'data-active', null);
    for (const a of ways) for (const name of ['aria-current', 'data-past']) attr(a, name, null);
  };

  const runStage = (): (() => void) => {
    const played = new Set<number>();
    const since: number[] = []; // when each story started
    let shown = -1; // the feature on the stage
    let target = 0; // the feature whose text is at the reading line
    let live = false; // the section fills the screen and that text has reached the line
    let timer = 0;
    let frame = 0;
    let near = false;

    const begin = (i: number): void => {
      played.add(i);
      since[i] = performance.now();
      story(figs[i], 'play');
      // the stage is never already playing here (a handoff first sets it done), so its timeline starts afresh
      if (stage) story(stage, 'play');
    };
    /** The stage changes hands: the new feature fades and rises in, finished if it has played before. */
    const swap = (): void => {
      timer = 0;
      const old = figs[shown];
      if (old) {
        flag(old, 'data-out', false);
        if (performance.now() - since[shown] < GLIMPSE) played.delete(shown);
        story(old, played.has(shown) ? 'done' : null);
      }
      shown = target;
      const fig = figs[shown];
      if (stage) {
        attr(stage, 'data-ch', fig.dataset.ch ?? null);
        story(stage, played.has(shown) ? 'done' : null);
        flag(stage, 'data-leaving', false);
      }
      flag(fig, 'data-on', true);
      if (played.has(shown)) story(fig, 'done');
      else if (live) begin(shown);
    };
    const handOff = (): void => {
      if (timer) return; // a handoff is under way; it takes whatever `target` is when it swaps
      const old = figs[shown];
      if (stage) stage.style.setProperty('--fx-tab', tabs[target]);
      if (!old) return swap();
      flag(old, 'data-on', false);
      flag(old, 'data-out', true);
      if (stage) {
        flag(stage, 'data-leaving', true);
        // a story cut short ends as it leaves (its shared parts are fading anyway)
        if (stage.hasAttribute('data-play')) story(stage, 'done');
      }
      timer = window.setTimeout(swap, SWAP);
    };

    const update = (): void => {
      frame = 0;
      // Reads: every row, then the section.
      const mid = HEADER + (window.innerHeight - HEADER) / 2;
      const boxes = rows.map((row) => row.getBoundingClientRect());
      const box = root.getBoundingClientRect();
      // x: the reading line, in rows: feature i's row is [i, i + 1], the intro is [-1, 0].
      let x = -1;
      boxes.forEach((r, i) => {
        if (i === 0 || r.top <= mid) x = i - 1 + clamp((mid - r.top) / r.height, 0, 1);
      });
      const n = figs.length;

      // On only while the section fills the screen: its top has passed the header and it still covers the middle.
      const gate = Math.min(clamp((HEADER - box.top) / GATE, 0, 1), clamp((box.bottom - mid) / GATE, 0, 1));
      flag(root, 'data-fx-on', gate > 0);
      root.style.setProperty('--fx-gate', gate.toFixed(3));
      // The boat sails with the scroll: at a waypoint while its feature's text is mid-screen.
      if (rail) rail.style.setProperty('--fx-at', clamp(x + 0.5, 0, n).toFixed(4));
      const cur = clamp(Math.floor(x), -1, n - 1);
      ways.forEach((a, i) => {
        attr(a, 'aria-current', i === cur ? 'step' : null);
        flag(a, 'data-past', i < cur);
      });
      if (!timelines) rows.forEach((row, i) => flag(row, 'data-active', i === cur + 1));

      const ch = clamp(Math.floor(x + LEAD), 0, n - 1);
      live = gate > 0 && x + LEAD >= 0;
      if (ch !== target || shown < 0) {
        target = ch;
        handOff();
      } else if (live && !timer && !played.has(shown)) begin(shown);
    };
    const schedule = (): void => {
      if (near && !frame) frame = window.requestAnimationFrame(update);
    };
    const watcher = new IntersectionObserver(
      ([e]) => {
        near = e.isIntersecting;
        schedule();
      },
      { rootMargin: '50% 0px' },
    );
    watcher.observe(root);
    window.addEventListener('scroll', schedule, { passive: true });
    window.addEventListener('resize', schedule, { passive: true });
    return () => {
      watcher.disconnect();
      window.removeEventListener('scroll', schedule);
      window.removeEventListener('resize', schedule);
      window.cancelAnimationFrame(frame);
      window.clearTimeout(timer);
    };
  };

  const runCards = (): (() => void) => {
    const watcher = new IntersectionObserver(
      (entries) => {
        for (const e of entries) {
          if (!e.isIntersecting) continue;
          story(e.target, 'play');
          watcher.unobserve(e.target);
        }
      },
      { threshold: SHOW },
    );
    figs.forEach((fig) => watcher.observe(fig));
    return () => watcher.disconnect();
  };

  const start = (): void => {
    stop();
    clear();
    const mode = stageQuery.matches ? 'stage' : motionQuery.matches ? 'cards' : '';
    if (mode) attr(root, 'data-fx', mode);
    stop = mode === 'stage' ? runStage() : mode === 'cards' ? runCards() : () => {};
  };

  start();
  root.addEventListener('animationend', settle);
  stageQuery.addEventListener('change', start);
  motionQuery.addEventListener('change', start);
  return () => {
    root.removeEventListener('animationend', settle);
    stageQuery.removeEventListener('change', start);
    motionQuery.removeEventListener('change', start);
    stop();
    clear();
  };
}
