// analytics.ts: the website's anonymous visit and click counts, sent to PostHog without posthog-js (about 50 KB):
// this is the whole client. docs/PRIVACY.md (section "Website") lists every event and property; keep it, the
// privacy page (app/privacy) and lib/content/analytics-events.ts in step with this file.
//
// - Off unless NEXT_PUBLIC_POSTHOG_KEY is a project key (phc_...), the page is on the site's own address
//   (lib/site.ts, so never on localhost or a preview), and the browser sends neither Do Not Track nor Global
//   Privacy Control. Off means no listeners and no network at all. NEXT_PUBLIC_ANALYTICS_DEBUG=1 logs each event to
//   the console instead of sending it, on any address (Do Not Track and GPC still turn it off).
// - Cookieless and anonymous: one random id per tab session in sessionStorage (in memory if that is blocked), no
//   cookies, no localStorage, no person profiles ($process_person_profile: false), no GeoIP lookup.
// - Clicks are read from attributes, by one listener on `document`, so components stay server components:
//   data-analytics="<name>" on a button or link sends cta_clicked; a link to a .dmg sends download_clicked; any
//   other link to another site sends outbound_clicked. The nearest data-analytics-location="<place>" says where.
//   data-analytics-section="<name>" sends section_viewed once it is 40% in view (or fills 40% of the screen) for
//   half a second; data-analytics-faq="<id>" on a <details> sends faq_opened; data-analytics-progress on the
//   scroll story sends story_progress.
// - Events wait in a small queue and go out in one request (sendBeacon, or fetch with keepalive) after 2 seconds,
//   right away after a click, and when the tab is hidden or closed, so clicks that leave the page are not lost.
import { site } from './site';

type Props = Record<string, string | number | boolean>;
// No timestamp: PostHog uses the time an event arrives, at most 2 seconds after it happened.
type Captured = { event: string; properties: Props };

const KEY = process.env.NEXT_PUBLIC_POSTHOG_KEY || '';
const HOST = (process.env.NEXT_PUBLIC_POSTHOG_HOST || 'https://us.i.posthog.com').replace(/\/+$/, '');
const DEBUG = process.env.NEXT_PUBLIC_ANALYTICS_DEBUG === '1';

/** 0: off (the default, and always on the server), 1: send, 2: log to the console (debug). */
let mode = 0;
let started = false;
let id = '';
let landing: Props = {};
let queue: Captured[] = [];
let timer = 0;
// This page view: its address, when it opened, what was already sent, the section observer.
let path = '';
let url = '';
let opened = 0;
let sent: Record<string, boolean> = {};
let watcher: IntersectionObserver | null = null;
let scrollTimer = 0;
let jumpedAt = 0;

/** A random UUIDv7 (time-ordered, which PostHog wants for session ids). Says nothing but when the tab opened. */
function uuid(): string {
  const t = Date.now().toString(16).padStart(12, '0');
  const r = Array.from(crypto.getRandomValues(new Uint8Array(9)), (x: number) => (x + 256).toString(16).slice(1));
  const h = r.join('');
  return `${t.slice(0, 8)}-${t.slice(8)}-7${h.slice(0, 3)}-8${h.slice(3, 6)}-${h.slice(6)}`;
}

/** The utm_* campaign tags of this address, and nothing else from its query string. */
function utm(): Record<string, string> {
  const tags: Record<string, string> = {};
  new URLSearchParams(location.search).forEach((v: string, k: string) => {
    if (/^utm_(source|medium|campaign|content|term)$/.test(k)) tags[k] = v.slice(0, 100);
  });
  return tags;
}

export function track(event: string, props?: Props): void {
  if (!mode) return;
  const w = innerWidth;
  const properties: Props = {
    ...landing,
    distinct_id: id,
    $session_id: id,
    $process_person_profile: false,
    $geoip_disable: true,
    $lib: 'keel-site',
    $current_url: url,
    $host: location.host,
    $pathname: path,
    $screen_width: screen.width,
    viewport: w < 640 ? 'phone' : w < 1024 ? 'tablet' : 'desktop',
    color_scheme: document.documentElement.dataset.theme === 'light' ? 'light' : 'dark',
    ...props,
  };
  if (mode > 1) console.log('[analytics]', event, properties);
  else {
    queue.push({ event, properties });
    if (queue.length > 9) flush();
    else if (!timer) timer = window.setTimeout(flush, 2000);
  }
}

/** Sends what is queued, in one request that survives the page closing. */
function flush(): void {
  window.clearTimeout(timer);
  timer = 0;
  if (!queue.length) return;
  const body = JSON.stringify({ api_key: KEY, batch: queue });
  const to = `${HOST}/batch/`;
  queue = [];
  // A string body goes as text/plain: no CORS preflight, which a beacon could not do. PostHog reads it as JSON.
  try {
    if (navigator.sendBeacon(to, body)) return;
  } catch {
    /* no sendBeacon: fall back to fetch */
  }
  // (A cross-origin fetch sends no cookies by default.)
  fetch(to, { method: 'POST', body, keepalive: true }).catch(() => {});
}

