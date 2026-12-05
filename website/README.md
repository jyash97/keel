# Keel website

The landing page, privacy page and terms for Keel: Next.js (App Router) exported as static files and served by
Cloudflare Pages. No server, no database, no analytics on the site.

## Run it

```sh
cd website
npm install
npm run dev        # http://localhost:3000
npm run build      # static site in out/
npm run typecheck
npm run format     # prettier (single quotes, 120 columns: .prettierrc.json)
```

Node 22 (`.node-version`; 20 also works). After the first `npm install`, commit `package-lock.json` so CI uses `npm ci` and caches the downloads.

## Deploy to Cloudflare

**Automatic (recommended).** `.github/workflows/website.yml` builds every change under `website/` as a check
(pull requests and `main` are never deployed), and deploys to Cloudflare Pages when a **stable release** is
published: the site is built from the latest stable release tag, so it always describes the app people can
download. A beta (pre-release) does not change the site. The deploy starts when *Prepare release* or *Release*
finishes, or when a stable release is published by hand; a release made with the default token does not start
other workflows by itself, which is why it listens for those two. To publish site changes without a release, run
the workflow by hand (Actions > Website > Run workflow), which deploys the latest stable release again; changes
merged to `main` go live with the next release. Once:

1. Cloudflare dashboard > Workers & Pages > Create > Pages > *Upload assets*, project name `keel`.
2. GitHub repo > Settings > Secrets and variables > Actions: add the secrets `CLOUDFLARE_API_TOKEN` (an API
   token with *Cloudflare Pages: Edit*) and `CLOUDFLARE_ACCOUNT_ID`.
3. The site's address is `https://keel.jyash97.com` (`lib/site.ts`; the variable `NEXT_PUBLIC_SITE_URL`
   overrides it). In the Pages project: *Custom domains > Set up a domain* > `keel.jyash97.com`. If
   jyash97.com's DNS is on Cloudflare, the record is added for you; otherwise add a `CNAME` record
   `keel` → `keel.pages.dev` at your DNS provider first. `keel.pages.dev` stays reachable but is
   kept out of search results (`public/_headers`).

**Or Vercel** (with jyash97.com's DNS on Cloudflare). `vercel.json` has the build settings and the same security
headers as `public/_headers`:

1. vercel.com > Add New > Project > import `jyash97/keel`, set **Root Directory** to `website`, Deploy.
2. Project > Settings > Domains > add `keel.jyash97.com`. Vercel shows the DNS record it wants.
3. Cloudflare > jyash97.com > DNS > Add record: type `CNAME`, name `keel`, target the value Vercel showed
   (for example `cname.vercel-dns.com`), proxy status **DNS only** (grey cloud), so Vercel can issue the certificate.
4. Wait for the domain to show *Valid Configuration* in Vercel. Leave the Cloudflare secrets unset in GitHub, so
   the *Website* workflow only builds and checks the site and never deploys to Cloudflare too.

Vercel builds only what should go live (`scripts/vercel-ignore.sh`, the `ignoreCommand` in `vercel.json`): on
`main`, a **release** (the `Release X.Y.Z` commit Prepare release makes), a push that changes **only the website**,
or a commit whose message says `[deploy site]`. App work that is not released yet leaves the live site alone, so it
never describes features people can't download. Pull requests and other branches always get a preview link (kept
out of search by Vercel).

**By hand.** `npx wrangler login`, then `npm run deploy`.

**Or Cloudflare's Git integration.** Connect the repo in Pages with root directory `website`, build command
`npm run build`, output directory `out`. (Then delete the deploy step from the workflow so it doesn't deploy
twice.)

## How it's built

```
app/                    pages: / (landing), /privacy/, /terms/, 404, sitemap.xml, robots.txt
  layout.tsx            fonts (next/font, self-hosted), metadata, the before-paint theme script
  page.tsx              the landing page (a server component): the static sections, JSON-LD (app + FAQ)
  globals.css           colour tokens (dark default, light under <html data-theme>), focus ring, .sr-only
  landing.css           the landing page's styles, its own tokens, the stage size, below-the-fold rules
components/
  KeelSite.tsx          the client half of the landing page: header + story, driven by the scene
  sections/             SiteHeader and Story (client, draw the scene's values `v`); Features, FeatureGrid,
                        PrivacySection, DownloadSection, FaqSection, WaterSection, SiteFooter (server, no props)
  legal/                the frame and styles of /privacy/ and /terms/
lib/
  site.ts               every outside link (download, GitHub, Sponsors, Buy Me a Coffee) in one place
  theme.ts              Auto / Light / Dark: storage key, read, apply, the inline script
  content/              the text of the FAQ and the features
  scene/                everything that moves: the scroll story, the water and boats, the physics desk
public/_headers         Cloudflare Pages headers: security (CSP, HSTS...), noindex for previews, caching
```

**Server sections, client scene.** `app/page.tsx` is a server component: it renders the static sections
(features, privacy, download, FAQ, water, footer) to HTML at build time and passes them to `<KeelSite below footer>`,
the one client component. The scene re-renders only the header and the story; the static sections ship as HTML
and are never re-rendered. The static sections take no props and read their links from `lib/site.ts`.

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
with *Reduce motion*, and on touch screens for the throwing) the story is a plain scroll animation.

**Theme.** Auto / Light / Dark. The choice is saved in `localStorage` (`keel-theme`) as `system`, `light` or
`dark` ("Auto" is how the button labels `system`: it follows the Mac or phone). A tiny script in `layout.tsx`
(`themeInitScript` from `lib/theme.ts`) puts the resolved `dark` or `light` on `<html data-theme>` before the
first paint, so there is no flash; after hydration the scene takes over (`applyTheme`). The colours are tokens in
`app/globals.css` (shared with the legal pages) and `app/landing.css`.

**Performance.** The story's size is CSS (`--stageH`), so nothing shifts when scripts start. The WebGL
wallpaper starts on the first scroll, pointer or key press (a CSS gradient stands in) and is skipped on software
renderers; the animation loop and the water's CSS waves stop while offscreen; the sections below the story use
`content-visibility: auto`. Fonts are self-hosted.

**Headers.** `public/_headers` sets a strict Content-Security-Policy (everything is first-party), HSTS,
`X-Frame-Options`, and `X-Robots-Tag: noindex` on preview deployments (`<hash>.keel.pages.dev`). If the site
ever loads something from another origin, add it to the CSP there.

**Downloads.** Buttons point at `releases/latest/download/Keel.dmg`. The release workflow uploads each disk
image a second time under that fixed name, so the link always gets the newest version.

**Accessibility and motion.** The story and the water respect *Reduce motion*; the FAQ is native
`<details>`; every link and button has a visible focus ring (one rule in `globals.css`); a skip link jumps past
the long story.
