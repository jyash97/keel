// features.ts: the main features, as text. Features.tsx lays each one out next to its illustration, so
// adding a feature is one entry here plus one illustration in components/sections/FeatureMockups.tsx.
export type FeatureId = 'memory' | 'memoryPause' | 'sessions' | 'limits' | 'cleanup' | 'skills' | 'awake';

export interface Feature {
  id: FeatureId;
  /** Short name, shown after the number: '01 / 07 · Memory'. */
  label: string;
  title: string;
  body: string;
  /** The small list under the text: a bold term and one sentence. */
  specs: { term: string; text: string }[];
  /** What a screen reader hears for the illustration. */
  mockupLabel: string;
}

export const features: Feature[] = [
  {
    id: 'memory',
    label: 'Memory',
    title: 'See what your agents left running.',
    body: 'Every process is grouped by the agent or app that started it. Dev servers show their port and folder, which session started them, and how long they have been quiet.',
    specs: [
      {
        term: 'Stop',
        text: 'One confirm that lists each process. A polite stop first, force quit only if you ask.',
      },
      {
        term: 'Protected',
        text: 'Nothing a live agent uses is offered as a leftover. System processes, terminal multiplexers, supervisors, Docker, databases and the Codex helper while it is in use are kept safe too.',
      },
      {
        term: 'Left running',
        text: 'Servers whose agent is gone, or that have sat quiet for hours, and installs that got stuck.',
      },
    ],
    mockupLabel: "Keel's Memory tab: the Codex helper with three quiet dev servers it started",
  },
  {
    id: 'memoryPause',
    label: 'Memory pause · new',
    title: 'Agents wait when memory runs out.',
    body: 'Run out of memory and the Mac freezes, or restarts on its own. With this on, Keel holds your working agents before their next step and lets them carry on by themselves when memory frees up. Nothing is killed and nothing needs retyping.',
    specs: [
      {
        term: 'Your line',
        text: 'Pause at Very tight, or already at Getting tight. Resume now lets them go at once.',
      },
      {
        term: 'Freeze',
        text: 'Optional: at Very tight, the builds, tests and servers they started freeze too, and continue where they were.',
      },
      {
        term: 'Never stuck',
        text: 'A freeze lasts 90 seconds at a time and a hold 30 minutes at most. Everything continues even if Keel quits or crashes.',
      },
      {
        term: 'Needs',
        text: 'Claude Code and Codex, once Show limits and status is on. In Codex, trust the check once with /hooks.',
      },
    ],
    mockupLabel:
      "Keel's Now tab: agents paused because memory is very tight, two sessions on hold and four commands frozen, with a Resume now button",
  },
  {
    id: 'sessions',
    label: 'Now',
    title: 'Know which agent needs you.',
    body: 'Every Claude Code and Codex session with its title, folder, branch and how full its context is. When one waits for approval you get a notification, and it takes you to that terminal. In Terminal and iTerm2 it opens the exact tab.',
    specs: [
      { term: 'Usage limits', text: 'Five-hour and weekly usage for each account, with reset times.' },
      { term: 'Early resets', text: 'When limits are reset ahead of schedule, Keel tells you.' },
      {
        term: 'Accounts',
        text: 'Switch from the pill in the header or with a right-click, and open a terminal as any account. New terminals follow the one you pick.',
      },
      {
        term: 'Add one',
        text: 'A new account gets its own folders. Keel copies your commands and instructions over, never sign-ins.',
      },
      {
        term: 'Editors',
        text: 'VS Code and Cursor offer a restart so they pick up the change, and Dock apps can follow too.',
      },
    ],
    mockupLabel: "Keel's Now tab with usage limits and two agent sessions, one waiting for approval",
  },
  {
    id: 'limits',
    label: 'Pause near a limit',
    title: 'Stop at 90%, not at 100%.',
    body: 'Set a line and Keel holds your agents to it. When the five-hour or weekly limit gets close, or one conversation runs past its budget, the agent finishes the step it is on and stops, with the reason in its own terminal. Claude Code needs Show limits and status turned on.',
    specs: [
      {
        term: 'Triggers',
        text: 'Five-hour and weekly limits at a percent you pick, and a budget per conversation: dollars for Claude Code, tokens for Codex.',
      },
      { term: 'Resume', text: 'One click lifts the pause. Send the agent a message and it carries on.' },
      {
        term: 'Never stuck',
        text: 'A pause lifts on its own when the window resets, and within 10 minutes if Keel is not running.',
      },
    ],
    mockupLabel:
      "Keel's Now tab: Claude Code paused near its five-hour limit at 91% and a Codex conversation paused at its token budget, each with a Resume button",
  },
  {
    id: 'cleanup',
    label: 'Cleanup',
    title: 'Clear the worktrees agents forgot.',
    body: 'Agents make a git worktree per task and move on. Keel finds the old ones across your code folders, sizes them, and deletes them in one step, after checking each is still untouched.',
    specs: [
      { term: 'Safe', text: 'Uncommitted or unpushed work is protected and never pre-selected.' },
      {
        term: 'Delete',
        text: 'Old worktrees are deleted for good and the list updates at once. Prefer the Trash? It is a setting.',
      },
      { term: 'Just deps', text: 'Or keep the worktree and only remove its node_modules.' },
    ],
    mockupLabel: "Keel's Cleanup tab: six old worktrees selected, ready to delete",
  },
  {
    id: 'skills',
    label: 'Skills',
    title: 'One skill, every agent.',
    body: 'Claude Code and Codex each look in their own folders, so a skill made for one is invisible to the other. Keel lists them all in one place, and one switch makes a skill work everywhere.',
    specs: [
      {
        term: 'Use everywhere',
        text: 'Adds a link so every agent and every account can use a skill. The original stays where it is.',
      },
      {
        term: 'Security check',
        text: 'A read-only scan of skills, commands, hooks and connected tools for risky patterns. It never runs anything.',
      },
      {
        term: 'Snapshot',
        text: 'Save what is installed as names and hashes, then see what changed or went missing, or compare two Macs.',
      },
    ],
    mockupLabel: "Keel's Skills tab: three skills with where each works, one of them used everywhere",
  },
  {
    id: 'awake',
    label: 'Agent Awake',
    title: 'No more “went to sleep mid-response”.',
    body: 'Turn on the switch in the panel footer and your Mac stays awake while an agent works. Keel lets go 10 minutes after the work is done, when the Mac gets hot, or at 25% battery, and the switch turns itself off after 4 hours.',
    specs: [
      {
        term: 'Lid closed',
        text: 'Opt in to keep agents running with the lid shut. macOS asks for your password each time a lid run starts, and normal sleep always comes back, even after a crash.',
      },
      { term: 'After a wake', text: 'If the Mac slept anyway, Keel tells you which session it interrupted.' },
    ],
    mockupLabel: 'Agent Awake on, with lid-closed mode keeping the Mac awake until 02:30',
  },
];
