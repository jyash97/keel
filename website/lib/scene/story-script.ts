// story-script.ts: the words and the cast of the scroll story. Plain data; the scene (keel-scene.ts) decides
// how each piece moves, and timeline.ts holds the moments they hang on. Times below are positions on the
// story's scroll line `p` (0 to 1), see STORY.md.
import { T } from './timeline';

// ---- What a day of agents leaves behind -------------------------------------------------------------

export type ItemKind = 'agent' | 'dev' | 'app' | 'wt' | 'stuck' | 'left';

export interface StoryItem {
  name: string;
  detail: string;
  kind: ItemKind;
  /** Memory in GB. */
  mem: number;
  /** Disk in GB (worktrees). */
  disk: number;
  /** Cleanup group: 0 idle dev servers, 1 left running, 2 worktrees deleted, -1 kept (in use, protected). */
  group: -1 | 0 | 1 | 2;
  /** The two letters on the card's badge. */
  badge: string;
}

/** Cards fall onto the desk in this order, one every `T.itemStep`; the physics desk makes one body per card. */
export const ITEMS: readonly StoryItem[] = [
  { name: 'Claude Code', detail: 'orbit · fixing a bug', kind: 'agent', mem: 0.9, disk: 0, group: -1, badge: 'CC' },
  { name: 'next-server', detail: 'npm run dev · :3241', kind: 'dev', mem: 3.2, disk: 0, group: 0, badge: 'nx' },
  { name: 'Codex', detail: 'api · reviewing PR 482', kind: 'agent', mem: 0.6, disk: 0, group: -1, badge: 'CX' },
  { name: 'node', detail: 'npm run dev', kind: 'dev', mem: 0.1, disk: 0, group: 0, badge: 'nd' },
  { name: 'next-server', detail: 'PR 482 · :3242', kind: 'dev', mem: 3.2, disk: 0, group: 0, badge: 'nx' },
  { name: 'Chrome', detail: '38 tabs', kind: 'app', mem: 2.4, disk: 0, group: -1, badge: 'Ch' },
  { name: 'worktree', detail: 'deps/ajv-8.20', kind: 'wt', mem: 0, disk: 9.4, group: 2, badge: 'wt' },
  { name: 'worktree', detail: 'deps/api-client', kind: 'wt', mem: 0, disk: 8.8, group: 2, badge: 'wt' },
  { name: 'pnpm', detail: 'install · axios', kind: 'stuck', mem: 0.1, disk: 0, group: 1, badge: 'pn' },
  { name: 'worktree', detail: 'deps/axios-1.20', kind: 'wt', mem: 0, disk: 9.1, group: 2, badge: 'wt' },
  { name: 'vite', detail: 'dev server · :5173', kind: 'dev', mem: 3.1, disk: 0, group: 0, badge: 'vi' },
  { name: 'worktree', detail: 'deps/brace-expansion', kind: 'wt', mem: 0, disk: 8.2, group: 2, badge: 'wt' },
  { name: 'github', detail: 'Connected tool', kind: 'left', mem: 0.18, disk: 0, group: 1, badge: 'mc' },
  { name: 'Docker', detail: '4 containers', kind: 'app', mem: 2.1, disk: 0, group: -1, badge: 'Dk' },
  { name: 'postgres', detail: 'Connected tool', kind: 'left', mem: 0.14, disk: 0, group: 1, badge: 'mc' },
  { name: 'worktree', detail: 'deps/date-fns-4', kind: 'wt', mem: 0, disk: 7.6, group: 2, badge: 'wt' },
  { name: 'tsserver', detail: 'language server', kind: 'left', mem: 1.2, disk: 0, group: 1, badge: 'ts' },
  { name: 'worktree', detail: 'feat/onboarding', kind: 'wt', mem: 0, disk: 9.3, group: 2, badge: 'wt' },
  { name: 'esbuild', detail: '--service', kind: 'left', mem: 0.3, disk: 0, group: 1, badge: 'es' },
  { name: 'Slack', detail: 'in use', kind: 'app', mem: 0.9, disk: 0, group: -1, badge: 'Sl' },
  { name: 'gradle', detail: 'daemon · idle 6 h', kind: 'left', mem: 0.48, disk: 0, group: 1, badge: 'gr' },
];

