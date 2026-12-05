// voyage.ts: drives the features section (components/sections/Features.tsx). It never draws or animates: it
// writes a few attributes and one custom property, and app/features.css does the motion with transitions.
//
// What it writes:
// - on each illustration ([data-fx-fig]): `data-beat` 0..3, how far that feature's story has got, and, on wide
//   screens, `data-active` on the one on the stage;
// - on the stage ([data-fx-stage]): `data-ch` (the feature on screen) and `data-beat`, for the shared panel parts;
// - on the rail ([data-fx-rail]): `--fx-at`, the boat's place (0 = start, 1 = first feature, ...), and
//   `aria-current="step"` / `data-past` on its links;
// - on the section ([data-fx-voyage]): `data-fx` (the mode) and `data-dir` ('down' | 'up': delays only going down).
//
// Three modes, the same media queries as app/features.css:
// - 'stage' (1024 px wide and 640 px tall or more, motion allowed): the feature whose text crosses the middle of
//   the screen is on the stage, and its beats follow the scroll (BEATS). One passive scroll listener, one
//   requestAnimationFrame per frame at most, and only while the section is near the screen.
// - 'cards' (smaller screens): each illustration plays its beats once, on a timer (PLAY_MS), when half of it is in
//   view.
// - Reduce motion: nothing is written, so every illustration rests in its finished state.

const STAGE_QUERY = '(min-width: 1024px) and (min-height: 640px) and (prefers-reduced-motion: no-preference)';
const MOTION_QUERY = '(prefers-reduced-motion: no-preference)';
/** The sticky site header's height: the "screen" the stage is centred in starts below it. */
const HEADER = 64;
/** Where in a feature's row (0 = its top at the middle of the screen, 1 = its bottom) beats 1, 2 and 3 start. */
const BEATS = [0.24, 0.44, 0.64] as const;
/** Phones: when beats 1, 2 and 3 start, in ms after the illustration comes into view. */
const PLAY_MS = [500, 1500, 2600] as const;

type Mode = 'stage' | 'cards' | 'still';

const clamp = (x: number, lo: number, hi: number) => Math.min(Math.max(x, lo), hi);
const smooth = (t: number) => t * t * (3 - 2 * t);

/** Sets (or, with null, removes) an attribute, only when it changes. */
function attr(el: Element, name: string, value: string | null): void {
  if (value === null) {
    if (el.hasAttribute(name)) el.removeAttribute(name);
  } else if (el.getAttribute(name) !== value) el.setAttribute(name, value);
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
  let stop = (): void => {};

  /** Writes a first state with transitions off, so nothing animates from the resting state. */
  const settle = (mode: Mode, write: () => void): void => {
    attr(root, 'data-fx', 'init');
    write();
    root.getBoundingClientRect(); // apply the styles before transitions come back
    attr(root, 'data-fx', mode);
  };

  const clear = (): void => {
    for (const name of ['data-fx', 'data-dir']) attr(root, name, null);
    if (stage) for (const name of ['data-ch', 'data-beat']) attr(stage, name, null);
    for (const el of [...figs, ...rows]) for (const name of ['data-beat', 'data-active']) attr(el, name, null);
    for (const a of ways) for (const name of ['aria-current', 'data-past']) attr(a, name, null);
    rail?.style.removeProperty('--fx-at');
  };

  const runStage = (): (() => void) => {
    let frame = 0;
    let near = false;
    let lastY = window.scrollY;
    let shown = '';

    const update = (): void => {
      frame = 0;
      // One read per row (no writes in between), then the writes.
      const mid = HEADER + (window.innerHeight - HEADER) / 2;
      let k = 0;
      let local = 0;
      rows.forEach((row, i) => {
        const r = row.getBoundingClientRect();
        if (i === 0 || r.top <= mid) {
          k = i;
          local = clamp((mid - r.top) / r.height, 0, 1);
        }
      });
      const y = window.scrollY;
      if (y !== lastY) attr(root, 'data-dir', y < lastY ? 'up' : 'down');
      lastY = y;

      // The boat rests at a waypoint while its row is mid-screen and sails to the next across the row boundary.
      const u = k + local - 0.75;
      const base = Math.floor(u);
      rail?.style.setProperty(
        '--fx-at',
        clamp(base + smooth(clamp((u - base) * 2, 0, 1)), 0, rows.length - 1).toFixed(3),
      );

      const ch = Math.max(k - 1, 0); // the intro (row 0) shows the first feature, before its story starts
      const beat = k === 0 ? 0 : BEATS.filter((b) => local >= b).length;
      const key = `${ch}:${beat}:${k}`;
      if (key === shown) return;
      shown = key;
      figs.forEach((fig, i) => {
        attr(fig, 'data-active', i === ch ? '' : null);
        attr(fig, 'data-beat', String(i < ch ? 3 : i > ch ? 0 : beat));
      });
      if (stage) {
        attr(stage, 'data-ch', figs[ch]?.dataset.ch ?? null);
        attr(stage, 'data-beat', String(beat));
      }
      ways.forEach((a, i) => {
        attr(a, 'aria-current', i + 1 === k ? 'step' : null);
        attr(a, 'data-past', i + 1 < k ? '' : null);
      });
      if (!timelines) rows.forEach((row, i) => attr(row, 'data-active', i === k ? '' : null));
    };

    const schedule = (): void => {
      if (near && !frame) frame = window.requestAnimationFrame(update);
    };
    const watcher = new IntersectionObserver(
      (entries) => {
        near = entries.some((e) => e.isIntersecting);
        schedule();
      },
      { rootMargin: '50% 0px' },
    );
    settle('stage', update);
    watcher.observe(root);
    window.addEventListener('scroll', schedule, { passive: true });
    window.addEventListener('resize', schedule, { passive: true });
    return () => {
      watcher.disconnect();
      window.removeEventListener('scroll', schedule);
      window.removeEventListener('resize', schedule);
      window.cancelAnimationFrame(frame);
    };
  };

  const runCards = (): (() => void) => {
    const timers: number[] = [];
    settle('cards', () => figs.forEach((fig) => attr(fig, 'data-beat', '0')));
    const watcher = new IntersectionObserver(
      (entries) => {
        for (const e of entries) {
          if (e.intersectionRatio < 0.5 && e.intersectionRect.height < window.innerHeight * 0.5) continue;
          const fig = e.target;
          watcher.unobserve(fig);
          PLAY_MS.forEach((ms, i) => timers.push(window.setTimeout(() => attr(fig, 'data-beat', String(i + 1)), ms)));
        }
      },
      { threshold: [0, 0.25, 0.5, 0.75] },
    );
    figs.forEach((fig) => watcher.observe(fig));
    return () => {
      watcher.disconnect();
      timers.forEach((t) => window.clearTimeout(t));
    };
  };

  const start = (): void => {
    stop();
    clear();
    const mode: Mode = stageQuery.matches ? 'stage' : motionQuery.matches ? 'cards' : 'still';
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
