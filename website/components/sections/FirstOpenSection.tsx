// FirstOpenSection.tsx: "Open Keel the first time", right after Download. Four small pictures: drag Keel to
// Applications, then the one-time way past macOS's warning (Keel is not notarized by Apple yet, so the first time it
// opens macOS says it can't verify it; the macOS 15 steps, 13 and 14 in a line under them). A line says Keel offers
// to move itself if it was opened from the disk image or Downloads. Then a short note that the code is open: read
// it, send fixes as pull requests, and report a security problem privately first (SECURITY.md) so it is not public
// before the fix.
//
// The pictures reuse the "Also in Keel" parts (`.ak-art`, `.ak-card`, `.ak-pill`, `.ak-mb`, in app/features.css)
// and are decoration (aria-hidden): each step's title and line carry the meaning. The section's own layout is
// `.fo-*` in app/landing.css. When Keel is notarized, this section and the FAQ's "cannot-verify" answer go.
import { GitHubIcon } from '@/components/Icons';
import { KeelLogo } from '@/components/KeelLogo';
import { site } from '@/lib/site';
import type { ReactNode } from 'react';
import { Dot } from './FeaturePanel';

const Line = ({ w }: { w: number }) => <i className="ak-ln" style={{ width: `${w}px` }} />;

/** The disk image's window: Keel, an arrow, and the Applications folder to drag it to. */
function DragArt() {
  return (
    <div className="ak-card ak-pad fo-dmg">
      <span className="fo-dmg-item">
        <span className="ak-appicon">
          <KeelLogo size={14} />
        </span>
        <span className="ak-t3">Keel</span>
      </span>
      <svg className="fo-dmg-arrow" width="30" height="10" viewBox="0 0 30 10">
        <path
          d="M1 5h26M23 1.5 27 5l-4 3.5"
          fill="none"
          stroke="currentColor"
          strokeWidth="1.5"
          strokeLinecap="round"
          strokeLinejoin="round"
        />
      </svg>
      <span className="fo-dmg-item">
        <span className="fo-dmg-folder">
          <svg width="22" height="18" viewBox="0 0 12 11">
            <path
              d="M1 2.4c0-.5.4-.9.9-.9h2.6l1.2 1.3h4.4c.5 0 .9.4.9.9v5.4c0 .5-.4.9-.9.9H1.9c-.5 0-.9-.4-.9-.9z"
              fill="none"
              stroke="currentColor"
              strokeWidth="0.9"
              strokeLinejoin="round"
            />
          </svg>
        </span>
        <span className="ak-t3">Applications</span>
      </span>
    </div>
  );
}

/** macOS 15's dialog the first time: "Keel" Not Opened, could not be verified, and one button, Done. */
function BlockedArt() {
  return (
    <div className="ak-card ak-pad fo-dialog">
      <span className="ak-appicon ak-appicon-sm">
        <KeelLogo size={12} />
      </span>
      <div className="ak-b">“Keel” Not Opened</div>
      <div className="fo-lines">
        <Line w={128} />
        <Line w={92} />
      </div>
      <span className="ak-pill ak-pill-sm ak-primary fo-done">Done</span>
    </div>
  );
}

/** System Settings › Privacy & Security, scrolled to the line about Keel, with Open Anyway. */
function SettingsArt() {
  return (
    <div className="ak-card ak-pad">
      <div className="ak-b">Privacy &amp; Security</div>
      <div className="fo-lines">
        <span className="ak-t3">“Keel” was blocked.</span>
      </div>
      <div className="ak-row ak-btns">
        <span className="ak-pill ak-pill-sm ak-primary">Open Anyway</span>
      </div>
    </div>
  );
}

/** Keel in the menu bar: opened, and macOS won't ask again. */
function OpenedArt() {
  return (
    <>
      <div className="ak-mb">
        <span className="ak-mb-menus">
          <Line w={22} />
          <Line w={16} />
          <Line w={18} />
        </span>
        <span className="ak-mb-keel m-dl">
          <Dot color="var(--a-good)" />
          31%
        </span>
      </div>
      <div className="ak-drop">
        <span className="ak-meter">
          <i className="ak-meter-fill" style={{ width: '31%' }} />
        </span>
        <span className="ak-meter">
          <i className="ak-meter-fill" style={{ width: '12%' }} />
        </span>
      </div>
    </>
  );
}

const steps: { term: string; text: ReactNode; art: ReactNode }[] = [
  {
    term: 'Drag Keel to Applications',
    text: 'Open the disk image and drag Keel onto the Applications folder.',
    art: <DragArt />,
  },
  {
    term: 'Open it from there',
    text: 'macOS stops it and says it can’t verify Keel. Click Done.',
    art: <BlockedArt />,
  },
  {
    term: 'Click Open Anyway',
    text: (
      <>
        In <span className="dl-path">System Settings</span> › <span className="dl-path">Privacy &amp; Security</span>,
        scroll down and click Open Anyway, then confirm.
      </>
    ),
    art: <SettingsArt />,
  },
  { term: 'That’s it', text: 'Keel opens in your menu bar. macOS won’t ask again.', art: <OpenedArt /> },
];

export function FirstOpenSection() {
  return (
    <section id="first-open" data-analytics-section="first_open" className="fo">
      <h2 className="fo-h">Open Keel the first time</h2>
      <p className="fo-sub">
        Keel isn’t notarized by Apple yet, so the first time you open it, macOS can’t check who made it and asks you
        first. It doesn’t mean anything is wrong. You do this once.
      </p>
      <ol className="fo-steps">
        {steps.map((step, index) => (
          <li key={step.term} className="fo-step">
            <div className="ak-art" aria-hidden="true">
              {step.art}
            </div>
            <h3 className="ak-term">
              <span className="fo-num">{index + 1}</span>
              {step.term}
            </h3>
            <p className="ak-text">{step.text}</p>
          </li>
        ))}
      </ol>
      <p className="fo-older">On macOS 13 or 14: right-click Keel in Applications and choose Open.</p>
      <p className="fo-older fo-older-next">
        Opened Keel from the disk image or Downloads? It offers to move itself to Applications, so it keeps working
        after you eject the disk image and can open at login.
      </p>

      <div className="fo-oss">
        <div>
          <h3 className="fo-oss-h">Open source, so you can check</h3>
          <p className="fo-oss-text">
            Every line Keel runs is on GitHub. Found a bug or a weak spot? Send the fix as a pull request. For a
            security problem, report it privately first, so it isn’t public before it’s fixed.
          </p>
        </div>
        <div className="fo-oss-links">
          <a className="btn btn-ghost" href={site.repoUrl} target="_blank" rel="noopener" data-analytics="source_code">
            <GitHubIcon size={15} />
            Read the code
          </a>
          <a
            className="fo-link"
            href={`${site.repoUrl}/pulls`}
            target="_blank"
            rel="noopener"
            data-analytics="send_fix"
          >
            Send a fix
          </a>
          <a
            className="fo-link"
            href={`${site.repoUrl}/security/advisories/new`}
            target="_blank"
            rel="noopener"
            data-analytics="report_security"
          >
            Report a security problem
          </a>
        </div>
      </div>
    </section>
  );
}