/** The status line under each card once Keel has looked at it, by kind. */
export const ITEM_TAGS: Record<ItemKind, { text: string; color: string }> = {
  agent: { text: 'Working · kept safe', color: 'var(--good)' },
  dev: { text: 'Idle for 3 h', color: 'var(--warn)' },
  app: { text: 'In use', color: 'var(--text3)' },
  wt: { text: 'Untouched for 18 days', color: 'var(--warn)' },
  left: { text: 'Left running · agent is gone', color: 'var(--warn)' },
  stuck: { text: 'Possibly stuck · 4 h', color: 'var(--warn)' },
};

/** Shown on a protected card that was thrown at the Trash (physics desk). */
export const PROTECTED_TAG = { text: 'In use · Keel keeps it', color: 'var(--good)' };

// ---- The captions over the desk ---------------------------------------------------------------------

export interface Caption {
  /** Fades in at `from` (-1: already there at the top) and out at `to`. */
  from: number;
  to: number;
  text: string;
  aside: string;
}

/** One caption at a time. The fifth (the fire) has a different aside on the physics desk, see FIRE_ASIDE.
 *  The first one sits over the hero, so it has no text, only a small hint (StoryHead draws it small): the hero's
 *  own headline is the one headline on the first screen. */
export const CAPTIONS: readonly Caption[] = [
  { from: -1, to: 0.04, text: '', aside: 'Scroll to watch a workday ↓' },
  { from: 0.05, to: 0.14, text: '9:41. Your agents get to work.', aside: 'Claude Code fixes a bug.' },
  { from: 0.14, to: 0.28, text: 'Codex starts two dev servers.', aside: 'Nobody stops them.' },
  {
    from: 0.28,
    to: T.chapters[1],
    text: 'Claude copies the project six times.',
    aside: 'Extra copies (git worktrees), 9 GB each.',
  },
  { from: T.chapters[1], to: T.panelOpen[0], text: 'Then things go wrong.', aside: '' },
  {
    from: T.panelOpen[0],
    to: 0.7,
    text: 'Keel opens from the menu bar.',
    aside: 'It finds servers idle for hours and copies untouched for days.',
  },
  {
    from: 0.7,
    to: T.chapters[3],
    text: 'You confirm. Keel clears them.',
    aside: 'Your agents keep working.',
  },
  {
    from: T.chapters[3],
    to: 1.2,
    text: 'Claude runs the tests again.',
    aside: 'This time they pass.',
  },
];
/** Index of the fire caption in CAPTIONS (its aside depends on the desk). */
export const FIRE_CAPTION = 4;
export const FIRE_ASIDE = {
  scroll: 'Memory and disk run low. You miss an agent’s request.',
  physics: 'Click Keel in the menu bar, or keep scrolling.',
};
/** On the physics desk, once Keel runs by hand, the fire caption turns into this. */
export const FIRE_CAPTION_CLEANING = {
  text: 'You confirm. Keel clears them.',
  aside: 'Your agents keep working.',
};

// ---- The terminal ------------------------------------------------------------------------------------

/** system: login banner. prompt: a typed command. out: tool output. good, warn, error: coloured output. */
export type TermKind = 'system' | 'prompt' | 'out' | 'good' | 'warn' | 'error';

export interface TermLine {
  /** The line appears at this point (a prompt types itself over the next 0.014). */
  at: number;
  kind: TermKind;
  text: string;
}

