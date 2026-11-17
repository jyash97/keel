// The terms of use page (from the design's Terms.dc.html).
import type { Metadata } from 'next';
import { LegalPage } from '@/components/legal/LegalPage';
import { site } from '@/lib/site';

export const metadata: Metadata = {
  title: 'Terms of use',
  description: 'The terms for using Keel, a free macOS app.',
  alternates: { canonical: '/terms/' },
  openGraph: {
    type: 'website',
    url: '/terms/',
    siteName: 'Keel',
    title: 'Terms of use · Keel',
    description: 'The terms for using Keel, a free macOS app.',
    images: [site.ogImage],
  },
};

export default function TermsPage() {
  return (
    <LegalPage>
      <main style={{ maxWidth: '980px', margin: '0 auto', padding: '96px 24px 120px' }}>
        <p style={{ margin: '0 0 12px', fontSize: '13px', fontWeight: '500', color: 'var(--text3)' }}>Terms of use</p>
        <h1
          style={{
            margin: '0',
            maxWidth: '720px',
            fontSize: '52px',
            lineHeight: '1.04',
            fontWeight: '600',
            letterSpacing: '-0.035em',
          }}
        >
          The short version: it's free, use it well.
        </h1>
        <p style={{ margin: '22px 0 64px', maxWidth: '640px', fontSize: '18px', color: 'var(--text2)' }}>
          Last updated 8 November 2026. These terms apply when you download or use Keel.
        </p>
        <section className="row">
          <h2>Who we are</h2>
          <div>
            <p>Keel is made by [YOUR LEGAL NAME], an individual developer in India ("we").</p>
          </div>
        </section>
        <section className="row">
          <h2>Free to use</h2>
          <div>
            <p>
              Keel is free, for personal and work use, on as many Macs as you like. There is no trial, no license key
              and no paid version.
            </p>
            <p style={{ marginTop: '10px' }}>
              Keel's source code is open under the MIT license, which lets you use, copy and change it. Please download
              Keel from this website or its GitHub releases, and don't pass off a changed copy as Keel.
            </p>
          </div>
        </section>
        <section className="row">
          <h2>Supporting Keel</h2>
          <div>
            <p>
              You can support Keel through GitHub Sponsors or Buy Me a Coffee. Support is a gift: it doesn't buy
              features, priority or a contract, and those services' own terms apply to the payment.
            </p>
          </div>
        </section>
        <section className="row">
          <h2>Updates</h2>
          <div>
            <p>
              When a new version is out, Keel can show a short note (you can turn the check off in Settings). You
              install updates yourself by downloading the new version. We don't promise any particular future feature or
              update.
            </p>
          </div>
        </section>
        <section className="row">
          <h2>Installing</h2>
          <div>
            <p>
              If macOS says it can't verify Keel the first time you open it, confirm in System Settings › Privacy &amp;
              Security › Open Anyway (on macOS 13 and 14, right-click Keel and choose Open). You only do this once per
              Mac.
            </p>
          </div>
        </section>
        <section className="row">
          <h2>What Keel changes on your Mac</h2>
          <div>
            <p>
              Keel can stop processes and Docker containers, quit apps, freeze commands, delete old worktree folders or
              move folders to the Trash, change agent settings files, add links for skills, and keep your Mac awake.
              Pausing and freezing agents happen on their own once you turn that option on. Every other action asks
              first, with a card that lists what will happen. You are responsible for what you confirm and for the
              options you turn on. See <a href="/privacy/">Everything Keel can touch</a> for the full list.
            </p>
          </div>
        </section>
        <section className="row">
          <h2>No warranty</h2>
          <div>
            <p>
              Keel is provided “as is”, without any warranty that it fits your needs, is free of bugs, or works with
              every version of macOS, Claude Code or Codex. Keep backups of work that matters.
            </p>
          </div>
        </section>
        <section className="row">
          <h2>Our liability</h2>
          <div>
            <p>
              To the extent the law allows, we are not liable for any loss from using Keel, including lost work, lost
              data or lost profits. Nothing here limits rights you have under law that cannot be limited.
            </p>
          </div>
        </section>
        <section className="row" style={{ borderBottom: '1px solid var(--line)' }}>
          <h2>Changes and law</h2>
          <div>
            <p>
              We may update these terms; the version on this page applies from the date shown above. These terms are
              governed by the laws of India, and the courts of Indore, Madhya Pradesh have jurisdiction, unless your
              local law says otherwise.
            </p>
          </div>
        </section>
        <p style={{ margin: '40px 0 0', fontSize: '14px', color: 'var(--text3)' }}>
          See also: <a href="/privacy/">Privacy</a>
        </p>
      </main>
    </LegalPage>
  );
}