/** Sends `event` with { percent } for each of 25/50/75/100 that `fraction` has reached, once per page view. */
function marks(event: string, fraction: number): void {
  [25, 50, 75, 100].forEach((percent: number) => {
    if (fraction > percent / 100 - 0.01 && !sent[event + percent]) {
      sent[event + percent] = true;
      track(event, { percent });
    }
  });
}

function onScroll(): void {
  if (scrollTimer) return;
  scrollTimer = window.setTimeout(() => {
    scrollTimer = 0;
    const vh = innerHeight;
    marks('scroll_depth', (scrollY + vh) / document.documentElement.scrollHeight);
    // The story only counts while it fills most of the screen, and not while a link scrolls past it.
    const story = document.querySelector('[data-analytics-progress]');
    if (!story || Date.now() - jumpedAt < 1500) return;
    const r = story.getBoundingClientRect();
    if (r.height > vh && r.bottom > vh / 2) marks('story_progress', -r.top / (r.height - vh));
  }, 200);
}

function onClick(ev: MouseEvent): void {
  const el = ev.target instanceof Element ? ev.target.closest('a[href],[data-analytics]') : null;
  if (!el) return;
  const where = el.closest('[data-analytics-location]');
  const place = (where && where.getAttribute('data-analytics-location')) || 'page';
  const cta = el.getAttribute('data-analytics');
  const link = el instanceof HTMLAnchorElement ? new URL(el.href) : null;
  if (link && link.hash && link.pathname === location.pathname) jumpedAt = Date.now();
  const file = link && /\.dmg$/i.test(link.pathname) ? link.pathname.split('/').pop() || '' : '';
  const domain = link && /^https?:$/.test(link.protocol) && link.host !== location.host ? link.hostname : '';
  if (file) track('download_clicked', { location: place, file });
  else if (cta) track('cta_clicked', domain ? { cta, location: place, domain } : { cta, location: place });
  else if (domain) track('outbound_clicked', { domain, location: place });
  else return;
  flush();
}

function onToggle(ev: Event): void {
  const el = ev.target;
  const question = el instanceof HTMLDetailsElement && el.open ? el.getAttribute('data-analytics-faq') : null;
  if (question) track('faq_opened', { question });
}

/** Sends how long this page was open (in ranges), once, when it is left. */
function leave(): void {
  if (!opened) return;
  const s = (Date.now() - opened) / 1000;
  opened = 0;
  track('time_on_page', {
    bucket: s < 10 ? '<10s' : s < 30 ? '10-30s' : s < 120 ? '30-120s' : s < 300 ? '2-5m' : '>5m',
  });
}

function start(): void {
  started = true;
  const nav = navigator as Navigator & { doNotTrack?: string | null; globalPrivacyControl?: boolean };
  if (nav.doNotTrack === '1' || nav.globalPrivacyControl === true) return;
  if (DEBUG) mode = 2;
  else if (/^phc_\w+$/.test(KEY) && location.host === new URL(site.url).host) mode = 1;
  if (!mode) return;
  try {
    id = sessionStorage.getItem('keel-visit') || '';
    if (!id) sessionStorage.setItem('keel-visit', (id = uuid()));
  } catch {
    id = id || uuid();
  }
  // Where the visit came from: the referring site's origin only, and the campaign tags of the first page.
  let from = '';
  try {
    from = new URL(document.referrer).origin;
  } catch {
    /* no referrer */
  }
  landing = {
    ...utm(),
    $referrer: from || '$direct',
    $referring_domain: from ? new URL(from).hostname : '$direct',
  };
  document.addEventListener('click', onClick, true);
  document.addEventListener('toggle', onToggle, true);
  addEventListener('scroll', onScroll, { passive: true });
  addEventListener('pagehide', () => {
    leave();
    flush();
  });
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'hidden') flush();
  });
}

/** Call after every render of a new page (app/layout.tsx does, through components/Analytics.tsx). */
export function pageview(): void {
  if (typeof window === 'undefined') return;
  if (!started) start();
  if (!mode || location.pathname === path) return;
  leave();
  path = location.pathname;
  const tags = new URLSearchParams(utm()).toString();
  url = location.origin + path + (tags ? `?${tags}` : '');
  opened = Date.now();
  sent = {};
  track('$pageview');
  if (watcher) watcher.disconnect();
  const timers: Record<string, number> = {};
  const seen = (e: IntersectionObserverEntry): void => {
    const section = e.target.getAttribute('data-analytics-section') || '';
    window.clearTimeout(timers[section]);
    if (e.intersectionRatio >= 0.4 || e.intersectionRect.height >= 0.4 * innerHeight)
      timers[section] = window.setTimeout(() => {
        if (sent[section] || !watcher) return;
        sent[section] = true;
        watcher.unobserve(e.target);
        track('section_viewed', { section });
      }, 500);
  };
  watcher = new IntersectionObserver((entries: IntersectionObserverEntry[]) => entries.forEach(seen), {
    threshold: [0, 0.1, 0.2, 0.3, 0.4],
  });
  document.querySelectorAll('[data-analytics-section]').forEach((el: Element) => watcher?.observe(el));
}
