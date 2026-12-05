// faq.ts: the questions on the landing page, as plain text. FaqSection draws them as <details>, and the
// page's FAQ structured data (JSON-LD) is built from the same list, so the two can never disagree. `id` is what
// the website's analytics sends when a question is opened (faq_opened), never the text: keep ids stable.
export const faqItems: { id: string; q: string; a: string }[] = [
  {
    id: 'what-is-keel',
    q: 'What is Keel?',
    a: 'A free menu bar app for Macs that keeps AI coding agents like Claude Code and Codex running. It shows your usage limits and can pause agents before they run out. It tells you when an agent needs you. And it frees the memory and disk space agents leave behind.',
  },
  {
    id: 'who-for',
    q: 'Who is it for?',
    a: 'Anyone who runs Claude Code or Codex on a Mac, especially several agents at once or for hours. Gemini CLI and opencode sessions show up too. It needs macOS 13 or later.',
  },
  {
    // The id predates the question's wording; ids stay stable for analytics.
    id: 'why-free',
    q: 'Is it free?',
    a: 'Yes. Every feature is free, with no account and no paid version. Keel is open source (MIT), and you can build it yourself from the code on GitHub.',
  },
  {
    id: 'reads-transcripts',
    q: 'Does it read my code or chats?',
    a: 'It never keeps or sends them. For Claude Code, Keel only gets the usage numbers and status updates that Claude Code sends it. For Codex, it reads the end of the session log in memory to find the usage numbers, and drops the rest. It never reads your sign-in tokens or the Keychain.',
  },
  {
    id: 'vs-usage-trackers',
    q: 'How is it different from a usage tracker?',
    a: 'A tracker shows you a number. Keel can act on it: it pauses agents at the level you set, before a limit runs out. It also tells you when an agent needs you.',
  },
  {
    id: 'two-accounts',
    q: 'Can I use two Claude accounts, like work and personal?',
    a: 'Yes. Each account keeps its own sign-in and settings, and you see each one’s limits. Pick an account, and new terminals use it. Keel never switches accounts by itself, not even when a limit is reached, and it never reads, copies or moves a sign-in.',
  },
  {
    id: 'tracks-credits',
    q: 'Does Keel spend my usage credits?',
    a: 'No. Keel never turns credits on or spends them. If a limit is used up and your plan goes on with paid credits, Keel tells you. Codex reports the credits left. Claude Code does not, so Keel shows an estimate, which is not your bill. If you would rather stop at the limit, turn on Pause agents instead of using credits.',
  },
  {
    id: 'pause-near-limit',
    q: 'How does pausing near a limit work?',
    a: 'Keel adds a small check (a hook) to Claude Code and Codex. Before each step, the agent asks Keel, and stops cleanly once you are past your level. It is off until you turn it on, and Keel shows you each file it changes first. In Codex, type /hooks once and trust Keel’s check.',
  },
  {
    id: 'stops-something-needed',
    q: 'Can it stop something I still need?',
    a: 'Not on its own. Nothing stops until you confirm, and Keel never offers to stop anything a working agent uses.',
  },
  {
    id: 'not-on-app-store',
    q: "Why isn't it on the Mac App Store?",
    a: "App Store apps can't see or stop other apps' processes, and that is most of what Keel does. The first time you open it, macOS may say it can't verify Keel. Open System Settings › Privacy & Security › Open Anyway (on macOS 13 and 14, right-click Keel and choose Open). You do this once.",
  },
  {
    id: 'asks-for-password',
    q: 'Does it ever ask for my password?',
    a: 'Only if you turn on lid-closed mode, which keeps agents running with the lid shut. It is the standard macOS prompt, and Keel never sees or stores the password.',
  },
  {
    id: 'analytics',
    q: 'Does Keel collect data?',
    a: 'Only if you say yes. Anonymous usage stats are off until you turn them on, and never include names, paths, prompts or code. This website counts anonymous visits and clicks, with no cookies.',
  },
];
