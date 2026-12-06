# The story: how the scroll animation works

The top of the landing page is one long scroll story ("A workday with AI coding agents"): a Mac fills up with
what AI agents leave behind, memory runs out, alarms go off, Keel opens from the menu bar and clears it. This
file is the map. Read it before changing a number in `lib/scene/`.

```
lib/scene/
  keel-scene.ts   the scene: measure() -> p, frame() -> animation loop, renderVals() -> values for the sections
  timeline.ts     T: the named moments (where on the scroll line each thing happens)
  story-script.ts the words and the cast: captions, terminal lines, notifications, panel actions, the cards
  dom-ids.ts      the ids and selectors the scene looks up in the DOM (the contract with the components)
  use-scene.ts    React glue: one scene per page, loads Matter.js, returns `SceneVals`
  types.ts        SceneVals = ReturnType<KeelScene['renderVals']>
  scene-base.ts   state + setState + subscribe (the little part of a React class component the scene needs)
../theme.ts       Auto / Light / Dark: storage key, read, apply
```

## The one number: `p`

`#keel-story` is a section ten stage-heights tall. Inside it a _stage_ (`position: sticky`, one screen high)
stays on screen while the page scrolls past. `measure()` (on scroll and resize) turns the scroll position
into **`p`, from 0 (stage just reached the top) to 1 (stage about to leave)**:

```
p = (header height - story.top) / (story height - stage height)
```

Everything in the story is a function of `p`. `p` is stored in the scene's state (`state.p`); `renderVals()`
calls it `q` (same number) because `p` is also the name of a property in some drawing code.

The stage height is CSS: `--stageH: clamp(560px, calc(100svh - 64px), 940px)` and `--storyH: calc(var(--stageH) * 10)`
(landing.css). `v.storyHeight` / `v.stageHeight` are just `'var(--storyH)'` / `'var(--stageH)'`; `measure()` reads the
stage's real height back, so CSS and script cannot disagree, and there is no layout shift when the script starts.

## Reading the code

- **`seg(p, a, b)`** is the workhorse: 0 while `p < a`, 1 once `p > b`, a straight line between. "This
  animation runs from a to b." `win(p, T.heroFade)` is the same with a range from the timeline.
  `outCubic`, `outBack`, `inCubic` shape it (ease-out, overshoot, ease-in).
- **`hot`** (0..1, in `frame()`): how on fire the wallpaper is. Rises over `T.heat`, falls over `T.cool`. It
  mixes the calm palette with the red one and speeds up the shader's clock.
- **`res`** (0..1): how much of the wallpaper has turned to calm blue water after the cleanup (`T.water`).
  `hot` and `res` only feed the wallpaper shader.
- **`_P`** (`this._P`): the physics world (Matter.js engine, the bodies, the animations in flight, the
  cleanup clock). It exists only while the physics desk is on; `null` otherwise. Most physics code starts
  with `const P = this._P`.
- **`state.ph`**: what the physics world reports back for the screen (memory, disk, which group is working,
  freed GB...). `renderVals()` uses it instead of the scroll model when the desk is physical.
- **Two modes, one screen.** _Scroll model_: every number on screen is computed from `p` alone
  (`model()`, `fallT`, `scatterT`). _Physics_: cards are real bodies and the numbers come from `state.ph`.
  The scroll model is used for reduced motion, before Matter.js has loaded, and if it fails to load.
  `renderVals()` branches on `physics` for exactly the values that differ.

## The moments

Positions on `p`. Pairs are `[start, end]`. All of them live in `lib/scene/timeline.ts` (`T`); the text that
goes with them is in `story-script.ts`.

