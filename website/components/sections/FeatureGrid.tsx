// FeatureGrid.tsx: "Also in Keel": a short list of what else Keel does, one plain line each. The feature blocks
// above cover the main jobs, so nothing here repeats them. Add an item and it appears.

type Item = { term: string; text: string };

const items: Item[] = [
  { term: 'Skills', text: 'Instructions agents can follow. Share one with Claude Code, Codex and every account.' },
  { term: 'Menu bar', text: 'Your limits at a glance, without opening anything.' },
  { term: 'Fast sessions', text: 'Warns you when, at this pace, your 5-hour limit runs out within the hour.' },
  { term: 'Stop a session', text: 'Stops an agent and everything it started, after you confirm.' },
  { term: 'Who uses memory', text: 'One bar, split by agent and app.' },
  { term: 'Docker', text: 'Shows containers in Docker Desktop, OrbStack and Colima.' },
  { term: 'Notification check', text: 'Tells you if macOS blocks Keel’s notifications.' },
  { term: 'Keyboard', text: 'Works with the keyboard and VoiceOver.' },
];

export function FeatureGrid() {
  return (
    <section
      id="feature-grid"
      data-analytics-section="more_features"
      style={{ maxWidth: '1200px', margin: '0 auto', padding: '40px 24px 104px' }}
    >
      {/* The small label is the section's heading (an h2 with the label's look). */}
      <h2 style={{ margin: '0 0 8px', fontSize: '28px', fontWeight: '600', letterSpacing: '-0.025em' }}>
        Also in Keel
      </h2>
      {/* A grid, not a wrapping flex row, so the last item keeps its column's width. */}
      <dl
        style={{
          margin: '32px 0 0',
          display: 'grid',
          gridTemplateColumns: 'repeat(auto-fill, minmax(min(420px, 100%), 1fr))',
          columnGap: '56px',
        }}
      >
        {items.map((item) => (
          <div
            key={item.term}
            style={{
              minWidth: '0',
              display: 'flex',
              flexWrap: 'wrap',
              gap: '4px 16px',
              padding: '20px 0',
              borderTop: '1px solid var(--line)',
            }}
          >
            <dt style={{ flex: '0 0 140px', fontWeight: '600' }}>{item.term}</dt>
            <dd style={{ flex: '1 1 240px', margin: '0', color: 'var(--text2)' }}>{item.text}</dd>
          </div>
        ))}
      </dl>
    </section>
  );
}
