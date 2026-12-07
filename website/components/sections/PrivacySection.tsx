// PrivacySection.tsx: "Safe by design": what Keel asks first, what it reads, and what it never does.
export function PrivacySection() {
  return (
    <section
      id="privacy"
      data-analytics-section="privacy"
      data-analytics-location="privacy_section"
      style={{ borderTop: '1px solid var(--line)', background: 'var(--bg2)' }}
    >
      <div
        style={{
          maxWidth: '1200px',
          margin: '0 auto',
          padding: '104px 24px',
          display: 'flex',
          flexWrap: 'wrap',
          gap: '48px 72px',
        }}
      >
        <div style={{ flex: '1 1 340px', minWidth: '0' }}>
          <p className="eyebrow">Safe by design</p>
          <h2
            style={{
              margin: '0',
              fontSize: '42px',
              lineHeight: '1.06',
              fontWeight: '600',
              letterSpacing: '-0.03em',
            }}
          >
            Nothing changes until you say yes.
          </h2>
          <p style={{ margin: '18px 0 0', color: 'var(--text2)', fontSize: '17px' }}>
            Keel runs on your Mac, with no account. Anonymous usage stats stay off unless you turn them on.
          </p>
          <a className="btn btn-ghost" href="/privacy/" style={{ marginTop: '28px' }} data-analytics="privacy_page">
            See what Keel reads and writes
          </a>
        </div>
        <div style={{ flex: '1.2 1 460px', minWidth: '0', display: 'flex', flexWrap: 'wrap', gap: '0 40px' }}>
          <div style={{ flex: '1 1 200px', minWidth: '0' }}>
            <p style={{ margin: '0 0 4px', fontSize: '13px', fontWeight: '600', color: 'var(--text3)' }}>Asks first</p>
            <ul className="spec" style={{ margin: '0', padding: '0', listStyle: 'none' }}>
              <li>Shows you the list before it stops or removes anything</li>
              <li>Backs up a file before it changes it</li>
            </ul>
          </div>
          <div style={{ flex: '1 1 200px', minWidth: '0' }}>
            <p style={{ margin: '0 0 4px', fontSize: '13px', fontWeight: '600', color: 'var(--text3)' }}>Reads</p>
            <ul className="spec" style={{ margin: '0', padding: '0', listStyle: 'none' }}>
              <li>Process names, memory use and folders</li>
              <li>Usage numbers from Claude Code and Codex (for Codex, the end of its session log, in memory)</li>
            </ul>
          </div>
          <div style={{ flex: '1 1 200px', minWidth: '0' }}>
            <p style={{ margin: '0 0 4px', fontSize: '13px', fontWeight: '600', color: 'var(--text3)' }}>Never</p>
            <ul className="spec" style={{ margin: '0', padding: '0', listStyle: 'none' }}>
              <li>Uses AI or spends your tokens: it asks no model anything</li>
              <li>Keeps or sends your prompts, code or chats</li>
              <li>Reads your sign-in tokens or the Keychain</li>
            </ul>
          </div>
        </div>
      </div>
    </section>
  );
}
