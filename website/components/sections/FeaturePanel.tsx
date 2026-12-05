// FeaturePanel.tsx: the pieces the feature illustrations are built from: the Keel panel's header, tabs and footer,
// the Mac's menu bar, the pointer, and small helpers for the parts that change as a feature's story plays.
// All of it is decoration (hidden from screen readers by the element around it) and plain server-rendered HTML.
//
// How a mock-up changes (app/features.css has the rules and the timeline, lib/voyage.ts says when a story plays):
// - A story has three beats, on a timeline of about 4 s that starts by itself (features.css section 1: beat 1 at
//   0.3 s for 1.3 s, beat 2 at 1.45 s for 1.4 s, beat 3 at 2.7 s for 1.2 s). While it plays, `--fx-b1`, `--fx-b2`
//   and `--fx-b3` on the illustration run from 0 to 1, and everything follows them; afterwards the story rests
//   finished. Without the script (no JS, Reduce motion) the illustration is drawn in its resting state (`r`).
// - <S b="r 1 2"> is shown at those beats only. It fades (and moves from `from`) while its beat plays; `at` and
//   `out` pick which part of the beat it arrives and leaves in (a `Win`), for a click to happen first or for rows
//   to go one after another (overlapping: offsets of about 0.05 of a beat, 70 ms).
// - `beats([...])` gives an element one number per beat (`--v`), for a meter's fill or a number that counts.
// - The header, tabs, footer and menu bar react to the feature (`data-ch`) as well: they are shared by every
//   feature on wide screens, so their states are written per feature in app/features.css, not with <S>.
import type { CSSProperties, ReactNode } from 'react';
import { KeelLogo } from '@/components/KeelLogo';

/** CSS custom properties for a `style` attribute. */
export type Vars = Record<`--${string}`, string | number>;
export const vars = (v: Vars): CSSProperties => v as CSSProperties;

/** A stretch of a beat: [where it starts, how long it lasts], both shares of the beat (0 to 1). */
export type Win = readonly [number, number];
/** After the click: the pointer arrives in the first 40% of a beat and clicks at 50%; what it does follows. */
export const AFTER: Win = [0.56, 0.4];
/** `--oi` / `--wi` (arriving, and a value's change) or `--ol` / `--wl` (leaving) for a window. */
export const win = ([o, w]: Win, leave?: boolean): Vars =>
  leave ? { '--ol': o, '--wl': w } : { '--oi': o, '--wi': w };

/** Where a part comes from (and goes back to): an offset in px and a scale. */
export interface Move {
  x?: number;
  y?: number;
  /** Scale (both ways). */
  s?: number;
  /** Vertical scale only. */
  sy?: number;
}
const move = (m: Move | undefined): Vars => {
  const v: Vars = {};
  if (!m) return v;
  if (m.x) v['--x'] = `${m.x}px`;
  if (m.y) v['--y'] = `${m.y}px`;
  if (m.s !== undefined) v['--sx'] = v['--sy'] = m.s;
  if (m.sy !== undefined) v['--sy'] = m.sy;
  return v;
};

/** One value for each beat and one at rest: [beat 0, beat 1, beat 2, beat 3, rest]. */
export type Beats = readonly [number, number, number, number, number];
export const beats = ([b0, b1, b2, b3, rest]: Beats, extra?: Vars): CSSProperties =>
  vars({ '--v0': b0, '--v1': b1, '--v2': b2, '--v3': b3, '--vr': rest, ...extra });

/**
 * Shown only at the listed beats ("0".."3", and "r" at rest). `from` is where it comes from and goes to (default:
 * it only fades); `at` is when it arrives within its beat and `out` when it leaves (default: it leaves in the first
 * half and arrives in the second, so a swap never shows both at once).
 */
export function S({
  b,
  from,
  at,
  out,
  block,
  press,
  className,
  style,
  children,
}: {
  b: string;
  from?: Move;
  at?: Win;
  out?: Win;
  /** A <div> (for block content) instead of a <span>. */
  block?: boolean;
  /** The beat at which it is clicked (it dips like a pressed button). */
  press?: string;
  className?: string;
  style?: CSSProperties;
  children?: ReactNode;
}) {
  const v: Vars = { ...move(from), ...(at ? win(at) : {}), ...(out ? win(out, true) : {}) };
  const props = {
    className: ['fxs', from ? 'fxm' : '', className ?? ''].filter(Boolean).join(' '),
    'data-b': b,
    'data-press': press,
    style: Object.keys(v).length || style ? { ...vars(v), ...style } : undefined,
  };
  return block ? <div {...props}>{children}</div> : <span {...props}>{children}</span>;
}

/** Stacks its children in one place (the size of the largest), so swapping them never moves anything. */
export function Swap({ block, className, children }: { block?: boolean; className?: string; children: ReactNode }) {
  const name = `${block ? 'fx-swapb' : 'fx-swap'}${className ? ` ${className}` : ''}`;
  return block ? <div className={name}>{children}</div> : <span className={name}>{children}</span>;
}

