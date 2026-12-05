// voyage.ts: drives the features section (components/sections/Features.tsx). It never draws or animates by itself:
// each frame the page scrolls, it writes how far each feature's story has got, as a few numbers, and
// app/features.css draws that state. So a story moves only while you scroll, stops when you stop and plays
// backwards when you scroll back; nothing runs on a timer.
//
// What it writes:
// - on each illustration ([data-fx-fig]): `--fx-b1`, `--fx-b2`, `--fx-b3`, how far through beat 1, 2 and 3 of its
//   story the scroll is (0 to 1 each). On wide screens also `--fx-in` (how much of it is on the stage, 0 to 1),
//   `--fx-y` (-1 to 1: rising out of / into place) and `data-active` while any of it shows;
// - on the stage ([data-fx-stage]): `data-ch` (the feature that has most of the stage), its `--fx-b*`, `--fx-pres`
//   (how much of the stage it has) and `--fx-tab` (where the tab pill is, sliding between two features' tabs);
// - on the rail ([data-fx-rail]): `--fx-at`, the boat's place (0 = start, 1 = first feature, ...), and
//   `aria-current="step"` / `data-past` on its links;
// - on the section ([data-fx-voyage]): `data-fx` (the mode) and, on wide screens, `data-fx-on` while the section
//   fills the screen and `--fx-gate` (0 to 1) to fade the rail and the stage in over the first GATE px of it (they
//   show only then, so the screen before, the end of the story, is never shared with them).
//
// Three modes, the same media queries as app/features.css:
// - 'stage' (1024 px wide and 640 px tall or more, motion allowed): the feature whose text crosses the middle of
//   the screen is on the stage; its story plays across its row (STORY, BEATS) and it hands the stage to the next
//   feature across the rows' boundary (HANDOFF).
// - 'cards' (smaller screens): each illustration's story plays as it crosses the screen (CARD).
// - Reduce motion: nothing is written, so every illustration rests in its finished state.
// Both moving modes use one passive scroll listener, at most one requestAnimationFrame per frame, and only while
// the section (or a card) is near the screen; each frame reads every box first, then writes.

const STAGE_QUERY = '(min-width: 1024px) and (min-height: 640px) and (prefers-reduced-motion: no-preference)';
const MOTION_QUERY = '(prefers-reduced-motion: no-preference)';
/** The sticky site header's height: the "screen" the stage is centred in starts below it. */
const HEADER = 64;
/** Wide screens: where a story plays in its feature's row (0 = the row's top at the middle of the screen, 1 = its
 * bottom). Before it, the feature is still arriving; after it, it is handing over to the next. */
const STORY = [0.12, 0.84] as const;
/** Where in a story (0 to 1) beats 1, 2 and 3 start; each lasts BEAT, so there is a short pause between them. */
const BEATS = [0, 0.37, 0.74] as const;
const BEAT = 0.26;
/** Wide screens: a feature hands the stage over from this share of a row before the boundary to this share after. */
const HANDOFF = [0.15, 0.1] as const;
/** Phones and tablets: a story plays from the card's top at 85% of the screen to its middle at 40%. */
const CARD = [0.85, 0.4] as const;
/** Wide screens: the rail and the stage fade in over this much scroll (px) once the section fills the screen. */
const GATE = 80;

type Mode = 'stage' | 'cards' | 'still';

const clamp = (x: number, lo: number, hi: number) => Math.min(Math.max(x, lo), hi);
const smooth = (t: number) => t * t * (3 - 2 * t);

/** Sets (or, with null, removes) an attribute, only when it changes. */
function attr(el: Element, name: string, value: string | null): void {
  if (value === null) {
    if (el.hasAttribute(name)) el.removeAttribute(name);
  } else if (el.getAttribute(name) !== value) el.setAttribute(name, value);
}

/** Sets an inline custom property, only when it changes. */
function prop(el: HTMLElement, name: string, value: number): void {
  const v = value.toFixed(3);
  if (el.style.getPropertyValue(name) !== v) el.style.setProperty(name, v);
}

/** Writes how far a story has got (0 to 1) as its three beats. */
function story(el: HTMLElement, p: number): void {
  BEATS.forEach((at, i) => prop(el, `--fx-b${i + 1}`, clamp((p - at) / BEAT, 0, 1)));
}

const PROPS = ['--fx-b1', '--fx-b2', '--fx-b3', '--fx-in', '--fx-y', '--fx-pres', '--fx-tab', '--fx-gate', '--fx-at'];

/** Calls `update` once per frame while the page scrolls (or resizes) and any of `watch` is near the screen. */
function follow(watch: Element[], margin: string, update: (near: Set<Element>) => void): () => void {
  const near = new Set<Element>();
  let frame = 0;
  const run = (): void => {
    frame = 0;
    update(near);
  };
  const schedule = (): void => {
    if (near.size && !frame) frame = window.requestAnimationFrame(run);
  };
  const watcher = new IntersectionObserver(
    (entries) => {
      for (const e of entries) {
        if (e.isIntersecting) near.add(e.target);
        else near.delete(e.target);
      }
      schedule();
    },
    { rootMargin: margin },
  );
  watch.forEach((el) => watcher.observe(el));
  window.addEventListener('scroll', schedule, { passive: true });
  window.addEventListener('resize', schedule, { passive: true });
  return () => {
    watcher.disconnect();
    window.removeEventListener('scroll', schedule);
    window.removeEventListener('resize', schedule);
    window.cancelAnimationFrame(frame);
  };
}