export const TERMINAL: readonly TermLine[] = [
  { at: 0.0, kind: 'system', text: 'Last login: Tue Oct 27 09:40:12 on ttys002' },
  { at: 0.055, kind: 'prompt', text: 'claude "fix the login redirect bug"' },
  { at: 0.075, kind: 'out', text: '⏺ Read src/auth/session.ts' },
  { at: 0.085, kind: 'out', text: '⏺ Update src/auth/session.ts (+12 −4)' },
  { at: 0.1, kind: 'prompt', text: 'codex "run the dev server and check the flow"' },
  { at: 0.12, kind: 'out', text: '⏺ npm run dev -- -p 3241' },
  { at: 0.13, kind: 'good', text: '  ⎿ ▲ Next.js 16.3 · ready on localhost:3241' },
  { at: 0.155, kind: 'prompt', text: 'codex "review PR 482 in a worktree"' },
  { at: 0.17, kind: 'out', text: '  ⎿ git worktree add ../orbit-pr-482' },
  { at: 0.18, kind: 'good', text: '  ⎿ ready on localhost:3242' },
  { at: 0.215, kind: 'prompt', text: 'claude "bump every dependency, one worktree each"' },
  { at: 0.235, kind: 'out', text: '⏺ Created 6 worktrees · pnpm install ×6' },
  { at: 0.25, kind: 'warn', text: ' WARN  deprecated inflight@1.0.6' },
  { at: 0.29, kind: 'prompt', text: 'codex mcp add github && codex mcp add postgres' },
  { at: 0.31, kind: 'out', text: '  ⎿ 2 connected tools' },
  { at: 0.37, kind: 'prompt', text: 'claude "run the full test suite"' },
  { at: 0.39, kind: 'out', text: '⏺ npx vitest run' },
  { at: 0.4, kind: 'out', text: '  ⎿ Running 1,284 tests…' },
  { at: 0.46, kind: 'warn', text: '<--- Last few GCs --->' },
  { at: 0.49, kind: 'error', text: 'API Error: your computer went to sleep mid-response' },
  {
    at: 0.53,
    kind: 'error',
    text: 'FATAL ERROR: Reached heap limit Allocation failed - JavaScript heap out of memory',
  },
  { at: T.forceQuit, kind: 'error', text: 'zsh: killed     npx vitest run' },
  { at: 0.585, kind: 'prompt', text: 'why is everything so slow' },
  { at: 0.6, kind: 'error', text: 'zsh: command not found: why' },
  { at: T.rerun, kind: 'prompt', text: 'claude "run the full test suite"' },
  { at: 0.82, kind: 'out', text: '⏺ npx vitest run' },
  { at: 0.86, kind: 'good', text: '  ⎿ ✓ 1,284 passed (41.2s)' },
];

/** Text colour of each kind of terminal line. */
export const TERM_COLORS: Record<TermKind, string> = {
  system: '#6E727B',
  prompt: '#EDEEF0',
  out: '#B5B8C0',
  good: '#7DD99E',
  warn: '#E0A93A',
  error: '#FF6B5E',
};

// ---- Notifications -----------------------------------------------------------------------------------

export interface Note {
  title: string;
  body: string;
  /** Colour of the dot. */
  dot: string;
  /** The notification slides in at this point (it takes 0.02). */
  at: number;
}

export const NOTES: readonly Note[] = [
  {
    title: 'Codex',
    body: 'api is waiting for your approval. You missed it 40 minutes ago.',
    dot: 'var(--warn)',
    at: T.alerts[0],
  },
  { title: 'Claude Code', body: 'Your computer went to sleep mid-response.', dot: 'var(--crit)', at: T.alerts[1] },
  { title: 'Storage', body: 'Your startup disk is almost full.', dot: 'var(--crit)', at: T.alerts[2] },
  { title: 'Low memory', body: 'Close some apps to keep working.', dot: 'var(--crit)', at: T.alerts[3] },
];

// ---- The Keel panel ----------------------------------------------------------------------------------

/** The three cleanup buttons, in the order of the groups (ITEMS[].group 0, 1, 2). */
export const ACTIONS: readonly string[] = [
  'Stop 3 idle dev servers · 9.6 GB',
  'Stop 6 left running · 2.4 GB',
  'Move 6 old worktrees to Trash · 52 GB',
];

// ---- The chapters ------------------------------------------------------------------------------------

/** The story's four chapters, as the header over the stage names them. They start at T.chapters[0..3]. */
export const CHAPTERS = ['A workday', 'Trouble', 'Keel steps in', 'Back to work'] as const;