/** A number that follows its value (`beats([...])` on it or around it) as the beat plays, then `unit`. */
export function Count({ unit, className, style }: { unit?: string; className?: string; style?: CSSProperties }) {
  return (
    <span className={className ? `fx-n ${className}` : 'fx-n'} data-unit={unit} style={style}>
      {/* the number is drawn by CSS (a counter); this keeps the line's height when CSS is missing */}
    </span>
  );
}

/**
 * The mouse pointer. Sits on what it clicks: put it inside the target (position: relative) or place it. It glides
 * in from `from` in the first 40% of its beat, clicks at 50% (`press`) and leaves early in the next beat.
 */
export function Pointer({
  b,
  press,
  from = { x: 26, y: 22 },
  at,
  out,
  className,
}: {
  b: string;
  /** The beat at which it clicks. */
  press?: string;
  from?: Move;
  at?: Win;
  out?: Win;
  /** Places it (app/features.css), when it is not inside what it clicks. */
  className?: string;
}) {
  return (
    <S b={b} from={from} at={at} out={out} className={className ? `fx-cur ${className}` : 'fx-cur'}>
      <span className="fx-cur-in" data-press={press}>
        <svg width="14" height="20" viewBox="0 0 14 20">
          <path
            d="M1.5 1.5v14.2l3.6-3.4 2.5 5.9 2.6-1.1-2.5-5.8h5.1z"
            fill="#16171a"
            stroke="#fff"
            strokeWidth="1.2"
            strokeLinejoin="round"
          />
        </svg>
      </span>
    </S>
  );
}

/** A status dot in one of the app's colours (or an account's). Next to its label, put `m-dl` on their parent (or
 * on the row): 6 px apart, the dot centred on the label's cap height. Leading a two-line row, give it `m-lead`
 * (the same gap, centred on the first line). */
export const Dot = ({ color, className }: { color: string; className?: string }) => (
  <i className={className ? `m-dot ${className}` : 'm-dot'} style={{ background: color }} />
);

/** The accounts as the app colours them (Tk.profile in the app). */
export const WORK = '#5B9DFF';
export const PERSONAL = '#B48CFF';

/* The shared parts' alternatives carry `fxs` (the same machinery as <S>) and `fx-def` when they are what shows
   unless a feature says otherwise; app/features.css section 6 says when each one shows, per feature. */

/** The panel's top row: the mark, the account pill (Work, or Personal once picked) and the memory status. */
export function PanelHead() {
  return (
    <div className="fx-hd">
      <KeelLogo size={16} style={{ marginLeft: '4px' }} />
      <span className="fx-hd-name">Keel</span>
      <Swap className="fx-pill">
        <span className="fxs fx-def fx-acc-w m-dl">
          <Dot color={WORK} />
          Work
        </span>
        <span className="fxs fx-acc-p m-dl">
          <Dot color={PERSONAL} />
          Personal
        </span>
      </Swap>
      <span className="fx-flex" />
      <Swap className="fx-mem">
        <span className="fxs fx-def fx-mem-ok m-dl">
          <Dot color="var(--a-good)" />
          Memory is fine
        </span>
        <span className="fxs fx-mem-tight m-dl">
          <Dot color="var(--a-warn)" />
          Memory is tight
        </span>
        <span className="fxs fx-mem-very m-dl">
          <Dot color="var(--a-crit)" />
          Memory is very tight
        </span>
      </Swap>
    </div>
  );
}

const tabs = [
  { id: 'now', label: 'Now' },
  { id: 'memory', label: 'Memory' },
  { id: 'cleanup', label: 'Cleanup' },
  { id: 'skills', label: 'Skills' },
] as const;

/** The tab bar. Its pill slides to the feature's tab (`--tab` on the illustration: Cleanup and Skills have their
 * own; the rest are on Now). On the stage it slides when the next feature takes the stage. */
export function PanelTabBar() {
  return (
    <div className="fx-tabs">
      <i className="fx-tabs-pill" />
      {tabs.map((t, i) => (
        <span key={t.id} className="fx-tab" style={vars({ '--ti': i })}>
          {t.label}
          <b>{t.label}</b>
        </span>
      ))}
    </div>
  );
}

/** The laptop of Agent Awake (footer icon). */
const Laptop = ({ size }: { size: number }) => (
  <svg width={size} height={size} viewBox="0 0 24 24" fill="none" strokeWidth="1.7" strokeLinecap="round">
    <rect x="4" y="5" width="16" height="11" rx="1.5" />
    <path d="M2 19h20" />
  </svg>
);

