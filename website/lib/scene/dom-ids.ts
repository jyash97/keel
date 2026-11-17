// dom-ids.ts: the DOM contract between the scene and the section components.
//
// The scene is plain TypeScript that looks elements up by id (it draws on canvases, moves the physics cards
// by hand and watches sections scroll in and out). The components must keep these ids and selectors, or the
// matching part of the scene quietly stops working. If you rename one, rename it here and in the component.
// STORY.md has the same list with what each one is for.

export const IDS = {
  // ---- Story.tsx
  /** The story section: 10 stage heights tall, its scroll position is `p`. */
  story: 'keel-story',
  /** The desk: the grey area the cards fall on. The physics world is exactly this box. */
  desk: 'keel-desk',
  /** The canvas behind the cards that draws the shader wallpaper (calm, then fire, then water). */
  wallpaper: 'keel-wallpaper',
  /** The Keel icon in the menu bar: cleaned-up cards fly into it (and it is a click target). */
  icon: 'keel-icon',
  /** The Trash on the desk: worktrees fly into it, and it is where you can throw a card. */
  trash: 'keel-trash',
  /** Hero canvas behind the boat: the sea that widens when the motor starts. */
  heroSea: 'keel-sea',
  /** Hero canvas in front of the boat: bubbles, foam and spray. */
  heroWake: 'keel-wake',

  // ---- WaterSection.tsx
  /** The closing water section (its CSS waves are paused when it is offscreen). */
  waterSection: 'keel-uwsec',
  /** The little boat on the closing water. */
  waterBoat: 'keel-uwboat',
  /** The canvas for that boat's wake. */
  waterWake: 'keel-uwwake',
} as const;

/** Each card on the desk has the id `keel-chip-<index into ITEMS>` (rendered from `v.items[i].domId`). */
export const chipId = (i: number): string => `keel-chip-${i}`;

export const SEL = {
  /** The hero boat's SVG: the wake canvas measures it to know where the stern and the propeller are. */
  heroBoatSvg: '.hero-boat svg',
  /** The sticky stage inside the story. Its real height is read in `measure()`; its CSS is `--stageH`. */
  stage: '#keel-story > div',
  /** The footer: the header stops marking a section once it is in view. */
  footer: '.site-foot',
} as const;

/** The sections the header marks as you scroll (also the targets of its links); `v.nav_<id>` carries the mark. */
export const NAV_SECTIONS = ['features', 'privacy', 'download', 'faq'] as const;
export type NavSection = (typeof NAV_SECTIONS)[number];
