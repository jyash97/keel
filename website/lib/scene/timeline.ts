// timeline.ts: the named moments of the scroll story, in one place.
//
// The story is driven by one number, `p` (0 to 1): how far you have scrolled through the story section
// (see STORY.md). Every moment below is a position on that line: a pair is [start, end] (the animation
// runs between them, see `win()` in keel-scene.ts), a single number is the instant something flips.
// Move a moment by editing it here; the text and terminal script that goes with it is in story-script.ts.

/** Cleanup groups: [start, end] of each group's "Working…" window, in the order of the panel's three buttons. */
const groups: [number, number][] = [
  [0.665, 0.7], // 0: stop the idle dev servers
  [0.69, 0.725], // 1: stop what was left running
  [0.72, 0.755], // 2: move the old worktrees to the Trash
];

export const T = {
  // ---- The hero and the boat (the first 6% of the scroll)
  /** The motor starts and the sea widens under the boat. */
  boatMotor: [0.002, 0.012],
  /** The boat accelerates off to the right. */
  boatLeaves: [0.01, 0.045],
  /** The bow settles back down after the boat has gone. */
  boatSettles: [0.04, 0.05],
  /** After this the hero's wake canvas stops drawing. */
  wakeOff: 0.075,
  /** The hero text, buttons and scrim fade out. */
  heroFade: [0.03, 0.06],
  /** Reduced motion has no fade: the hero is simply gone from here. */
  heroGoneReduced: 0.04,

  // ---- The day (a Mac fills up with what agents leave behind)
  /** Where the progress bar's four chapters start and end: the day, the fire, Keel opens, the result. */
  chapters: [0.05, 0.42, 0.62, 0.86, 0.97],
  /** The first falling item lands at this point, each next one `itemStep` later; a fall takes `itemFall`. */
  itemFirst: 0.07,
  itemStep: 0.02,
  itemFall: 0.035,
  /** The clock runs from 09:41 at the start of the day to 16:40 when Keel opens. */
  dayStart: 0.05,
  /** The memory graph spans the day: from here to the end of the result chapter. */
  graph: [0.05, 0.95],
  /** The physics desk only takes the mouse between these points (the hero and the closing CTA own the clicks). */
  deskLive: [0.05, 0.965],
  /** Scrolling back above this restarts the day (physics desk). */
  deskReset: 0.03,
  /** The "drag me into the Trash" hint is shown between these points. */
  dragHint: [0.12, 0.42],

  // ---- The fire
  /** The wallpaper heats up (calm, then red) ... */
  heat: [0.34, 0.56],
  /** ... and cools when Keel starts. */
  cool: [0.66, 0.72],
  /** Alerts slide in at these points (Codex, Claude Code, Storage, Low memory), each takes 0.02. */
  alerts: [0.36, 0.47, 0.5, 0.535],
  /** The Force Quit dialog opens (the terminal also prints `zsh: killed` here). */
  forceQuit: 0.555,
  /** How long the dialog takes to appear. */
  forceQuitIn: 0.02,
  /** The terminal's error colouring ends when the test suite is run again. */
  rerun: 0.8,

  // ---- Keel opens and cleans
  /** The panel drops out of the menu bar icon. */
  panelOpen: [0.62, 0.64],
  /** The "Idle 3 h" and "Old" tags appear on the cards just before the panel is done. */
  tags: [0.635, 0.66],
  /** The alerts and the dialog are blown away. */
  blast: [0.66, 0.69],
  /** Keel is running (physics desk: cleanup starts). */
  cleanStart: 0.665,
  groups,
  /** The worktrees are in the Trash (the end of the last group). */
  worktreesTrashed: groups[2][1],
  /** "Keep awake" turns on once the first group has finished. */
  awake: groups[0][1],
  /** The wallpaper turns to calm blue water. */
  water: [0.7, 0.9],

  // ---- The result
  /** The Trash is emptied (the disk bar shrinks). */
  trashEmpty: [0.84, 0.86],
  /** The Trash icon hops as it empties. */
  trashLift: [0.84, 0.87],
  /** The Trash tooltip fades out. */
  trashTip: [0.9, 0.92],
  /** The cards that are kept (agents and apps in use) settle into a row. */
  settle: [0.86, 0.92],
  /** The closing call to action fades in over the desk. */
  cta: [0.94, 0.99],
  /** Reduced motion: the CTA is on from here. */
  ctaReduced: 0.95,
} as const;

/** A [start, end] pair on the scroll line. */
export type Range = readonly [number, number];