| Moment                                                             | `p`                                | Key                                   |
| ------------------------------------------------------------------ | ---------------------------------- | ------------------------------------- |
| Motor starts, sea widens under the boat                            | 0.002 - 0.012                      | `T.boatMotor`                         |
| Boat leaves                                                        | 0.01 - 0.045                       | `T.boatLeaves`                        |
| Bow settles, hero wake canvas stops at 0.075                       | 0.04 - 0.05                        | `T.boatSettles`, `T.wakeOff`          |
| Hero text, buttons and scrim fade out                              | 0.03 - 0.06                        | `T.heroFade`                          |
| The day: clock starts at 09:41, memory graph starts                | 0.05                               | `T.dayStart`, `T.graph`               |
| Cards fall (card `i` starts at `0.07 + i * 0.02`, falls for 0.035) | 0.07 - 0.505                       | `T.itemFirst`, `itemStep`, `itemFall` |
| Chapters: the day, the crash, Keel, after (ends at 0.97)           | 0.05 / 0.42 / 0.62 / 0.86          | `T.chapters`                          |
| Wallpaper heats up                                                 | 0.34 - 0.56                        | `T.heat`                              |
| Alerts slide in (Codex, Claude Code, Storage, Low memory)          | 0.36, 0.47, 0.50, 0.535            | `T.alerts`                            |
| Force Quit dialog (and `zsh: killed`)                              | 0.555 - 0.575                      | `T.forceQuit`                         |
| "Idle 3 h" / "Old" tags appear on the cards                        | 0.635 - 0.66                       | `T.tags`                              |
| Keel's panel opens from the menu bar icon                          | 0.62 - 0.64                        | `T.panelOpen`                         |
| Alerts and dialog blown away                                       | 0.66 - 0.69                        | `T.blast`                             |
| Cleanup starts; wallpaper cools                                    | 0.665; 0.66 - 0.72                 | `T.cleanStart`, `T.cool`              |
| Cleanup groups (dev servers, left running, worktrees)              | 0.665-0.70, 0.69-0.725, 0.72-0.755 | `T.groups`                            |
| Worktrees are in the Trash                                         | 0.755                              | `T.worktreesTrashed`                  |
| Wallpaper turns to water                                           | 0.70 - 0.90                        | `T.water`                             |
| Test suite runs again, terminal calm                               | 0.80                               | `T.rerun`                             |
| Trash emptied (disk bar shrinks, icon hops)                        | 0.84 - 0.86 / 0.87                 | `T.trashEmpty`, `T.trashLift`         |
| Kept cards (agents, apps in use) settle in a row                   | 0.86 - 0.92                        | `T.settle`                            |
| Closing call to action fades in                                    | 0.94 - 0.99                        | `T.cta`                               |

Terminal lines, captions and notifications have their own times in `story-script.ts` (a terminal line
appears at `at`, a prompt types itself over the next 0.014).

### Moving a moment

1. Change its entry in `T` (`timeline.ts`). Code that uses `T.x` follows; nothing else to touch.
2. If other things must move with it, they are tied in one of three places: the _script times_
   (`story-script.ts`: a caption's `from`/`to`, a terminal line's `at`, a note's `at`; some are written as
   `T.something` where they must stay in step, the rest are plain numbers), the _derived values_ in
   `renderVals()` (the clock runs from `T.dayStart` to `T.panelOpen[0]`; `tags` end where `blast` starts), and
   the _physics reset_ point `T.deskReset`.
3. Check the order still makes sense: alerts before the dialog before the panel before the blast before the
   cleanup groups before the Trash is emptied. Keep `T.cleanStart` equal to `T.groups[0][0]`.
4. Scroll through it with reduced motion on as well (`renderVals()` has switch points for that mode:
   `T.heroGoneReduced`, `T.ctaReduced` and the `q >= ...` tests).
5. The story is ten stages long. To make it longer or shorter, change `* 10` in `--storyH` (landing.css);
   `p` still runs 0..1 and nothing else changes (but everything scrolls faster or slower).

## The header over the stage

