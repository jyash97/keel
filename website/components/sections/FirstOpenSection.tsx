// FirstOpenSection.tsx: "If macOS warns you", right after Download. Keel is not notarized by Apple yet, so the
// first time it opens macOS says it can't verify it. Three small pictures show the one-time way through (the
// macOS 15 steps; 13 and 14 in a line under them), then a short note that the code is open: read it, send fixes
// as pull requests, and report a security problem privately first (SECURITY.md) so it is not public before the fix.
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

/** macOS 15's dialog the first time: the app could not be verified; Done or Move to Trash. */
function BlockedArt() {
  return (
    <div className="ak-card ak-pad">
      <div className="ak-row">
        <span className="ak-appicon ak-appicon-sm">
          <KeelLogo size={12} />
        </span>
        <span className="ak-b ak-grow">“Keel” Not Opened</span>
      </div>
      <div className="fo-lines">
        <Line w={128} />
        <Line w={92} />
      </div>
      <div className="ak-row ak-btns">
        <span className="ak-pill ak-pill-sm">Move to Trash</span>
        <span className="ak-pill ak-pill-sm ak-primary">Done</span>
      </div>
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
  { term: 'Open Keel once', text: 'macOS stops it and says it can’t verify Keel. Click Done.', art: <BlockedArt /> },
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
      <h2 className="fo-h">If macOS warns you</h2>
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
