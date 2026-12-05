# Keel website

The landing page, privacy page and terms for Keel: Next.js (App Router) exported as static files and served by
Cloudflare Pages. No server, no database, no cookies. Anonymous visit and click counts go to PostHog through a
2 KB client of our own, only when a PostHog key is set ([Analytics](#analytics)).

## Run it

```sh
cd website
npm install
npm run dev        # http://localhost:3000
npm run build      # static site in out/
npm run typecheck
npm run format     # prettier (single quotes, 120 columns: .prettierrc.json)
```

Node 22 (`.node-version`, the same version CI uses). After the first `npm install`, commit `package-lock.json` so
CI uses `npm ci` and caches the downloads. `npm start` serves the built `out/` folder locally.

## Deploy

**Automatic (Cloudflare Pages, recommended).** `.github/workflows/website.yml` type-checks and builds the site, and:

- every push to `main` that changes `website/` (or the workflow itself) is deployed to Cloudflare Pages at once;
- a pull request that changes `website/` is only built, as a check (never deployed);
- a push that changes only the app leaves the site alone;
- Actions > Website > Run workflow deploys `main` again, for example after changing a variable below.

Once:

1. Cloudflare dashboard > Workers & Pages > Create > Pages > _Upload assets_ (Direct Upload), project name `keel`
   (the same name as `wrangler.toml` and `PROJECT` in the workflow).
2. GitHub repo > Settings > Secrets and variables > Actions:
   - **Secrets:** `CLOUDFLARE_API_TOKEN` (an API token with _Cloudflare Pages: Edit_) and `CLOUDFLARE_ACCOUNT_ID`.
     Without them the site is still built and checked, but the deploy step fails and says what is missing.
   - **Variables** (all optional): `NEXT_PUBLIC_POSTHOG_KEY` turns on the site analytics,
     `NEXT_PUBLIC_POSTHOG_HOST` is only for an EU PostHog project ([Analytics](#analytics)), and
     `NEXT_PUBLIC_SITE_URL` overrides the site's address. An unset variable reaches the build as an empty string,
     which means "use the default".
3. The site's address is `https://keel.jyash97.com` (`lib/site.ts`). In the Pages project: _Custom domains > Set up
   a domain_ > `keel.jyash97.com`. If jyash97.com's DNS is on Cloudflare, the record is added for you; otherwise
   add a `CNAME` record `keel` → `keel.pages.dev` at your DNS provider first. `keel.pages.dev` stays reachable but
   is kept out of search results (`public/_headers`).

**By hand.** `npx wrangler login`, then `npm run deploy` (builds, then uploads `out/` to the `keel` project).

**Or Vercel** (with jyash97.com's DNS on Cloudflare). `vercel.json` has the build settings and the same security
headers as `public/_headers`:

1. vercel.com > Add New > Project > import `jyash97/keel`, set **Root Directory** to `website`, Deploy.
2. Project > Settings > Domains > add `keel.jyash97.com`. Vercel shows the DNS record it wants.
3. Cloudflare > jyash97.com > DNS > Add record: type `CNAME`, name `keel`, target the value Vercel showed
   (for example `cname.vercel-dns.com`), proxy status **DNS only** (grey cloud), so Vercel can issue the certificate.
4. Wait for the domain to show _Valid Configuration_ in Vercel. Then remove the _Deploy to Cloudflare Pages_ step
   from `.github/workflows/website.yml`: the workflow stays a build check, and does not fail on every push for
   want of the Cloudflare secrets.
5. For analytics, set `NEXT_PUBLIC_POSTHOG_KEY` (and `NEXT_PUBLIC_POSTHOG_HOST` for EU) under Project > Settings >
   Environment Variables, for Production only.

Vercel follows the same rule as the workflow (`scripts/vercel-ignore.sh`, the `ignoreCommand` in `vercel.json`):
on `main` it builds a push that changes `website/`, or a commit whose message says `[deploy site]`, and skips a
push that changes only the app. Pull requests and other branches always get a preview link (Vercel keeps previews
out of search by itself).

**Or Cloudflare's Git integration.** Connect the repo in Pages with root directory `website`, build command
`npm run build`, output directory `out`. (Then delete the deploy step from the workflow so it doesn't deploy
twice.)

## How it's built

```
app/                    pages: / (landing), /privacy/, /terms/, 404, sitemap.xml, robots.txt, manifest
  layout.tsx            fonts (next/font, self-hosted), metadata, the before-paint theme script, <Analytics />
  page.tsx              the landing page (a server component): the static sections, JSON-LD (app + FAQ)
  globals.css           colour tokens (dark default, light under <html data-theme>), focus ring, .sr-only
  landing.css           the landing page's styles, its own tokens, the stage size, below-the-fold rules
  features.css          the features voyage: its layout, the pinned stage and every state of its illustrations
components/
  KeelSite.tsx          the client half of the landing page: header + story, driven by the scene
  FeatureVoyage.tsx     the features section's one script (lib/voyage.ts); renders nothing
  Analytics.tsx         sends a page view after each page renders (in layout.tsx); renders nothing
  FeatureBlock.tsx      one feature: its text, then its illustration
  KeelLogo, Icons, Chevron, PanelTabs   small shared pieces (the mark, line icons, the story panel's tabs)
  sections/             one file per part of the landing page, top to bottom:
                          client (draw the scene's values `v`): SiteHeader, Story (with HeroBoat)
                          server (static HTML, no props): Features (+ FeatureStage, FeatureMockups,
                          FeaturePanel), FeatureGrid,
                          PrivacySection, SetupSection, DownloadSection, FaqSection, WaterSection, SiteFooter
  legal/                the frame and styles of /privacy/ and /terms/
lib/
  analytics.ts          the anonymous visit and click counts (PostHog, no SDK, no cookies); off without a key
  voyage.ts             the features voyage: which feature and which beat of its story is on screen
  site.ts               the site's address and every outside link (download, GitHub, Sponsors, Buy Me a Coffee)
  theme.ts              Auto / Light / Dark: storage key, read, apply, the inline script
  wave-path.ts          the SVG path of a calm wave (the hero and the closing water)
  content/              the words: features, FAQ, the events the privacy page lists
  scene/                everything that moves: the scroll story, the water and boats, the physics desk
public/_headers         Cloudflare Pages headers: security (CSP, HSTS...), noindex for previews, caching
vercel.json             the same headers and the build settings, for Vercel
wrangler.toml           the Cloudflare Pages project (`keel`, output `out/`), for `npm run deploy`
scripts/vercel-ignore.sh  tells Vercel which pushes to build
```

**Server sections, client scene.** `app/page.tsx` is a server component: it renders the static sections
(features, privacy, setup, download, FAQ, water, footer) to HTML at build time and passes them to
`<KeelSite below footer>`, the page's one client component (besides `<Analytics />`, which renders nothing). The
scene re-renders only the header and the story; the static sections ship as HTML and are never hydrated or
re-rendered. The static sections take no props and read their links from `lib/site.ts`.

**The scene** is the code of everything that moves, and it is the source of truth for the animation (it began
as a design tool's script; the design is no longer kept in step with it). `lib/scene/keel-scene.ts` is a
plain TypeScript class: `measure()` turns the scroll position into the story's progress `p`, `frame(now)` runs
the animation loop, `renderVals()` turns its state into the values the sections draw (`v.memText`,
`v.panelOpacity`...). Its type, `SceneVals`, is inferred from `renderVals()`. `use-scene.ts` connects it to
React with `useSyncExternalStore`. Type checking is off inside `keel-scene.ts` only. **[STORY.md](STORY.md)**
explains the model (`p`, `seg`, the moments table, how to move one, the ids the scene looks up, how the physics
desk works): read it before changing a number.

**Physics desk.** The desk in the story is a real physics world: grab a card, throw it in the Trash, click
Keel to clean up. It uses Matter.js (MIT), loaded as its own chunk when the browser is idle; until then (and
with _Reduce motion_, and on touch screens for the throwing) the story is a plain scroll animation.

**The features voyage.** The features section is the story's next leg, told with the Keel panel. On wide screens
(1024 px wide and 640 px tall or more, motion allowed) it is a pinned stage: a slice of the same Mac (wallpaper,
menu bar, the Keel panel) stays put on the right while each feature's text scrolls past on the left, one screen
and a bit per feature; a course on the left (one waypoint per feature, links to each) shows where you are, with
Keel's mark sailing down it. As a feature's text crosses the middle of the screen its illustration takes the
stage, the shared tab pill slides to its tab, and its own short story plays out in up to three beats as you keep
scrolling (and backwards when you scroll back). The clock in the menu bar runs through a day and a night; the
wallpaper darkens for the night of Walk away and warms while memory is very tight. On phones and tablets each
feature shows its own illustration, which plays its beats once, on a timer, when it comes into view. With
_Reduce motion_, or without JavaScript, nothing moves and nothing is pinned: every illustration is drawn in its
finished (resting) state, which is also what its `mockupLabel` describes.

| Feature   | Its story (beats 1, 2, 3)                                                                                                      |
| --------- | ------------------------------------------------------------------------------------------------------------------------------ |
| Limits    | Pause at 90% goes on and its tick appears; the meters fill and count up (amber); the session pauses                            |
| Accounts  | the pointer opens the Work pill; Personal is picked, the pill, menu bar and cards follow; (rests)                              |
| Needs you | a notification arrives, rows turn amber; Allow is clicked in it and the session works again; stuck flag                        |
| Memory    | memory gets tight (amber); very tight (red): agents on hold, commands frozen; memory frees, they carry on                      |
| Walk away | Agent Awake is switched on; night falls and the lid closes, still working; the lid opens: Lid check                            |
| Cleanup   | six worktrees are ticked; Move to Trash is clicked, they fly into the Trash and the freed GB count up                          |
| Skills    | skills from Claude Code, Codex, Gemini CLI and Cursor stream into one list; Use everywhere is switched on; a hook needs a look |

How it works, and where to change it:

- **One script, no animation in it.** `lib/voyage.ts` (through `components/FeatureVoyage.tsx`, about 1.5 KB
  gzipped) only writes state: `data-beat` (0 to 3) on each illustration, `data-active` on the one on the stage,
  `data-ch` / `data-beat` on the stage, `--fx-at` (the boat's place) on the course, `data-dir` (`up` skips the
  waits and clicks). One passive scroll listener, at most one `requestAnimationFrame` per frame, and only while the
  section is near the screen. It writes nothing with _Reduce motion_. When a beat starts is `BEATS` (wide screens:
  how far through a feature's row) and `PLAY_MS` (phones).
- **The motion is CSS** (`app/features.css`), transitions on `transform` and `opacity` only: in 250 ms, out
  150 ms, `cubic-bezier(0.22, 1, 0.36, 1)`; numbers and meters take 700 ms (a registered `--fx-n` integer is
  transitioned and shown with a CSS counter). Nothing loops. Where the browser has scroll-driven animations, the
  text that is not being read is dimmed by a `view()` timeline; elsewhere the script's `data-active` does it.
- **A story lives in its illustration** (`components/sections/FeatureMockups.tsx`). `<S b="1 2">` shows its content
  only at beats 1 and 2 (`r` = the resting state); `from` is where it moves in from, `delay` / `leave` wait for a
  click; `beats([b0, b1, b2, b3, rest])` gives a meter or a number its value per beat; `<Pointer b="2" press="2">`
  is the mouse, placed on what it clicks. Change the lists and values there; `FeaturePanel.tsx` explains them.
- **The shared panel parts** (header pill, memory status, tabs, Agent Awake footer, menu bar, clock) are drawn once
  on the stage, so their states are written per feature in section 6 of `features.css`
  (`[data-ch='accounts'][data-beat='2'] ...`). The same rules drive each illustration's own copy on phones.
- **Layout.** On wide screens `FeatureBlock`'s wrapper is `display: contents`: the text joins the middle column of
  one grid and every illustration is stacked, sticky, over the stage in the right column, so no height changes
  when a feature swaps (no layout shift) and the text stays in reading order. The stage's size and the panel's
  place are the `--fx-*` tokens at the top of section 4; shorter screens draw the stage at 90% or 80%.
- **Analytics** are unchanged: each feature's text (`<article>`) carries `data-analytics-section="feature_<id>"`.
- **New feature?** An entry in `lib/content/features.ts`, an illustration in `FeatureMockups.tsx`, a line in
  `Features.tsx`, a time in the menu bar clock (`FeaturePanel.tsx`) and its rule in section 6 of `features.css`.

**Theme.** Auto / Light / Dark. The choice is saved in `localStorage` (`keel-theme`) as `system`, `light` or
`dark` ("Auto" is how the button labels `system`: it follows the Mac or phone). A tiny script in `layout.tsx`
(`themeInitScript` from `lib/theme.ts`) puts the resolved `dark` or `light` on `<html data-theme>` before the
first paint, so there is no flash; after hydration the scene takes over (`applyTheme`). The colours are tokens in
`app/globals.css` (shared with the legal pages) and `app/landing.css`.

**Performance.** The story's size is CSS (`--stageH`), so nothing shifts when scripts start. The WebGL
wallpaper starts on the first scroll, pointer or key press (a CSS gradient stands in) and is skipped on software
renderers; the animation loop and the water's CSS waves stop while offscreen; the sections below the story use
`content-visibility: auto`. Fonts are self-hosted.

**Headers.** `public/_headers` (Cloudflare) and `vercel.json` (Vercel) set the same strict Content-Security-Policy
(every script, style, font and image is first-party; `connect-src` also allows `https://us.i.posthog.com` and
`https://eu.i.posthog.com` for the analytics), HSTS and `X-Frame-Options`. `public/_headers` also sends
`X-Robots-Tag: noindex` on `keel.pages.dev` and its preview deployments (`<hash>.keel.pages.dev`); Vercel does that
for its previews by itself. If the site ever loads something from another origin, add it to the CSP in both files.

**Downloads.** Buttons point at `releases/latest/download/Keel.dmg`. The release workflow uploads each disk
image a second time under that fixed name, so the link always gets the newest version.

**Accessibility and motion.** The story, the features voyage and the water respect _Reduce motion_; the FAQ is native
`<details>`; every link and button has a visible focus ring (one rule in `globals.css`); a skip link jumps past
the long story.

## Analytics

The site counts anonymous visits and clicks in PostHog (the same tool as the app's opt-in stats, but a separate
switch and data). There is no posthog-js: `lib/analytics.ts` (about 2 KB gzipped) posts the events to PostHog's
public `/batch/` endpoint with `navigator.sendBeacon` (or `fetch` with `keepalive`), so a click that leaves the page
is not lost. Every event and property, and the privacy promises, are in
[docs/PRIVACY.md](../docs/PRIVACY.md#website-analytics); the privacy page lists them in plain words
(`lib/content/analytics-events.ts`).

- **Off unless it should be on.** Nothing runs, and nothing is sent, without `NEXT_PUBLIC_POSTHOG_KEY` (a `phc_...`
  project key), on any address but the site's own (`lib/site.ts`: so never on localhost or a preview deployment),
  or when the browser sends Do Not Track or Global Privacy Control.
- **Cookieless and anonymous.** One random id per tab session (`sessionStorage`, key `keel-visit`), no cookies, no
  localStorage, no person profiles (`$process_person_profile: false`), no GeoIP (`$geoip_disable: true`). The page
  address is sent without its query string except `utm_*` tags; the referrer as its origin only.
- **Clicks come from attributes**, read by one listener on `document`, so the static sections stay server
  components:
  - `data-analytics="<name>"` on a link or button sends `cta_clicked {cta, location}` (plus `domain` for a link to
    another site);
  - any link to a `.dmg` sends `download_clicked {location, file}` instead (one event per click: downloads are
    never also a `cta_clicked`);
  - any other link to another site sends `outbound_clicked {domain, location}`;
  - `location` is the nearest `data-analytics-location` (`nav`, `menu`, `hero`, `story_end`, `story_desk`,
    `privacy_section`, `download_section`, `faq`, `footer`, `legal_header`; `page` if none);
  - `data-analytics-section="<name>"` sends `section_viewed` once per page view, after it is 40% in view (or fills
    40% of the screen) for half a second; `data-analytics-faq="<id>"` on a `<details>` sends `faq_opened` with the
    id from `lib/content/faq.ts` (keep ids stable); `data-analytics-progress` marks the scroll story.
  - The theme button and the phone menu are tracked in the scene's handlers (`lib/scene/keel-scene.ts`).
- **New button or link?** Give it `data-analytics="<name>"` (and its container a `data-analytics-location` if it
  is somewhere new), then add the name to the table in docs/PRIVACY.md. A new event needs a line in
  `lib/content/analytics-events.ts` too.
- **Try it locally.** `NEXT_PUBLIC_ANALYTICS_DEBUG=1 npm run dev` logs each event to the console instead of
  sending it (on any address, no key needed). Turn on Do Not Track to see it stay silent.

### Setup (once)

1. In PostHog (the project the app's stats use, or a new one for the site), copy the **Project API key**
   (`phc_...`; it is public, not a secret).
2. PostHog > Project settings: turn on **Discard client IP data**. The privacy page says the site asks PostHog not
   to store IP addresses; this setting is what makes that true.
3. Vercel > the project > Settings > Environment Variables, for **Production** only: `NEXT_PUBLIC_POSTHOG_KEY` =
   the key, and for an EU project `NEXT_PUBLIC_POSTHOG_HOST` = `https://eu.i.posthog.com` (default
   `https://us.i.posthog.com`). `NEXT_PUBLIC_` values are built into the page, so redeploy after setting them.
   (Leave them off Preview: previews would not send anyway, as they are not on the site's address.) For the
   Cloudflare deploy, add the same two as repository Actions **variables** (Settings > Secrets and variables >
   Actions > Variables): `.github/workflows/website.yml` passes them to the build.
   A host other than the US or EU cloud (a reverse proxy) must also be added to `connect-src` in `vercel.json` and
   `public/_headers`.
4. Open the live site with Do Not Track off, then PostHog > Activity: a `$pageview` with `$lib = keel-site` should
   arrive within seconds. Click Download and check `download_clicked`.

### Suggested insights

- **Web analytics:** PostHog's Web analytics dashboard works with these events (it reads `$pageview`,
  `$session_id`, `$pathname`, `$referring_domain` and the `utm_*` properties): visitors, top pages, referrers,
  campaigns. Device and browser breakdowns are empty (no user agent parsing); use `viewport` instead.
- **Visit → download funnel:** `$pageview` (`$pathname = /`) → `section_viewed` (`section = download`, optional) →
  `download_clicked`, counted by unique `distinct_id` (one tab session). Break down by `$referring_domain` or
  `utm_source`.
- **CTA clicks by location:** trend of `cta_clicked` and `download_clicked`, broken down by `location`; a second
  breakdown by `cta` for `cta_clicked`.
- **Sections viewed:** `section_viewed` broken down by `section`, as unique `distinct_id`, divided by `$pageview` on
  `/`: how far people get, and which feature blocks are seen.
- **Reading the story:** `story_progress` by `percent` (where people give up on the scroll story) next to
  `scroll_depth` by `percent`.
- **FAQ:** `faq_opened` broken down by `question`: what people want answered before they download.
- **Traffic by source:** `$pageview` broken down by `$referring_domain`, then `utm_source` / `utm_campaign` (put
  `?utm_source=...&utm_campaign=...` on links you share).
- **Support:** `cta_clicked` where `cta` is `sponsor` or `coffee`.
- **Time on page:** `time_on_page` by `bucket` (sent when the tab is closed or left; mobile browsers that kill tabs
  in the background may not send it).

**Real download counts** come from GitHub, not from clicks (a click is not a finished download, and people also
download from the releases page): each release asset's `download_count`, for example
`gh api repos/jyash97/keel/releases --jq '.[] | {tag: .tag_name, assets: [.assets[] | {name, download_count}]}'`
(`Keel.dmg` is the copy the site's button downloads; `Keel-unreleased.dmg` is the rolling pre-release build).