`components/sections/StoryHead.tsx` (styles: "The story header" in `landing.css`) draws the chapter number (1 to 4,
with "/ 4"), the chapter name (`CHAPTERS` in `story-script.ts`) as an overline, the headline (the caption: its bold
sentence, then the grey one) and one thin progress line with a notch where each chapter starts. It reads four
values: `v.chapter` (0-3, from `T.chapters`), `v.caption` (the caption whose `[from, to)` holds `p`; half way between
two indexes in a gap), `v.storyFill` (0..1 from `T.chapters[0]` to `T.chapters[4]`) and `v.progOpacity` (the number,
name and line wait for the hero to fade; only the headline shows over the hero).

- The progress line and the fade-in follow the scroll. A new chapter or caption is a transition on the clock, so a
  headline is never left half faded when the scroll stops.
- **The roll.** `--chs` is a registered custom property (`@property`, a `<number>`) set to `v.chapter`, with a
  420 ms transition on cubic-bezier(0.22, 1, 0.36, 1). Digit `k` is placed `(k - --chs)` digit heights below its
  clipped window and fades as it leaves it, so the old digit rolls up and out while the new one rolls up into
  place (scrolling back, it comes from above). A chapter change in the middle of a roll starts from where the
  digits are; a jump of two chapters rolls through the one between. At most two digits are ever visible.
- The name and the headline swap in step: the new one fades in and rises 7 px (420 ms); the old one rises 7 px
  away (300 ms) and is faded out by 150 ms. Scrolling back, they move the other way.
- Reduce motion: 150 ms crossfades, nothing moves. Opening the page in the middle of the story shows its chapter at
  once (transitions start two frames after mounting, `data-live`).
- The layers of each swap share one grid cell, so the header is always as tall as its tallest headline: no layout
  shift.

## The DOM contract (`dom-ids.ts`)

The scene finds elements by id; the components must keep these. Rename in `dom-ids.ts` and in the component
together, never in one place.

| id / selector                                | Where        | What the scene does with it                                                             |
| -------------------------------------------- | ------------ | --------------------------------------------------------------------------------------- |
| `#keel-story`                                | Story        | the section: `p` is measured from it; observed for on/offscreen (loop and CSS pause)    |
| `#keel-story > div`                          | Story        | the sticky stage: its height is read in `measure()`                                     |
| `#keel-desk`                                 | Story        | the physics world is exactly this box; the mouse is bound to it                         |
| `#keel-wallpaper`                            | Story        | `<canvas>`: the WebGL wallpaper (CSS gradient stand-in until the shader starts)         |
| `#keel-icon`                                 | Story        | the Keel menu bar icon: cleaned-up cards fly into it                                    |
| `#keel-trash`                                | Story        | the Trash: worktrees fly into it; dropping a card on it throws it away                  |
| `#keel-chip-N`                               | Story        | card `N` (index into `ITEMS`); position and opacity are written by hand in physics mode |
| `#keel-sea`, `#keel-wake`                    | Story (hero) | hero canvases: the widened sea (behind the boat), bubbles/foam/spray (in front)         |
| `.hero-boat svg`                             | Story (hero) | measured to place the stern and propeller of the hero's wake                            |
| `#keel-uwsec`                                | WaterSection | observed; gets `.is-offscreen` (CSS waves pause); its width places the boat             |
| `#keel-uwboat`, `#keel-uwwake`               | WaterSection | the closing boat (moved with `transform`, class `running`) and its wake canvas          |
| `#features`, `#privacy`, `#download`, `#faq` | sections     | the header marks the one in view (`v.nav_<id>`)                                         |
| `.site-foot`                                 | SiteFooter   | the header stops marking a section once the footer is in view                           |

The CSS also relies on a few: `#features + section` (FeatureGrid), `#privacy`, `#download`, `#faq` and
`.site-foot` get `content-visibility: auto` in landing.css.

The scene adds one class by hand: `.is-offscreen` on `#keel-story` and `#keel-uwsec` while they are not on
screen. React never sets `className` on those two, so it never fights it.

## The loop, the wallpaper and the water

- `frame(now)` is a `requestAnimationFrame` loop. It stops itself when neither the story nor the water
  section is on screen (an `IntersectionObserver` tracks both) and restarts when one comes back.
