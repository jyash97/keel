// features.ts: the main features, as text, one per job (limits, accounts, needs you, memory, walk away, cleanup,
// skills). Features.tsx lays each one out next to its illustration, so adding a feature is one entry here plus one
// illustration in components/sections/FeatureMockups.tsx. Its id also names it in the site's analytics
// (`feature_<id>`, listed in docs/PRIVACY.md).
export type FeatureId = 'limits' | 'accounts' | 'needsYou' | 'memory' | 'awake' | 'cleanup' | 'skills';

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
    body: 'Each account gets one card on the Now tab: its 5-hour and weekly limits, number first, with a tick where Keel pauses your agents. Turn pausing on and, near the line, an agent finishes the step it is on and stops, with the reason in its terminal.',
    specs: [
      {
        term: 'Pause and budget',
        text: '“Pause at 90% · Budget $5 a chat” sits on the card. The budget is per conversation: dollars for Claude Code, tokens for Codex. Both apply to every account.',
      },
      {
        term: 'Resume',
        text: 'A paused account says when it is back, with a Resume button. The pause lifts by itself at the reset, and within 10 minutes if Keel quits.',
      },
      {
        term: 'Daily usage',
        text: '14 bars of the weekly limit used each day, and whether you are on pace: “58% of week used · on pace”, or when you would run out.',
      },
      {
        term: 'Credits',
        text: 'Past a limit, the card says when work goes on with paid credits, and you get one notification. Codex shows the credits left. Claude Code does not report its balance, so Keel shows that you are on usage credits with an estimate: “≈ $4.20 since the 5-hour limit”. Optional: pause agents instead.',
      },
      {
        term: 'Needs',
        text: 'Show limits and status, for Claude Code. The card offers Turn on.',
      },
    ],
    mockupLabel:
      "Keel's Now tab: the Claude Work account card with Pause at 90% on, its 5-hour meter at 90% on the pause tick and the weekly meter at 71%, both amber, a chart of the last 14 days saying 71% of the week used and that at this pace you run out Thursday around 3 pm, and the session Retry payments paused near the limit until 2:30 pm",
  },
  {
    id: 'accounts',
    label: 'Accounts',
    title: 'Work and personal, kept apart.',
    body: 'Each account has its own Claude Code and Codex folders, its own sign-in and its own card of limits on the Now tab. Pick one from the pill in the header and, with one switch on, new terminals use it; terminals already open keep theirs. Keel never switches accounts by itself, also not at a limit.',
    specs: [
      {
        term: 'Switch',
        text: 'From the pill in the header, the menu bar’s right-click menu or Use in Settings. Or open a terminal as any account without switching.',
      },
      {
        term: 'Its own sign-in',
        text: 'Each account signs in once, in its own folder. Keel asks Claude Code who is signed in and shows it: Signed in, Not signed in or Uses an API key. It never reads, copies or moves a sign-in.',
      },
      {
        term: 'One sign-in twice',
        text: 'If two accounts turn out to be signed in to the same Claude account, Keel says so and offers Sign in again in the one that should have its own.',
      },
      {
        term: 'Variables that win',
        text: 'While ANTHROPIC_API_KEY or a similar variable is set, every account uses that one sign-in. Keel names the variable and the file that sets it, never its value, and unsets nothing.',
      },
      {
        term: 'Add an account',
        text: 'Type a name and Keel makes its two folders, readable only by you. It can copy your commands and instructions over; never sign-ins, history or connected tools.',
      },
    ],
    mockupLabel:
      "Keel's panel with the account list open under the Work pill: Work, the current account, and Personal, both signed in to Claude and Codex, each with a button to open a terminal as that account. Under it, the Now tab shows one card of 5-hour and weekly limits for each account",
  },
  {
    id: 'needsYou',
    label: 'Needs you',
    title: 'Know the moment an agent needs you.',
    body: 'Every Claude Code and Codex session sits under its account, with its folder, branch and how full its context is. When one waits for you or asks a question, you get a notification, and Jump takes you to its terminal: the exact tab in Terminal and iTerm2.',
    specs: [
      {
        term: 'Questions',
        text: '“Claude Code in api is asking you a question” arrives at once, with Claude’s own line when it adds one. Codex questions too.',
      },
      {
        term: 'Allow or Deny',
        text: 'Optional: answer a permission prompt from the panel or the notification. Allow only for what Keel can show in full; a long command, or one with hidden characters, is answered in the terminal. Keel never answers for you; with no answer in 2 minutes, the agent asks in its terminal.',
      },
      {
        term: 'Stuck subagents',
        text: 'No progress for 10 minutes (you can pick 5, 20 or 30), or a Bash command running over 12 minutes, and the session reads “may be stuck”, with one notification. On by default. Codex is checked more roughly.',
      },
    ],
    mockupLabel:
      "A macOS notification from Keel: Claude Code in api wants to run npm run db:migrate, with Deny and Allow. Behind it, Keel's Now tab shows the same request, then three sessions: one asking you a question with a Jump button, one that needs you, and one whose subagent may be stuck for 14 minutes",
  },
  {
    id: 'memory',
    label: 'Memory',
    title: 'Agents wait when memory runs out.',
    body: 'When memory runs out, the Mac slows to a crawl or freezes. With this on, Keel holds working agents before their next step and lets them carry on by themselves when memory frees up. Nothing is killed and nothing needs retyping.',
    specs: [
      {
        term: 'Your line',
        text: 'Choose “When very tight” or “As soon as it gets tight”. Resume now lets them go at once.',
      },
      {
        term: 'Freeze',
        text: 'Optional: when memory is very tight, the builds, tests and servers they started freeze too, 90 seconds at a time, and continue where they stopped, even if Keel quits. The agent itself is never frozen.',
      },
      {
        term: 'Left running',
        text: 'Dev servers, language servers and stuck installs whose agent is gone, with port and folder. One confirm lists each process before anything stops.',
      },
      {
        term: 'Leak alerts',
        text: 'A note when an agent grows by 2 GB in about 11 minutes, with the command to resume its conversation.',
      },
    ],
    mockupLabel:
      "Keel's Now tab: agents paused because memory is very tight, two sessions on hold and four commands frozen, with a Resume now button, and 2.1 GB left running by agents",
  },
  {
    id: 'awake',
    label: 'Walk away',
    title: 'No more “went to sleep mid-response”.',
    body: 'Turn on Agent Awake in the panel footer and your Mac stays awake while an agent works. Keel lets go after 10 idle minutes, at your battery floor, when the Mac gets hot, or after 4 hours. Opt in to lid-closed mode and agents keep going with the lid shut.',
    specs: [
      {
        term: 'Lid closed',
        text: 'macOS asks for your password when a lid run starts. Sleep comes back when the run ends; after a crash, at the next restart or with one button in Keel.',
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
    body: 'Agents make a git worktree per task and move on. Keel finds the old ones in your code folders, sizes them, and moves them to the Trash in one step (or deletes them for good, if you choose), after checking again that nothing is open or unsaved in them.',
    specs: [
      {
        term: 'Always in reach',
        text: 'Move to Trash (the default) or Delete for good, and the main button, stay pinned to the bottom while the list scrolls.',
      },
      {
        term: 'Kept safe',
        text: 'Worktrees with unsaved or unpushed work are never ticked for you. Remove one anyway and Keel stashes its changes first and moves it to the Trash.',
      },
      { term: 'Just deps', text: 'Or keep the worktree and only remove its node_modules, which goes to the Trash.' },
    ],
    mockupLabel: "Keel's Cleanup tab: six old worktrees selected, ready to move to the Trash",
  },
  {
    id: 'skills',
    label: 'Skills',
    title: 'One skill, every agent.',
    body: 'Claude Code and Codex each look in their own folders, so a skill made for one is invisible to the other. The Skills tab lists what Claude Code, Codex, Gemini CLI and Cursor can use, one collapsible section per kind, and one switch shares a skill with Claude Code, Codex and every account.',
    specs: [
      {
        term: 'Seven sections',
        text: 'Skills, Connected tools, Commands, Sub-agents, Hooks, Plugins and Instruction files, each with a count. One with a problem opens itself and says Needs a look.',
      },
      {
        term: 'Use everywhere',
        text: 'Adds a link so Claude Code, Codex and every account can use a skill. The original stays where it is.',
      },
      {
        term: 'Security check',
        text: 'A read-only scan of skills, commands, hooks and connected tools for risky patterns. It never runs anything.',
      },
      {
        term: 'Snapshot',
        text: 'Save what is installed as a lockfile, then see what changed or went missing, or compare two Macs.',
      },
    ],
    mockupLabel:
      "Keel's Skills tab: seven collapsible sections with counts, Skills open with three skills and a Use everywhere switch on each",
  },
];
