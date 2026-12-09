// features.ts: the main features, as text, one per job (limits, accounts, needs you, memory, stay awake, cleanup).
// Skills are a different job and sit in the "Also in Keel" list (FeatureGrid.tsx). Features.tsx lays each feature
// out next to its illustration, so adding one is an entry here plus an illustration in
// components/sections/FeatureMockups.tsx. Its id also names it in the site's analytics (`feature_<id>`, listed in
// docs/PRIVACY.md).
export type FeatureId = 'limits' | 'accounts' | 'needsYou' | 'memory' | 'awake' | 'cleanup';

export interface Feature {
  id: FeatureId;
  /** Short name, shown after the number: '01 / 06 · Usage limits'. */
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
    title: 'See your usage limit coming.',
    body: 'Claude and ChatGPT plans cap how much you can use in 5 hours and in a week. Keel shows how much of each is left, for every account. Turn on pausing, and agents wait before their next step once you reach a level you pick, like 90%.',
    specs: [
      { term: 'Resume', text: 'The pause lifts when the limit resets, or with one click.' },
      { term: 'Daily chart', text: 'Your last 14 days, and whether you are on pace.' },
      { term: 'Paid credits', text: 'If a limit runs out and paid credits start, Keel tells you.' },
    ],
    mockupLabel:
      "Keel's Now tab: the Claude Work account card with Pause at 90% on, its 5-hour meter at 90% on the pause tick and the weekly meter at 71%, both amber, a chart of the last 14 days saying 71% of the week used and that at this pace you run out Thursday around 3 pm, and the session Retry payments paused near the limit until 2:30 pm",
  },
  {
    id: 'accounts',
    label: 'Accounts',
    title: 'Keep work and personal accounts apart.',
    body: 'Each Claude login is one account, with its own sign-in and limits. Add a second, and you can pick one from the header. Turn on “New terminals use the selected account”, and new terminals use the one you pick.',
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
    body: 'When an agent asks a question or waits for your permission, you get a notification. A Jump button takes you straight to its terminal.',
    specs: [
      { term: 'Allow or deny', text: 'Optional: answer from the notification.' },
      { term: 'You decide', text: 'Keel never allows anything by itself.' },
      { term: 'Stuck helpers', text: 'Says when a subagent (a helper an agent started) may be stuck.' },
    ],
    mockupLabel:
      "A macOS notification from Keel: Claude Code in api wants to run npm run db:migrate, with Deny and Allow. Behind it, Keel's Now tab shows the same request, then three sessions: one asking you a question with a Jump button, one that needs you, and one whose subagent may be stuck for 14 minutes",
  },
  {
    id: 'memory',
    label: 'Memory',
    title: 'Free up memory without losing work.',
    body: 'Keel finds the dev servers and tools agents left running, and Claude Code chats that Cursor or VS Code left behind, and stops them when you confirm. When memory gets very tight, it can pause agents until memory frees up.',
    specs: [
      { term: 'No lost work', text: 'Paused agents carry on by themselves.' },
      { term: 'Asks first', text: 'Lists each process before it stops one.' },
      { term: 'Editor chats', text: 'Says why each chat looks left behind.' },
      { term: 'Freeze', text: 'Optional: also pauses the commands agents started.' },
    ],
    mockupLabel:
      "Keel's Now tab: agents paused because memory is very tight, two sessions on hold and four commands frozen, with a Resume now button, and 2.1 GB left running by agents",
  },
  {
    id: 'awake',
    label: 'Stay awake',
    title: 'Your Mac stays awake while agents work.',
    body: 'Turn on Agent Awake, a switch at the bottom of Keel’s panel, and your Mac won’t sleep in the middle of a task. It lets go when agents go idle, the battery runs low, or after 4 hours.',
    specs: [
      { term: 'Lid closed', text: 'Optional: agents keep going with the lid shut.' },
      { term: 'Lid check', text: 'When you open the lid, says if the Mac really stayed awake.' },
    ],
    mockupLabel:
      'Keel on the Now tab after a lid-closed run: a Lid check that passed, and Agent Awake with the lid closed until 2:30 am',
  },
  {
    id: 'cleanup',
    label: 'Cleanup',
    title: 'Get your disk space back.',
    body: 'Agents make extra copies of a project (git worktrees) and leave them behind. Keel finds the ones untouched for days and moves them to the Trash when you confirm.',
    specs: [
      { term: 'Size first', text: 'See how much space each one takes.' },
      { term: 'Kept safe', text: 'Copies with unsaved work are never picked for you.' },
      { term: 'Undo', text: 'Trash by default, so you can put them back.' },
    ],
    mockupLabel: "Keel's Cleanup tab: six old worktrees selected, ready to move to the Trash",
  },
];
