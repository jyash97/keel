// DownloadSection.tsx: the download, in one block. On the left the app (its icon, what it needs, Download for
// Mac and the release notes); on the right three facts and a quiet invitation to star Keel on GitHub. Under it,
// the one thing macOS may ask the first time (Keel is not notarized). Links come from lib/site.ts; the layout is
// `.dl-*` in app/landing.css. The version and size are not known when the site is built (the button always gets
// the newest release), so the block says "Latest release" and links to its notes instead of naming a number.
import { DownloadIcon, GitHubIcon } from '@/components/Icons';
import { site } from '@/lib/site';

/** Keel's app icon (Resources/AppIcon.iconset), drawn at any size: graphite sky, night sea, the boat on the line. */
function AppIcon({ size }: { size: number }) {
  return (
    <svg aria-hidden="true" width={size} height={size} viewBox="0 0 64 64" className="dl-icon">
      <defs>
        <linearGradient id="dl-sky" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#2a2d33" />
          <stop offset="1" stopColor="#24272c" />
        </linearGradient>
        <linearGradient id="dl-sea" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#143659" />
          <stop offset="1" stopColor="#091829" />
        </linearGradient>
        <clipPath id="dl-squircle">
          <rect width="64" height="64" rx="14.4" />
        </clipPath>
      </defs>
      <g clipPath="url(#dl-squircle)">
        <rect width="64" height="27.2" fill="url(#dl-sky)" />
        <rect y="27.2" width="64" height="36.8" fill="url(#dl-sea)" />
        <g transform="translate(5.75 4.29) scale(0.8076)">
          <path d="M5 22.5 H60 Q57.6 29.6 51 32.8 Q46.6 34.6 40 34.6 H17.5 Q10.4 34 7.6 28.6 Z" fill="#edeef0" />
          <path d="M31.5 34.2 H40 L35 47.6 H29.6 Z" fill="#d2d6dc" />
          <path
            d="M23.5 49.6 Q23.5 47 26.6 47 H37.8 Q41.6 47 42.2 49.4 Q41.6 52.2 37.8 52.2 H26.6 Q23.5 52.2 23.5 49.6 Z"
            fill="#d2d6dc"
          />
          <path d="M11.6 32.6 H15.4 L14.4 40.2 Q13.4 41.4 12.4 40.2 Z" fill="#d2d6dc" />
        </g>
        <rect y="26.95" width="64" height="0.5" fill="rgba(142, 193, 255, 0.6)" />
      </g>
    </svg>
  );
}

/** A 24-unit line icon for a fact, drawn in the current text colour. */
function FactIcon({ d }: { d: string }) {
  return (
    <svg
      aria-hidden="true"
      width="18"
      height="18"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.75"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      <path d={d} />
    </svg>
  );
}

const facts: { icon: string; text: string }[] = [
  { icon: 'M8.5 7 3.5 12l5 5M15.5 7l5 5-5 5', text: 'Free and open source (GPL v3)' },
  {
    icon: 'M12 11.5a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7ZM5 20c.6-3.4 3.3-5.5 7-5.5s6.4 2.1 7 5.5M4 4l16 16',
    text: 'No account',
  },
  { icon: 'M19.5 12a7.5 7.5 0 1 1-2.2-5.3M19.5 4v4h-4', text: 'Checks for updates once a day' },
];

export function DownloadSection() {
  return (
    <section id="download" data-analytics-section="download" data-analytics-location="download_section" className="dl">
      <h2 className="dl-h">Download Keel</h2>
      <p className="dl-sub">Open the disk image and drag Keel to Applications.</p>

      <div className="dl-block">
        <div className="dl-app">
          <div className="dl-id">
            <AppIcon size={64} />
            <div className="dl-id-text">
              <div className="dl-name">
                <h3>Keel</h3>
                <span className="dl-rel">Latest release</span>
              </div>
              <p className="dl-req">
                <span>macOS 13 or later</span>
                <span className="dl-sep"> · </span>
                <span>Apple silicon and Intel</span>
              </p>
            </div>
          </div>
          <div className="dl-actions">
            <a className="btn btn-primary dl-get" href={site.downloadUrl}>
              <DownloadIcon size={16} />
              Download for Mac
            </a>
            <a className="dl-notes" href={site.latestReleaseUrl} target="_blank" rel="noopener">
              Release notes
            </a>
          </div>
        </div>

        <div className="dl-side">
          <ul className="dl-facts">
            {facts.map((fact) => (
              <li key={fact.text}>
                <FactIcon d={fact.icon} />
                {fact.text}
              </li>
            ))}
          </ul>
          <div className="dl-star">
            <a
              className="btn btn-ghost dl-star-btn"
              href={site.repoUrl}
              target="_blank"
              rel="noopener"
              data-analytics="github_star"
            >
              <GitHubIcon size={15} />
              Star on GitHub
            </a>
            <span>A star helps other people find Keel.</span>
          </div>
        </div>
      </div>

      <p className="dl-note">
        <b>First open</b>
        <span>
          If macOS can’t verify Keel, open <span className="dl-path">System Settings</span> ›{' '}
          <span className="dl-path">Privacy &amp; Security</span> › <span className="dl-path">Open Anyway</span>.
        </span>
      </p>
    </section>
  );
}
