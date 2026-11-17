// site.ts: the addresses the site links to, in one place.
// The repository is assumed to be github.com/jyash97/keel; change `repo` if it lives elsewhere.
const repo = 'jyash97/keel';

/** "keel.app" and "https://keel.app/" both become "https://keel.app" (a bare domain would break new URL()). */
function withScheme(address: string): string {
  const trimmed = address.trim().replace(/\/+$/, '');
  return /^https?:\/\//.test(trimmed) ? trimmed : `https://${trimmed}`;
}

export const site = {
  name: 'Keel',
  /** The site's own address (for links in previews and the sitemap). Set NEXT_PUBLIC_SITE_URL once a domain is attached. */
  url: withScheme(process.env.NEXT_PUBLIC_SITE_URL || 'https://keel.pages.dev'),
  description:
    'A quiet macOS menu bar app that keeps Claude Code and Codex running: see how much of your limits is left, pause agents before they run out, and know the moment one needs you. It also clears the memory and disk they leave behind. Free and open source.',
  repoUrl: `https://github.com/${repo}`,
  /** The release workflow uploads a copy of each disk image as Keel.dmg, so this always downloads the latest. */
  downloadUrl: `https://github.com/${repo}/releases/latest/download/Keel.dmg`,
  releasesUrl: `https://github.com/${repo}/releases`,
  sponsorUrl: 'https://github.com/sponsors/jyash97',
  coffeeUrl: 'https://buymeacoffee.com/jyash97',
  /** The link-preview image (public/og.png), shared by every page's Open Graph tags. */
  ogImage: {
    url: '/og.png',
    width: 1200,
    height: 630,
    alt: 'Keel, a menu bar app for Macs running AI agents',
  },
} as const;
