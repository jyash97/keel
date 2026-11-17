// PrivacySection.tsx: what Keel reads, and what it never does.
export function PrivacySection() {
  return (
    <>
      {/* Privacy */}
      <section id="privacy" style={{ borderTop: '1px solid var(--line)', background: 'var(--bg2)' }}>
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
            <p className="eyebrow">Privacy</p>
            <h2
              style={{
                margin: '0',
                fontSize: '42px',
                lineHeight: '1.06',
                fontWeight: '600',
                letterSpacing: '-0.03em',
              }}
            >
              No account. No tracking unless you say so.
            </h2>
            <p style={{ margin: '18px 0 0', color: 'var(--text2)', fontSize: '17px' }}>
              Keel reads what it needs to show you, in memory, and writes as little as it can. Anything that changes
              your Mac shows you the list first.
            </p>
            <a className="btn btn-ghost" href="/privacy/" style={{ marginTop: '28px' }}>
              Everything Keel can touch
            </a>
          </div>
          <div style={{ flex: '1.2 1 460px', minWidth: '0', display: 'flex', flexWrap: 'wrap', gap: '0 40px' }}>
            <div style={{ flex: '1 1 220px', minWidth: '0' }}>
              <p style={{ margin: '0 0 4px', fontSize: '13px', fontWeight: '600', color: 'var(--text3)' }}>Reads</p>
              <ul className="spec" style={{ margin: '0', padding: '0', listStyle: 'none' }}>
                <li>Process names, memory and folders, in memory only</li>
                <li>Usage numbers from Claude Code and Codex</li>
                <li>Which email each account uses, saved only as a hash</li>
              </ul>
            </div>
            <div style={{ flex: '1 1 220px', minWidth: '0' }}>
              <p style={{ margin: '0 0 4px', fontSize: '13px', fontWeight: '600', color: 'var(--text3)' }}>Never</p>
              <ul className="spec" style={{ margin: '0', padding: '0', listStyle: 'none' }}>
                <li>Keeps or sends your prompts, code or transcripts</li>
                <li>Tokens, passwords or the Keychain</li>
                <li>Usage stats, unless you turn them on</li>
              </ul>
            </div>
          </div>
        </div>
      </section>
    </>
  );
}
