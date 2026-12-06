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
  /** The site's own address (for links in previews and the sitemap). NEXT_PUBLIC_SITE_URL overrides it. */
  url: withScheme(process.env.NEXT_PUBLIC_SITE_URL || 'https://keel.jyash97.com'),
  /** The maker's own site, linked from the footer's "Made by Yash". */
  authorUrl: 'https://jyash97.com',
  description:
    'Free Mac menu bar app for Claude Code and Codex. See your usage limit coming, know when an agent waits for you, and clear what agents leave behind.',
  repoUrl: `https://github.com/${repo}`,
  /** The release workflow uploads a copy of each disk image as Keel.dmg, so this always downloads the latest. */
  downloadUrl: `https://github.com/${repo}/releases/latest/download/Keel.dmg`,
  releasesUrl: `https://github.com/${repo}/releases`,
  /** The newest release's page: its notes, version and files (the Download section's "Release notes"). */
  latestReleaseUrl: `https://github.com/${repo}/releases/latest`,
  /** The link-preview image (public/og.png), shared by every page's Open Graph tags. */
  ogImage: {
    url: '/og.png',
    width: 1200,
    height: 630,
    alt: 'Keel, a free Mac menu bar app for Claude Code and Codex',
  },
} as const;
