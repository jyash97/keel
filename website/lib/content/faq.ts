// faq.ts: the questions on the landing page, as plain text. FaqSection draws them as <details>, and the
// page's FAQ structured data (JSON-LD) is built from the same list, so the two can never disagree. `id` is what
// the website's analytics sends when a question is opened (faq_opened), never the text: keep ids stable.
export const faqItems: { id: string; q: string; a: string }[] = [
  {
    id: 'what-is-keel',
    q: 'What is Keel?',
    a: 'A small native Mac app (Swift, no web views) that sits in the menu bar. Click it to see your limits, your agent sessions and what agents left running.',
  },
  {
    id: 'who-for',
    q: 'Who is it for?',
    a: 'Developers who run Claude Code or Codex on a Mac with macOS 13 or later, especially several agents at once or for hours. Keel is built for those two: limits, alerts and pausing work with them. Gemini CLI and opencode sessions are listed too, without limits, and the skills list also covers Gemini CLI and Cursor.',
  },
  {
    // The id predates the question's wording; ids stay stable for analytics.
    id: 'why-free',
    q: 'Is it free?',
    a: 'Yes. Every feature is free, with no account and no paid version. Keel is open source (GNU GPL v3), and you can build it yourself from the code on GitHub.',
  },
  {
    id: 'no-ai',
    q: 'Does Keel use AI or my tokens?',
    a: 'No. There is no AI in Keel, and it never sends a prompt to Claude, Codex or any other model, so it uses none of your tokens or usage limits. It only reads the numbers Claude Code and Codex already report, on your Mac.',
  },
  {
    // Also answers what the old "Does Keel collect data?" question (id `analytics`) did.
    id: 'reads-transcripts',
    q: 'Does Keel read my code or chats? Does it collect data?',
    a: 'Keel never keeps or sends your code or chats. Claude Code sends Keel its usage numbers and status. For Codex, Keel reads the end of its session log in memory and keeps only the numbers. Anonymous usage stats are off unless you turn them on, and never include names, paths, prompts or code. This website counts anonymous visits and clicks, with no cookies.',
  },
  {
    id: 'vs-usage-trackers',
    q: 'How is it different from a usage tracker?',
    a: 'A tracker shows you a number. Keel can act on it: it pauses agents at the level you set, before a limit runs out. It also tells you when an agent needs you.',
  },
  {
    id: 'two-accounts',
    q: 'Can I use two Claude accounts, like work and personal?',
    a: 'Yes. Each Claude login is one account, with its own sign-in, settings and limits. Two folders signed in to the same login count as one account. Once you add a second account, you can pick one from the header, and the menu bar shows the one in use. New terminals use the account you pick once you turn on “New terminals use the selected account”. Keel never switches accounts by itself, not even when a limit is reached.',
  },
  {
    id: 'tracks-credits',
    q: 'Does Keel spend my usage credits?',
    a: 'No. If a limit runs out and your plan carries on with paid credits, Keel tells you. For Claude Code the amount is an estimate, not your bill. You can also have Keel pause agents instead of using credits.',
  },
  {
    id: 'pause-near-limit',
    q: 'How does pausing near a limit work?',
    a: 'Keel adds a hook (a small script the agent runs before each step) to Claude Code and Codex. Once you pass your level, the agent waits instead of going on. It is off until you turn it on, and Keel shows each file it changes first. In Codex, type /hooks once and trust Keel.',
  },
  {
    id: 'stops-something-needed',
    q: 'Can it stop something I still need?',
    a: 'Not on its own. Nothing stops until you confirm a card that lists each process. Keel never suggests stopping anything a working agent still uses. If you choose to stop a whole agent session, the card lists everything it started.',
  },
  {
    id: 'signed',
    q: 'Is Keel signed by Apple?',
    a: "Yes. Keel is signed with its developer's Developer ID and notarized by Apple, so macOS opens it like any app from the web. To check the download yourself, compare it with the SHA-256 on the GitHub release, or build Keel from its open source code.",
  },
  {
    id: 'folder-prompts',
    q: 'Why does macOS ask to let Keel see my Desktop or Downloads?',
    a: "Keel shows the git branch of each running chat, read from the chat's folder, and finds old worktrees and skills in the folders you pick in Cleanup. When one of those is in Desktop, Documents, Downloads or iCloud Drive, macOS asks first. Don't Allow is fine: limits, sessions and memory keep working, and only the branch name and Cleanup for that place go missing. You can change it later in System Settings, under Privacy & Security > Files and Folders.",
  },
  {
    id: 'not-on-app-store',
    q: "Why isn't it on the Mac App Store?",
    a: "App Store apps can't see or stop other apps' processes, and that is most of what Keel does, so Keel is downloaded from this site and GitHub instead.",
  },
  {
    id: 'asks-for-password',
    q: 'Does it ever ask for my password?',
    a: 'Only if you turn on lid-closed mode, which keeps agents running with the lid shut. It is the standard macOS prompt, and Keel never sees or stores the password.',
  },
];
