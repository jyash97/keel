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
            Nothing changes until you see the list.
          </h2>
          <p style={{ margin: '18px 0 0', color: 'var(--text2)', fontSize: '17px' }}>
            Keel reads what it needs to show you, in memory, and writes as little as it can. No account, and no tracking
            unless you say so.
          </p>
          <a className="btn btn-ghost" href="/privacy/" style={{ marginTop: '28px' }} data-analytics="privacy_page">
            Everything Keel can touch
          </a>
        </div>
        <div style={{ flex: '1.2 1 460px', minWidth: '0', display: 'flex', flexWrap: 'wrap', gap: '0 40px' }}>
          <div style={{ flex: '1 1 200px', minWidth: '0' }}>
            <p style={{ margin: '0 0 4px', fontSize: '13px', fontWeight: '600', color: 'var(--text3)' }}>Asks first</p>
            <ul className="spec" style={{ margin: '0', padding: '0', listStyle: 'none' }}>
              <li>Anything stopped or removed shows you the list first, and waits for your confirm</li>
              <li>Never git --force or git branch -D</li>
              <li>
                Hooks are added with a backup of the file first, and turning off “Show limits and status” takes them out
                again
              </li>
            </ul>
          </div>
          <div style={{ flex: '1 1 200px', minWidth: '0' }}>
            <p style={{ margin: '0 0 4px', fontSize: '13px', fontWeight: '600', color: 'var(--text3)' }}>Reads</p>
            <ul className="spec" style={{ margin: '0', padding: '0', listStyle: 'none' }}>
              <li>Process names, memory and folders, in memory only</li>
              <li>Usage numbers from Claude Code’s status line, and the end of Codex’s session log, in memory</li>
              <li>Which email each account uses, saved only as a hash</li>
            </ul>
          </div>
          <div style={{ flex: '1 1 200px', minWidth: '0' }}>
            <p style={{ margin: '0 0 4px', fontSize: '13px', fontWeight: '600', color: 'var(--text3)' }}>
              Keeps, and never sends
            </p>
            <ul className="spec" style={{ margin: '0', padding: '0', listStyle: 'none' }}>
              <li>The daily usage file holds numbers only: dates and percents, on your Mac</li>
              <li>Never keeps or sends your prompts, code or transcripts, and never reads tokens or the Keychain</li>
              <li>Usage stats are opt-in, and off until you say yes</li>
            </ul>
          </div>
        </div>
      </div>
    </section>
  );
}
