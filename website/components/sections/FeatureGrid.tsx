// FeatureGrid.tsx: everything else Keel does, grouped under the jobs the page is built around. The feature blocks
// above cover the headline of each, so nothing here repeats them; "Set up once" holds skills, settings and the rest.
// Add an item to a group and it appears.

type Item = { term: string; text: string };

const groups: { name: string; items: Item[] }[] = [
  {
    name: 'Limits',
    items: [
      {
        term: 'Menu bar',
        text: 'Your limits or memory at a glance. Grey while all is well; amber or red with a mark when not, and the words on hover.',
      },
      {
        term: 'Fast sessions',
        text: 'The session eating most of your 5-hour limit says so on its row: “Using your 5-hour limit fast · 18% in 15 min”. One notification if, at that pace, the limit runs out within the hour.',
      },
      {
        term: 'Separate levels',
        text: 'Pause the 5-hour and weekly limits at different levels, in Settings › Pause agents.',
      },
      { term: 'Early resets', text: 'When limits are reset ahead of schedule, Keel tells you.' },
    ],
  },
  {
    name: 'Accounts',
    items: [
      {
        term: 'Colour dots',
        text: 'With two or more accounts, each session on the Now tab carries a dot in its account’s colour.',
      },
      {
        term: 'Found on this Mac',
        text: 'Claude setups in other folders are listed, ready to add and name. Nothing is moved.',
      },
      {
        term: 'Apps from the Dock',
        text: 'Optional: VS Code, Cursor and other apps you open after a switch use the selected account too. Apps already open keep theirs until restarted.',
      },
    ],
  },
  {
    name: 'Needs you',
    items: [
      {
        term: 'Notification check',
        text: 'Settings › Alerts and prompts says whether macOS allows Keel’s notifications, with a button to send a test.',
      },
      {
        term: 'Finished and quiet',
        text: 'An optional note when an agent finishes its turn. A note when things sit quiet and could free 200 MB or more, at most every 6 hours.',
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
        term: 'Memory alerts',
        text: 'A notification when memory gets tight, with what agents left running and a button to review it. Choose Off, When very tight or When it gets tight.',
      },
      {
        term: 'Protected',
        text: 'Nothing a live agent uses is offered as a leftover. System processes, terminal multiplexers, supervisors, Docker, databases and the Codex helper while in use are kept safe too.',
      },
      {
        term: 'Who uses memory',
        text: 'A bar that breaks memory down by agent and app.',
      },
      {
        term: 'Quiet for a while',
        text: 'Sessions and servers still open but idle for a while, each with how long and a stop button.',
      },
      {
        term: 'Quit apps',
        text: 'Quits an app the way ⌘Q does, checks it is really gone, and offers Force quit only if it stays open.',
      },
      {
        term: 'Docker',
        text: 'Containers and what they use in Docker Desktop, OrbStack and Colima. Stop one with a confirm; Keel never starts the engine.',
      },
    ],
  },
  {
    name: 'Walk away',
    items: [
      {
        term: 'Clamshell hint',
        text: 'On power with an external display, the footer says the lid can close, no password needed.',
      },
      {
        term: 'Lid-closed safety',
        text: 'A watchdog brings sleep back when the run ends, and a small startup file does it after a crash or power loss.',
      },
    ],
  },
  {
    name: 'Cleanup',
    items: [
      {
        term: 'Kept safe',
        text: 'Worktrees with unsaved work sit in a closed “Kept safe” row, each with why, plus Show in Finder and Open in Terminal.',
      },
      {
        term: 'Blocked folders',
        text: 'If macOS won’t let Keel read a folder such as Desktop, a card says so, with Ask again, Open System Settings or Remove folder.',
      },
      {
        term: 'Git’s loose ends',
        text: 'Clears git’s entries for worktree folders that are already gone.',
      },
    ],
  },
  {
    name: 'Set up once',
    items: [
      {
        term: 'Instruction files',
        text: 'CLAUDE.md, AGENTS.md and GEMINI.md drift apart. Keel shows which agent reads which, and whether they match.',
      },
      {
        term: 'Two versions',
        text: 'When two skills share a name but differ, Keel says so and lets you choose which one to use everywhere.',
      },
      {
        term: 'Settings',
        text: 'Five short sections (Accounts, Alerts and prompts, Pause agents, Mac, Appearance) and a closed Advanced for the rest.',
      },
      {
        term: 'Keyboard',
        text: '⌘, opens Settings, ⌘1 to ⌘4 switch tabs, Esc steps back, and VoiceOver reads every switch, choice and card.',
      },
      {
        term: 'Light and dark',
        text: 'Follows your Mac, or pick one in Settings › Appearance.',
      },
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
        Everything in Keel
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
