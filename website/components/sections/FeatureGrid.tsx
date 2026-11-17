// FeatureGrid.tsx: everything else Keel does, grouped under the jobs the page is built around. The feature blocks
// above cover the headline of each; "Set up once" holds skills, settings and the rest. Add an item to a group and it appears.

type Item = { term: string; text: string };

const groups: { name: string; items: Item[] }[] = [
  {
    name: 'Limits',
    items: [
      {
        term: 'Daily usage chart',
        text: 'Fourteen bars of how much of each account’s weekly limit you used each day, today outlined, with a dashed even-pace line. Kept as numbers only, on your Mac.',
      },
      {
        term: 'Pause level and budget',
        text: '“Pause at 90% · Budget $5 a chat” on every account card, with a menu for each. They apply to all accounts; different levels for 5-hour and week are in Settings.',
      },
      {
        term: 'Menu bar',
        text: 'Your usage limits or memory, at a glance. Grey while all is well; amber or red with a mark when it is not, and the words on hover.',
      },
      {
        term: 'Accounts',
        text: 'Switch from the pill in the header or with a right-click, and open a terminal as any account. New terminals follow the one you pick.',
      },
      { term: 'Early resets', text: 'When limits are reset ahead of schedule, Keel tells you.' },
    ],
  },
  {
    name: 'Needs you',
    items: [
      {
        term: 'Questions notify',
        text: '“Claude Code in api is asking you a question”, at once, one banner per question. A Codex question reads the same.',
      },
      {
        term: 'Allow or deny',
        text: 'Optional: when an agent asks to run a command or edit a file, answer from Keel or its notification. Keel never answers for you; without an answer, the agent asks in its terminal.',
      },
      {
        term: 'Finished and quiet',
        text: 'A note when things have sat quiet and could free 200 MB or more, on by default and at most every 6 hours. A note when an agent finishes its turn is optional.',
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
        term: 'Keeps working when memory is very tight',
        text: 'Keel puts its own optional work (its disk use, Docker, the Cleanup refresh) behind the memory alert and the agent hold, so those still come first.',
      },
      {
        term: 'Memory alerts',
        text: 'A notification when memory gets tight, with how much the things agents left running use and a button to review them. Choose Off, when very tight or when it gets tight.',
      },
      {
        term: 'Protected',
        text: 'Nothing a live agent uses is offered as a leftover. System processes, terminal multiplexers, supervisors, Docker, databases and the Codex helper while it is in use are kept safe too.',
      },
      {
        term: 'Who uses memory',
        text: 'A bar that breaks memory down by agent and app, so you see who is using it.',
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
    name: 'Walk away',
    items: [
      {
        term: 'Lid can close',
        text: 'With lid-closed mode on, the footer says “Lid can close · starts when an agent works” while it waits, and the run starts when an agent does. “Longest run” is its own cap.',
      },
      {
        term: 'Lid check',
        text: 'When you open the lid after a lid-closed run, Keel tells you whether the Mac stayed awake and the agents kept working, or why it slept.',
      },
      {
        term: 'Lid-closed safety',
        text: 'A small startup file brings normal sleep back even if Keel crashes during a lid run.',
      },
    ],
  },
  {
    name: 'Cleanup',
    items: [
      {
        term: 'Kept safe',
        text: 'Worktrees with unsaved work sit in a closed “Kept safe” row, each with why, and Show in Finder and Open in Terminal.',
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
        term: 'Skills sections',
        text: 'The Skills tab is one collapsible section per kind, each with a count; long lists show 8 rows with Show all, and security findings sit on the row they are about.',
      },
      {
        term: 'Instruction files',
        text: 'CLAUDE.md, AGENTS.md and GEMINI.md sit side by side and drift apart. Keel shows which agent reads which, and whether they match.',
      },
      {
        term: 'Two versions',
        text: 'When two skills share a name but differ, Keel says so and lets you choose which one to use everywhere. Nothing is overwritten.',
      },
      {
        term: 'Add an account',
        text: 'A new account gets its own folders. Keel copies your commands and instructions over, never sign-ins.',
      },
      {
        term: 'Editors',
        text: 'VS Code and Cursor offer a restart so they pick up the change, and Dock apps can follow too.',
      },
      {
        term: 'Simpler Settings',
        text: 'Five short sections (Accounts, Alerts and prompts, Pause agents, Mac, Appearance) and a closed Advanced for everything else.',
      },
      {
        term: 'Keyboard',
        text: '⌘, opens Settings, ⌘1 to ⌘4 switch tabs, Esc steps back, and VoiceOver reads every switch, choice and card.',
      },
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
        Everything in Keel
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
