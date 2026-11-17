// features.ts: the main features, as text, one per job (limits, needs you, memory, walk away, cleanup, skills). Features.tsx lays each one out next to its illustration, so
// adding a feature is one entry here plus one illustration in components/sections/FeatureMockups.tsx.
export type FeatureId = 'limits' | 'needsYou' | 'memory' | 'awake' | 'cleanup' | 'skills';

export interface Feature {
  id: FeatureId;
  /** Short name, shown after the number: '01 / 06 · Limits'. */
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
    id: 'limits',
    label: 'Limits',
    title: 'Stop at 90%, not at 100%.',
    body: 'Each account on the Now tab shows how much of its limits is left, number first, with a small tick where Keel pauses your agents. Set the line and a budget per conversation right there. Near the line, an agent finishes the step it is on and stops, with the reason in its own terminal.',
    specs: [
      {
        term: 'Pause and budget',
        text: '“Pause at 90% · Budget $5 a chat” sits on the card: a percent for the 5-hour and weekly limits, and a budget per conversation (dollars for Claude Code, tokens for Codex). They apply to every account.',
      },
      {
        term: 'Resume',
        text: 'A paused account says so, with Resume and when it is back. A conversation over its budget shows the same on its own row. A pause lifts on its own at the reset, and within 10 minutes if Keel is not running.',
      },
      {
        term: 'Daily usage',
        text: 'Fourteen bars: how much of the weekly limit you used each day. It says “58% of week used · on pace”, or when you would run out at this pace.',
      },
      {
        term: 'Needs',
        text: 'Claude Code needs Show limits and status turned on; Keel offers a Turn on button right on the card.',
      },
    ],
    mockupLabel:
      "Keel's Now tab: the Claude Work account card with 5-hour and weekly meters, a pause tick at 90%, Pause at 90% and Budget $5 a chat, and a chart of the last 14 days of weekly limit used, saying 71% of the week used and that at this pace you run out Thursday around 3 pm",
  },
  {
    id: 'needsYou',
    label: 'Needs you',
    title: 'Know the moment an agent needs you.',
    body: 'Every Claude Code and Codex session sits under its account with its title, folder, branch and how full its context is. When one waits for approval or asks you a question, you get a notification, and Jump takes you to that terminal. In Terminal and iTerm2 it opens the exact tab.',
    specs: [
      {
        term: 'Questions',
        text: '“Claude Code in api is asking you a question” arrives at once, with Claude’s own line when it adds one. Codex questions too.',
      },
      {
        term: 'Allow or Deny',
        text: 'Optional: answer a permission prompt from Keel or its notification. Keel never answers for you; with no answer, the agent asks in its terminal.',
      },
      {
        term: 'Stuck subagents',
        text: 'A subagent that makes no progress for 10 minutes, or whose command runs past Claude’s own time limit, gets a note and a “may be stuck” line on its session. You choose the wait.',
      },
      {
        term: 'Finished',
        text: 'Optional: a note when an agent finishes its turn. Off until you turn it on.',
      },
    ],
    mockupLabel:
      "Keel's Now tab: a permission request with Allow and Deny buttons, and two sessions, one asking a question with a Jump button",
  },
  {
    id: 'memory',
    label: 'Memory',
    title: 'Agents wait when memory runs out.',
    body: 'Run out of memory and the Mac freezes, or restarts on its own. With this on, Keel holds your working agents before their next step and lets them carry on by themselves when memory frees up. Nothing is killed and nothing needs retyping.',
    specs: [
      {
        term: 'Your line',
        text: 'Pause at Very tight, or already at Getting tight. Resume now lets them go at once.',
      },
      {
        term: 'Freeze',
        text: 'Optional: at Very tight, the builds, tests and servers they started freeze too, and continue where they were. A freeze lasts 90 seconds at a time, and everything continues even if Keel quits or crashes.',
      },
      {
        term: 'Left running',
        text: 'Dev servers whose agent is gone or that have sat quiet for hours, and installs that got stuck, each with its port and folder. One confirm lists each process before it stops.',
      },
      {
        term: 'Leak alerts',
        text: 'A note when an agent’s memory grows by 2 GB within about 11 minutes, with the command to pick the conversation up again.',
      },
    ],
    mockupLabel:
      "Keel's Now tab: agents paused because memory is very tight, two sessions on hold and four commands frozen, with a Resume now button, and 2.1 GB left running by agents",
  },
  {
    id: 'awake',
    label: 'Walk away',
    title: 'No more “went to sleep mid-response”.',
    body: 'Turn on Agent Awake in the panel footer and your Mac stays awake while an agent works. Keel lets go 10 minutes after the work is done, when the Mac gets hot, or at 25% battery. Opt in to lid-closed mode and the agents keep going with the lid shut.',
    specs: [
      {
        term: 'Lid closed',
        text: 'The footer reads “Lid can close · starts when an agent works” while it waits. macOS asks for your password each time a lid run starts, and normal sleep always comes back, even after a crash.',
      },
      {
        term: 'Lid check',
        text: 'Open the lid and Keel says whether the Mac stayed awake and the agents kept working, or why it slept.',
      },
      { term: 'After a wake', text: 'If the Mac slept anyway, Keel tells you which session it interrupted.' },
    ],
    mockupLabel:
      'Keel on the Now tab after a lid-closed run: a Lid check that passed, and Agent Awake with the lid closed until 2:30 am',
  },
  {
    id: 'cleanup',
    label: 'Cleanup',
    title: 'Clear the worktrees agents forgot.',
    body: 'Agents make a git worktree per task and move on. Keel finds the old ones across your code folders, sizes them, and removes them in one step, after checking each is still untouched.',
    specs: [
      {
        term: 'Always in reach',
        text: 'Delete for good or Move to Trash, and the main button, sit in a bar pinned to the bottom, so they never scroll out of view behind a long list.',
      },
      {
        term: 'Safe',
        text: 'Uncommitted or unpushed work is kept safe and never pre-selected. Remove one anyway and Keel keeps its commits on a keel-rescue branch and its changes in a stash.',
      },
      { term: 'Just deps', text: 'Or keep the worktree and only remove its node_modules, which goes to the Trash.' },
    ],
    mockupLabel: "Keel's Cleanup tab: six old worktrees selected, ready to delete",
  },
  {
    id: 'skills',
    label: 'Skills',
    title: 'One skill, every agent.',
    body: 'Claude Code and Codex each look in their own folders, so a skill made for one is invisible to the other. Keel lists everything your agents can use in one place, one collapsible section per kind, and one switch makes a skill work everywhere.',
    specs: [
      {
        term: 'Sections',
        text: 'Skills, Connected tools, Commands, Sub-agents, Hooks, Plugins and Instruction files, each with a count. A section with a problem says Needs a look.',
      },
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
    mockupLabel:
      "Keel's Skills tab: seven collapsible sections with counts, Skills open with three skills and a Use everywhere switch on each",
  },
];