- **Wallpaper shader** (`drawWallpaper`): a mesh-gradient fragment shader on `#keel-wallpaper`. It starts on
  the first scroll, wheel, pointer, touch or key press (not on load, so the first paint and lab tools never
  pay for it), draws at most 30 times a second at 0.6 of CSS pixel scale, and is skipped on software
  renderers (SwiftShader, llvmpipe). A lost WebGL context is handled (`webglcontextlost` is cancelled; on
  `webglcontextrestored` the program is rebuilt). With reduced motion it draws once and again only when
  `hot`, `res`, the theme or the size changes.
- **Hero wake** (`heroWake`): two 2D canvases that draw the boat's foam and spray while it leaves (`p < T.wakeOff`).
- **Closing boat** (`uwBoatStep`): a small particle system on `#keel-uwwake`, only while `#keel-uwsec` is on screen.

## The physics desk

The design's best idea: the desk is a real physics world. Matter.js 0.20.0 (MIT) is loaded as a separate chunk
(`use-scene.ts`: `import('matter-js')` once the browser is idle, then `window.Matter = ...`, then
`scene.enablePhysics()`). If it never loads, the story is the scroll model above and nothing is lost.

- `physInit()` creates the engine, three walls (floor and sides; the desk's size, kept in sync by
  `physWalls()`), and, with a fine pointer (mouse), a `MouseConstraint` bound to `#keel-desk`. Touch and wheel
  are left to the browser, so the page keeps scrolling. Touch screens see the cards fall but cannot throw them.
- Card `i` becomes a body at `T.itemFirst + i * T.itemStep` (`physSpawn`); its element is moved by writing
  `transform` every frame (`physStep`). React renders the cards with constant styles in this mode so it never
  fights the loop.
- **Throwing**: `physRelease` runs when a drag ends. Within 90 px of the Trash: a card that Keel would clean
  (`group >= 0`) is sucked into the Trash; a protected one (agent or app in use, `group -1`) is thrown back
  and shows "In use · Keel keeps it".
- **Open Keel / scrolling past `T.cleanStart`**: `physStartCleanup()` removes the bodies group by group
  and flies each card into the icon (stopped) or the Trash (moved). `runKeel` is the click handler;
  `emptyTrash` empties the Trash.
- The numbers on the screen (memory, disk, group states) are computed from the bodies each frame into `state.ph`.
  The wallpaper heat follows the real memory pressure, so cooling the desk cools the wallpaper.
- Scrolling back above `T.deskReset` resets the world (`physReset`): the day starts again. `replay` does that
  and scrolls to the top.
- With reduced motion the physics is never started (`enablePhysics()` returns early).

## Theme

`lib/theme.ts`. The stored choice is `'system' | 'light' | 'dark'` under `localStorage['keel-theme']`; the
header button calls `'system'` **"Auto"** (it follows the OS). What the page uses is the resolved
`'dark' | 'light'` on `<html data-theme>` (plus `color-scheme`), set by the inline script in `layout.tsx`
before first paint and by `applyTheme()` afterwards. All colours are tokens in `app/globals.css` and
`app/landing.css` keyed on `:root[data-theme='light']`; the scene's own colours (shader palettes, canvas
foam) read `isDark()`.

## After the story: the features voyage

The features section right after the story is its next leg, but it is not part of the scene: the scene ends with
the story. `lib/voyage.ts` (one small script, through `components/FeatureVoyage.tsx`) writes how far each
feature's little story has got, following the scroll, and `app/features.css` draws that state, so the stories are
scrubbed by the scroll like the story itself (nothing on a timer). On wide screens a slice of the
same Mac (wallpaper, menu bar, the Keel panel) is pinned beside the scrolling text, the menu bar clock runs through
a day and a night (the wallpaper darkens for Stay awake), and Keel's mark sails down a course of one waypoint per feature (six).
README.md (_The features voyage_) has each feature's story and where to change it.
