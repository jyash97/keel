// features.ts: the main features, as text, one per job (limits, accounts, needs you, memory, walk away, cleanup,
// skills). Features.tsx lays each one out next to its illustration, so adding a feature is one entry here plus one
// illustration in components/sections/FeatureMockups.tsx. Its id also names it in the site's analytics
// (`feature_<id>`, listed in docs/PRIVACY.md).
export type FeatureId = 'limits' | 'accounts' | 'needsYou' | 'memory' | 'awake' | 'cleanup' | 'skills';

export interface Feature {
  id: FeatureId;
  /** Short name, shown after the number: '01 / 07 · Usage limits'. */
  label: string;
  title: string;
  body: string;
  /** The small list under the text: a bold term and a few words (at most four items). */
  specs: { term: string; text: string }[];
  /** What a screen reader hears for the illustration. */
  mockupLabel: string;
}

export const features: Feature[] = [
  {
    id: 'limits',
    label: 'Usage limits',
    title: 'Never hit a usage limit by surprise.',
    body: 'See how much of your 5-hour and weekly limits is left, for each account. Turn on pausing and Keel stops agents at the level you pick, like 90%, before they run out.',
    specs: [
      { term: 'Resume', text: 'One click, or by itself when the limit resets.' },
      { term: 'Budget', text: 'Cap what one conversation can use.' },
      { term: 'Daily chart', text: 'Your last 14 days, and if you are on pace.' },
      { term: 'Credits', text: 'Tells you when paid credits start.' },
    ],
    mockupLabel:
      "Keel's Now tab: the Claude Work account card with Pause at 90% on, its 5-hour meter at 90% on the pause tick and the weekly meter at 71%, both amber, a chart of the last 14 days saying 71% of the week used and that at this pace you run out Thursday around 3 pm, and the session Retry payments paused near the limit until 2:30 pm",
  },
  {
    id: 'accounts',
    label: 'Accounts',
    title: 'Keep work and personal accounts apart.',
    body: 'Each account keeps its own sign-in, and you see each one’s limits. Pick an account, and new terminals use it.',
    specs: [
      { term: 'Switch', text: 'From the header or the menu bar.' },
      { term: 'Sign-in check', text: 'Shows who each account is signed in as.' },
      { term: 'Your choice', text: 'Keel never switches by itself, even at a limit.' },
    ],
    mockupLabel:
      "Keel's panel with the account list open under the Work pill: Work, the current account, and Personal, both signed in to Claude and Codex, each with a button to open a terminal as that account. Under it, the Now tab shows one card of 5-hour and weekly limits for each account",
  },
  {
    id: 'needsYou',
    label: 'Needs you',
    title: 'Know the moment an agent needs you.',
    body: 'When an agent asks a question or waits for your permission, you get a notification. Jump takes you straight to its terminal.',
    specs: [
      { term: 'Allow or deny', text: 'Optional: answer from the notification.' },
      { term: 'You decide', text: 'Keel never allows anything by itself.' },
      { term: 'Stuck helpers', text: 'Flags a helper agent that may be stuck.' },
    ],
    mockupLabel:
      "A macOS notification from Keel: Claude Code in api wants to run npm run db:migrate, with Deny and Allow. Behind it, Keel's Now tab shows the same request, then three sessions: one asking you a question with a Jump button, one that needs you, and one whose subagent may be stuck for 14 minutes",
  },
  {
    id: 'memory',
    label: 'Memory',
    title: 'Free up memory without losing work.',
    body: 'Keel finds the servers and tools agents left running, and stops them when you confirm. When memory gets very tight, it can pause agents until it frees up.',
    specs: [
      { term: 'No lost work', text: 'Paused agents carry on by themselves.' },
      { term: 'Asks first', text: 'Lists each process before it stops one.' },
      { term: 'Leak alerts', text: 'A note when an agent grows fast.' },
    ],
    mockupLabel:
      "Keel's Now tab: agents paused because memory is very tight, two sessions on hold and four commands frozen, with a Resume now button, and 2.1 GB left running by agents",
  },
  {
    id: 'awake',
    label: 'Stay awake',
    title: 'Your Mac stays awake while agents work.',
    body: 'Turn on Agent Awake and your Mac won’t sleep in the middle of a task. It lets go when agents go idle, the battery runs low, or after 4 hours.',
    specs: [
      { term: 'Lid closed', text: 'Optional: agents keep going with the lid shut.' },
      { term: 'Lid check', text: 'Says if the Mac really stayed awake.' },
    ],
    mockupLabel:
      'Keel on the Now tab after a lid-closed run: a Lid check that passed, and Agent Awake with the lid closed until 2:30 am',
  },
  {
    id: 'cleanup',
    label: 'Cleanup',
    title: 'Get your disk space back.',
    body: 'Agents make extra copies of a project (git worktrees) and leave them behind. Keel finds the old ones and moves them to the Trash when you confirm.',
    specs: [
      { term: 'Size first', text: 'See how much space each one takes.' },
      { term: 'Kept safe', text: 'Copies with unsaved work are never picked for you.' },
      { term: 'Undo', text: 'Trash by default, so you can put them back.' },
    ],
    mockupLabel: "Keel's Cleanup tab: six old worktrees selected, ready to move to the Trash",
  },
  {
    id: 'skills',
    label: 'Skills',
    title: 'Share one skill with every agent.',
    body: 'A skill is a set of steps an agent can follow, like how to write your tests. With one switch, a skill works in Claude Code, Codex and every account.',
    specs: [
      { term: 'One list', text: 'Claude Code, Codex, Gemini CLI and Cursor.' },
      { term: 'Security check', text: 'Flags risky patterns. Runs nothing.' },
      { term: 'Nothing moved', text: 'The original stays where it is.' },
    ],
    mockupLabel:
      "Keel's Skills tab: seven collapsible sections with counts, Skills open with three skills and a Use everywhere switch on each",
  },
];