/** The panel's footer: Agent Awake, off until the Walk away story turns it on (and closes the lid). */
export function PanelFoot() {
  return (
    <div className="fx-foot">
      <Swap className="fx-aw-icon">
        <span className="fxs fx-def fx-aw-off">
          <Laptop size={18} />
        </span>
        <span className="fxs fx-aw-on">
          <Laptop size={18} />
        </span>
      </Swap>
      <div className="fx-grow">
        <div className="m-b">Agent Awake</div>
        <Swap className="m-t3 fx-aw-words">
          <span className="fxs fx-def fx-aw-off">Off. Your Mac sleeps when it likes.</span>
          <span className="fxs fx-aw-1">Keeping your Mac awake while agents work</span>
          <span className="fxs fx-aw-2">Lid closed · awake until 2:30 am</span>
        </Swap>
      </div>
      <span className="m-switch fx-aw-switch">
        <i className="fxs fx-aw-on m-switch-on" />
        <i className="fxs fxm fx-aw-on fx-keep m-thumb" style={vars({ '--x': '-14px' })} />
      </span>
    </div>
  );
}

/** Claude Code and Codex marks as the menu bar draws them (the same as the story's menu bar). */
const ClaudeMark = () => (
  <svg width="12" height="12" viewBox="0 0 14 14">
    <defs>
      <mask id="fx-bc">
        <rect width="14" height="14" rx="3.5" fill="#fff" />
        <path
          d="M9.15 4.85 A3.05 3.05 0 1 0 9.15 9.15"
          fill="none"
          stroke="#000"
          strokeWidth="1.75"
          strokeLinecap="round"
        />
      </mask>
    </defs>
    <rect width="14" height="14" rx="3.5" fill="currentColor" mask="url(#fx-bc)" />
  </svg>
);
const CodexMark = () => (
  <svg width="12" height="12" viewBox="0 0 14 14" fill="none" stroke="currentColor">
    <rect x="0.65" y="0.65" width="12.7" height="12.7" rx="2.9" strokeWidth="1.3" />
    <path d="M4.6 4.6 L9.4 9.4 M9.4 4.6 L4.6 9.4" strokeWidth="1.55" strokeLinecap="round" />
  </svg>
);

/** The time in the menu bar for each feature (and two for the night of Walk away): the voyage takes a day. */
const clock: { id: string; time: string }[] = [
  { id: 'limits', time: '10:24' },
  { id: 'accounts', time: '11:02' },
  { id: 'needsYou', time: '14:17' },
  { id: 'memory', time: '16:40' },
  { id: 'awake', time: '22:58' },
  { id: 'awake-2', time: '23:41' },
  { id: 'awake-3', time: '00:18' },
  { id: 'cleanup', time: '09:12' },
  { id: 'skills', time: '09:30' },
];

/** The Mac's menu bar over the stage: Keel's item (account dot, Claude Code and Codex use, a mark) and the clock. */
export function MenuBar() {
  return (
    <div className="fx-mb num">
      <b>Finder</b>
      <span>File</span>
      <span>Edit</span>
      <span>View</span>
      <span className="fx-flex" />
      <span className="fx-mb-keel">
        <Swap>
          <Dot color={WORK} className="fxs fx-def fx-acc-w" />
          <Dot color={PERSONAL} className="fxs fx-acc-p" />
        </Swap>
        <ClaudeMark />
        <Swap className="fx-mb-c fxv">
          <Count unit="%" className="fxs fx-def fx-mb-c-plain" />
          <Count unit="%" className="fxs fx-mb-c-warn" />
        </Swap>
        <CodexMark />
        <Count unit="%" className="fx-mb-x fxv" />
        <Swap className="fx-mb-mark">
          <Dot color="var(--a-warn)" className="fxs fx-mk-warn" />
          <Dot color="var(--a-crit)" className="fxs fx-mk-crit" />
          <svg className="fxs fx-mk-moon" width="11" height="11" viewBox="0 0 12 12">
            <path d="M8.6 9.4A4.6 4.6 0 0 1 4.2 1.6a4.6 4.6 0 1 0 6.2 6.2 4.6 4.6 0 0 1-1.8 1.6z" fill="currentColor" />
          </svg>
        </Swap>
      </span>
      <svg
        width="14"
        height="14"
        viewBox="0 0 24 24"
        fill="none"
        stroke="currentColor"
        strokeWidth="2"
        strokeLinecap="round"
      >
        <path d="M2 9a15 15 0 0 1 20 0M5 13a10 10 0 0 1 14 0M8.5 16.5a5 5 0 0 1 7 0" />
      </svg>
      <svg width="20" height="12" viewBox="0 0 26 14" fill="none" stroke="currentColor" strokeWidth="1.4">
        <rect x="1" y="1" width="21" height="12" rx="3" />
        <rect x="3" y="3" width="13" height="8" rx="1.5" fill="currentColor" stroke="none" />
        <path d="M24.5 5.2v3.6" strokeLinecap="round" />
      </svg>
      <Swap className="fx-clock">
        {clock.map((c) => (
          <span key={c.id} className="fxs" data-t={c.id}>
            {c.time}
          </span>
        ))}
      </Swap>
    </div>
  );
}