/** Starts the voyage on the features section; returns the function that stops it. */
export function startVoyage(root: HTMLElement): () => void {
  const stage = root.querySelector<HTMLElement>('[data-fx-stage]');
  const rail = root.querySelector<HTMLElement>('[data-fx-rail]');
  const rows = Array.from(root.querySelectorAll<HTMLElement>('[data-fx-row]'));
  const figs = Array.from(root.querySelectorAll<HTMLElement>('[data-fx-fig]'));
  const ways = rail ? Array.from(rail.querySelectorAll<HTMLElement>('a')) : [];
  const stageQuery = window.matchMedia(STAGE_QUERY);
  const motionQuery = window.matchMedia(MOTION_QUERY);
  // With scroll-driven animations the CSS dims the text that is not being read; otherwise `data-active` does.
  const timelines = typeof CSS !== 'undefined' && CSS.supports('animation-timeline: view()');
  /** The tab each illustration is on (`--tab`, written by FeatureBlock). */
  const tabs = figs.map((fig) => Number(fig.style.getPropertyValue('--tab')) || 0);
  let stop = (): void => {};

  const clear = (): void => {
    for (const name of ['data-fx', 'data-fx-on']) attr(root, name, null);
    for (const el of [root, rail, stage, ...figs]) for (const name of PROPS) el?.style.removeProperty(name);
    if (stage) attr(stage, 'data-ch', figs[0]?.dataset.ch ?? null);
    for (const el of [...figs, ...rows]) attr(el, 'data-active', null);
    for (const a of ways) for (const name of ['aria-current', 'data-past']) attr(a, name, null);
  };

  const runStage = (): (() => void) =>
    follow([root], '50% 0px', () => {
      // Reads: every row, then the section.
      const mid = HEADER + (window.innerHeight - HEADER) / 2;
      const boxes = rows.map((row) => row.getBoundingClientRect());
      const box = root.getBoundingClientRect();
      // x: the middle of the screen, in rows: feature i's row is [i, i + 1], the intro is [-1, 0].
      let x = -1;
      boxes.forEach((r, i) => {
        if (i === 0 || r.top <= mid) x = i - 1 + clamp((mid - r.top) / r.height, 0, 1);
      });
      const n = figs.length;

      // On only while the section fills the screen: its top has passed the header and it still covers the middle.
      const gate = Math.min(clamp((HEADER - box.top) / GATE, 0, 1), clamp((box.bottom - mid) / GATE, 0, 1));
      attr(root, 'data-fx-on', gate > 0 ? '' : null);
      prop(root, '--fx-gate', gate);

      // The boat rests at a waypoint while its row is mid-screen and sails to the next across the row boundary.
      if (rail) {
        const u = x + 0.25;
        const base = Math.floor(u);
        prop(rail, '--fx-at', clamp(base + smooth(clamp((u - base) * 2, 0, 1)), 0, n));
      }
      const cur = clamp(Math.floor(x), -1, n - 1);
      ways.forEach((a, i) => {
        attr(a, 'aria-current', i === cur ? 'step' : null);
        attr(a, 'data-past', i < cur ? '' : null);
      });
      if (!timelines) rows.forEach((row, i) => attr(row, 'data-active', i === cur + 1 ? '' : null));

      // The handoff: feature `to - 1` leaves the stage in the first half of it, feature `to` arrives in the second.
      const to = clamp(Math.floor(x + HANDOFF[0]), 0, n - 1);
      const h = to ? clamp((x - to + HANDOFF[0]) / (HANDOFF[0] + HANDOFF[1]), 0, 1) : 1;
      const arriving = smooth(clamp((h - 0.45) / 0.55, 0, 1));
      const leaving = 1 - smooth(clamp(h / 0.55, 0, 1));
      const at = (i: number) => clamp((x - i - STORY[0]) / (STORY[1] - STORY[0]), 0, 1);
      figs.forEach((fig, i) => {
        const shown = i === to ? arriving : i === to - 1 ? leaving : 0;
        prop(fig, '--fx-in', shown);
        prop(fig, '--fx-y', i === to ? 1 - arriving : i === to - 1 ? leaving - 1 : 0);
        attr(fig, 'data-active', shown > 0 ? '' : null);
        story(fig, at(i));
      });
      if (stage) {
        const ch = h < 0.5 ? to - 1 : to;
        attr(stage, 'data-ch', figs[ch]?.dataset.ch ?? null);
        prop(stage, '--fx-pres', ch === to ? arriving : leaving);
        prop(stage, '--fx-tab', to ? tabs[to - 1] + (tabs[to] - tabs[to - 1]) * smooth(h) : tabs[0]);
        story(stage, at(ch));
      }
    });

  const runCards = (): (() => void) =>
    follow(figs, '25% 0px', (near) => {
      const vh = window.innerHeight;
      const cards = Array.from(near) as HTMLElement[];
      const boxes = cards.map((fig) => fig.getBoundingClientRect());
      cards.forEach((fig, i) => {
        const r = boxes[i];
        story(fig, clamp((vh * CARD[0] - r.top) / (vh * (CARD[0] - CARD[1]) + r.height / 2), 0, 1));
      });
    });

  const start = (): void => {
    stop();
    clear();
    const mode: Mode = stageQuery.matches ? 'stage' : motionQuery.matches ? 'cards' : 'still';
    if (mode !== 'still') attr(root, 'data-fx', mode);
    stop = mode === 'stage' ? runStage() : mode === 'cards' ? runCards() : () => {};
  };

  start();
  stageQuery.addEventListener('change', start);
  motionQuery.addEventListener('change', start);
  return () => {
    stageQuery.removeEventListener('change', start);
    motionQuery.removeEventListener('change', start);
    stop();
    clear();
  };
}
