// FeatureGrid.tsx: the smaller features, grouped by the tab they belong to. Add one to a group and it appears.

type Item = { term: string; text: string };

const groups: { name: string; items: Item[] }[] = [
  {
    name: 'Now',
    items: [
      {
        term: 'Allow or deny',
        text: 'Optional: when an agent asks to run a command or edit a file, answer from Keel or its notification. Keel never answers for you; without an answer, the agent asks in its terminal.',
      },
      {
        term: 'Finished and quiet',
        text: 'A note when things have sat quiet and could free 200 MB or more, on by default and at most every 6 hours. A note when an agent finishes its turn is optional.',
      },
      {
        term: 'Menu bar',
        text: 'Your usage limits or memory, at a glance. Grey while all is well; amber or red with a mark when it is not, and the words on hover.',
      },
      {
        term: 'Stop a whole session',
        text: 'Stops an agent and everything it started, after a confirm. To carry on, run claude --continue or codex resume in the same folder.',
      },
    ],
  },
  {
    name: 'Memory',
    items: [
      {
        term: 'Who uses memory',
        text: 'A bar that breaks memory down by agent and app, so you see who is using it.',
      },
      {
        term: 'Memory alerts',
        text: 'A notification when memory gets tight, with how much the things agents left running use and a button to review them. Choose Off, very tight or getting tight in Settings.',
      },
      {
        term: 'Leak alerts',
        text: "A note when an agent's memory grows by 2 GB within about 11 minutes, with the command to pick the conversation up again.",
      },
      {
        term: 'Quiet for a while',
        text: 'Sessions and servers that are still open but have done nothing for a while, each with how long and a stop button.',
      },
      {
        term: 'Quit apps',
        text: 'Quits an app the way ⌘Q does, checks it is really gone, and offers Force quit only if it stays open.',
      },
      {
        term: 'Docker',
        text: 'Containers and what they use in Docker Desktop, OrbStack and Colima. Stop a container with a confirm; Keel never wakes the engine.',
      },
      {
        term: 'Codex helper',
        text: 'The background helper Codex keeps is shown with everything it started, and offered as a cleanup only when nothing uses it.',
      },
    ],
  },
  {
    name: 'Cleanup',
    items: [
      {
        term: 'Rescue branches',
        text: 'Tick a worktree with unsaved work and Keel keeps its commits on a keel-rescue branch and its changes in a stash before removing it.',
      },
      {
        term: 'Git’s loose ends',
        text: 'Clears git’s entries for worktree folders that are already gone.',
      },
    ],
  },
  {
    name: 'Skills',
    items: [
      {
        term: 'Instruction files',
        text: 'CLAUDE.md, AGENTS.md and GEMINI.md sit side by side and drift apart. Keel shows which agent reads which, and whether they match.',
      },
      {
        term: 'Two versions',
        text: 'When two skills share a name but differ, Keel says so and lets you choose which one to use everywhere. Nothing is overwritten.',
      },
    ],
  },
  {
    name: 'Mac',
    items: [
      {
        term: 'Lid check',
        text: 'When you open the lid after a lid-closed run, Keel tells you whether the Mac stayed awake and the agents kept working, or why it slept.',
      },
      {
        term: 'Lid-closed safety',
        text: 'A small startup file brings normal sleep back even if Keel crashes during a lid run.',
      },
      { term: 'Keyboard', text: '⌘, opens Settings, ⌘1 to ⌘4 switch tabs, and Esc steps back.' },
      {
        term: 'Light and dark',
        text: 'Follows your Mac, or pick one. Apart from the short introduction, nothing animates.',
      },
    ],
  },
];

export function FeatureGrid() {
  return (
    <section id="feature-grid" style={{ maxWidth: '1200px', margin: '0 auto', padding: '40px 24px 104px' }}>
      {/* The small label is the section's heading (an h2 with the label's look). */}
      <h2 style={{ margin: '0 0 8px', fontSize: '28px', fontWeight: '600', letterSpacing: '-0.025em' }}>
        Also in Keel
      </h2>
      {groups.map((group) => (
        <div key={group.name} style={{ marginTop: '32px' }}>
          <h3 className="eyebrow" style={{ fontWeight: '400', margin: '0 0 8px' }}>
            {group.name}
          </h3>
          <dl style={{ margin: '0', display: 'flex', flexWrap: 'wrap', columnGap: '56px' }}>
            {group.items.map((item) => (
              <div
                key={item.term}
                style={{
                  flex: '1 1 420px',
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
