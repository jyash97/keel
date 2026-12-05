// FeatureGrid.tsx: everything else Keel does, grouped under the jobs the page is built around. The feature blocks
// above cover the headline of each, so nothing here repeats them; "Set up once" holds skills, settings and the rest.
// Add an item to a group and it appears.

type Item = { term: string; text: string };

const groups: { name: string; items: Item[] }[] = [
  {
    name: 'Usage limits',
    items: [
      { term: 'Menu bar', text: 'Your limits at a glance. Amber or red only when it matters.' },
      { term: 'Fast sessions', text: 'Warns you when one session will use up your 5-hour limit within the hour.' },
      { term: 'Early resets', text: 'Tells you when limits reset early.' },
    ],
  },
  {
    name: 'Accounts',
    items: [
      { term: 'Colour dots', text: 'Each session shows the colour of its account.' },
      { term: 'Apps from the Dock', text: 'Optional: VS Code and Cursor use the selected account too.' },
    ],
  },
  {
    name: 'Needs you',
    items: [
      { term: 'Notification check', text: 'Tells you if macOS blocks Keel’s notifications, with a test button.' },
      { term: 'Stop a session', text: 'Stops an agent and everything it started, after you confirm.' },
    ],
  },
  {
    name: 'Memory',
    items: [
      { term: 'Kept safe', text: 'Never offers to stop anything a working agent uses.' },
      { term: 'Who uses memory', text: 'One bar, split by agent and app.' },
      { term: 'Docker', text: 'Containers in Docker Desktop, OrbStack and Colima.' },
    ],
  },
  {
    name: 'Stay awake',
    items: [{ term: 'Lid hint', text: 'With power and an external display, tells you the lid can close.' }],
  },
  {
    name: 'Cleanup',
    items: [{ term: 'Blocked folders', text: 'Tells you when macOS blocks a folder, and how to fix it.' }],
  },
  {
    name: 'Set up once',
    items: [
      { term: 'Instruction files', text: 'Shows whether CLAUDE.md, AGENTS.md and GEMINI.md match.' },
      { term: 'Keyboard', text: 'Works with the keyboard and VoiceOver.' },
      { term: 'Light and dark', text: 'Follows your Mac.' },
    ],
  },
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
      {groups.map((group) => (
        <div key={group.name} style={{ marginTop: '32px' }}>
          <h3 className="eyebrow" style={{ margin: '0 0 8px' }}>
            {group.name}
          </h3>
          {/* A grid, not a wrapping flex row, so the last item of an odd group keeps its column's width. */}
          <dl
            style={{
              margin: '0',
              display: 'grid',
              gridTemplateColumns: 'repeat(auto-fill, minmax(min(420px, 100%), 1fr))',
              columnGap: '56px',
            }}
          >
            {group.items.map((item) => (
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
        </div>
      ))}
    </section>
  );
}
