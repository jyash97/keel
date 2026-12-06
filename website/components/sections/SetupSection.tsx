// SetupSection.tsx: the first launch in three screens, shown just before the download. Static, no script.
const steps: { title: string; text: string }[] = [
  {
    title: 'Pick what you want',
    text: 'Tick what helps, like “Don’t run out of usage” or “Free up disk space”.',
  },
  {
    title: 'See every change first',
    text: 'Keel lists each change. Nothing happens until you press Turn on.',
  },
  {
    title: 'You’re set',
    text: 'Each goal says it is on. Change anything later in Settings.',
  },
];

export function SetupSection() {
  return (
    <section
      id="setup"
      data-analytics-section="setup"
      style={{ maxWidth: '1200px', margin: '0 auto', padding: '104px 24px 0' }}
    >
      <p className="eyebrow">First run</p>
      <h2
        style={{
          margin: '0',
          fontSize: '42px',
          lineHeight: '1.06',
          fontWeight: '600',
          letterSpacing: '-0.03em',
          maxWidth: '640px',
        }}
      >
        Set up in three screens.
      </h2>
      <ol
        style={{
          margin: '40px 0 0',
          padding: '0',
          listStyle: 'none',
          display: 'flex',
          flexWrap: 'wrap',
          gap: '0 56px',
        }}
      >
        {steps.map((step, i) => (
          <li
            key={step.title}
            style={{ flex: '1 1 260px', minWidth: '0', padding: '20px 0', borderTop: '1px solid var(--line)' }}
          >
            <span className="num" style={{ fontSize: '13px', color: 'var(--text3)' }}>
              {`0${i + 1}`}
            </span>
            <h3 style={{ margin: '6px 0 8px', fontSize: '20px', fontWeight: '600', letterSpacing: '-0.015em' }}>
              {step.title}
            </h3>
            <p style={{ margin: '0', color: 'var(--text2)' }}>{step.text}</p>
          </li>
        ))}
      </ol>
    </section>
  );
}
