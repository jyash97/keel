// DownloadSection.tsx: free download, and the two ways to support Keel. Links come from lib/site.ts.
import { CoffeeIcon, HeartIcon } from '@/components/Icons';
import { site } from '@/lib/site';

export function DownloadSection() {
  return (
    <section
      id="download"
      data-analytics-section="download"
      data-analytics-location="download_section"
      style={{ maxWidth: '1200px', margin: '0 auto', padding: '128px 24px 112px', textAlign: 'center' }}
    >
      <p className="eyebrow">Download</p>
      <h2
        style={{
          margin: '0',
          fontSize: '52px',
          lineHeight: '1.02',
          fontWeight: '600',
          letterSpacing: '-0.035em',
        }}
      >
        Free. No trial, no key.
      </h2>
      <p style={{ margin: '16px auto 0', color: 'var(--text2)', fontSize: '18px', maxWidth: '520px' }}>
        Every feature, on every Mac you use. No account, no card, nothing to activate.
      </p>
      <div
        style={{
          margin: '48px auto 0',
          display: 'flex',
          flexWrap: 'wrap',
          gap: '20px',
          justifyContent: 'center',
          alignItems: 'stretch',
        }}
      >
        <div
          style={{
            flex: '1 1 300px',
            maxWidth: '440px',
            minWidth: '0',
            textAlign: 'left',
            background: 'var(--raise)',
            borderRadius: '14px',
            padding: '32px',
            boxShadow: 'var(--shadowLg)',
            display: 'flex',
            flexDirection: 'column',
          }}
        >
          <div
            style={{
              display: 'flex',
              alignItems: 'baseline',
              justifyContent: 'space-between',
              gap: '12px',
            }}
          >
            <h3 style={{ margin: '0', fontWeight: '600', fontSize: '17px' }}>Keel</h3>{' '}
            <span className="num" style={{ fontSize: '13px', color: 'var(--text3)' }}>
              macOS 13 or later · Apple silicon and Intel
            </span>
          </div>
          <div style={{ display: 'flex', alignItems: 'baseline', gap: '10px', marginTop: '18px' }}>
            <span
              className="num"
              style={{ fontSize: '56px', lineHeight: '1', fontWeight: '600', letterSpacing: '-0.035em' }}
            >
              $0
            </span>
            <span style={{ fontSize: '15px', color: 'var(--text3)' }}>for good</span>
          </div>
          <ul className="spec" style={{ margin: '24px 0 0', padding: '0', listStyle: 'none', flex: '1 1 auto' }}>
            <li>Every feature, on all your Macs</li>
            <li>Free updates, with a note when one is out</li>
            <li>No account. Usage stats only if you opt in</li>
            <li>Open source (MIT), built on GitHub</li>
          </ul>
          <a
            className="btn btn-primary"
            href={site.downloadUrl}
            style={{ width: '100%', boxSizing: 'border-box', minHeight: '48px', marginTop: '28px' }}
          >
            Download Keel
          </a>
        </div>
        <div
          style={{
            flex: '1 1 300px',
            maxWidth: '440px',
            minWidth: '0',
            textAlign: 'left',
            borderRadius: '14px',
            padding: '32px',
            boxShadow: 'inset 0 0 0 1px var(--line)',
            display: 'flex',
            flexDirection: 'column',
          }}
        >
          <h3 style={{ margin: '0', fontWeight: '600', fontSize: '17px' }}>Support Keel</h3>
          <p style={{ margin: '14px 0 0', color: 'var(--text2)', fontSize: '16px', flex: '1 1 auto' }}>
            Keel is made by one developer. If it saves you time, you can help keep it going. It changes nothing in the
            app: everyone gets the same Keel.
          </p>
          <div style={{ display: 'flex', flexDirection: 'column', gap: '10px', marginTop: '24px' }}>
            <a
              className="btn btn-ghost"
              href={site.sponsorUrl}
              target="_blank"
              rel="noopener"
              data-analytics="sponsor"
              style={{ minHeight: '48px', gap: '8px' }}
            >
              <HeartIcon size={16} />
              Sponsor on GitHub
            </a>{' '}
            <a
              className="btn btn-ghost"
              href={site.coffeeUrl}
              target="_blank"
              rel="noopener"
              data-analytics="coffee"
              style={{ minHeight: '48px', gap: '8px' }}
            >
              <CoffeeIcon size={16} />
              Buy me a coffee
            </a>
          </div>
        </div>
      </div>
      <p style={{ margin: '22px 0 0', fontSize: '14px', color: 'var(--text3)' }}>
        If macOS can’t verify Keel the first time, open System Settings › Privacy &amp; Security › Open Anyway. On macOS
        13 and 14, right-click Keel and choose Open.
      </p>
    </section>
  );
}
