// faq.ts: the questions on the landing page, as plain text. FaqSection draws them as <details>, and the
// page's FAQ structured data (JSON-LD) is built from the same list, so the two can never disagree. `id` is what
// the website's analytics sends when a question is opened (faq_opened), never the text: keep ids stable.
export const faqItems: { id: string; q: string; a: string }[] = [
  {
    id: 'vs-usage-trackers',
    q: 'How is this different from usage trackers?',
    a: 'A tracker shows you a number. Keel acts on it. It pauses agents before they pass the line you set (a percent of the 5-hour or weekly limit, or a budget per conversation), shows which account is paused with a Resume button, jumps you to the terminal of the agent that needs you, and lets you allow or deny a permission prompt from the menu bar if you opt in. It also shows each account’s limits, the daily usage chart and its sessions in one card.',
  },
  {
    id: 'usage-chart',
    q: 'What does the daily usage chart show?',
    a: 'For each account, how much of its weekly limit you used on each of the last 14 days, as 14 bars. Today is outlined, a dashed line marks an even pace, and a line above says things like “58% of week used · on pace” or when you would run out at this pace. Keel works it out from the usage numbers it already reads and keeps them in a small file on your Mac (dates and percents, nothing else, 35 days at most). It needs about a day of data before it says more than “Tracking since”.',
  },
  {
    id: 'reads-transcripts',
    q: 'Does it read my transcripts?',
    a: 'It never keeps or sends them. For Claude Code it does not read them at all: it uses the status line and hook events Claude sends it. For Codex it reads the end of the session log in memory, only to find the usage numbers and what kind of event each line is, and drops the rest at once. Your prompts, replies and code are never stored, logged or sent anywhere, and Keel never reads tokens or the Keychain.',
  },
  {
    id: 'supported-tools',
    q: 'Which tools does it work with?',
    a: 'Claude Code and Codex for sessions, limits and accounts. Gemini CLI and opencode sessions show up too. The Skills tab also reads Gemini CLI and Cursor. Jump opens the exact tab in Terminal and iTerm2; in other terminals Keel brings the app to the front. Docker Desktop, OrbStack and Colima containers are listed in Memory.',
  },
  {
    id: 'two-accounts',
    q: 'Can I use two Claude accounts, like work and personal?',
    a: 'Yes. Each account in Keel is its own Claude Code folder, with the Codex folder that goes with it, so each keeps its own sign-in, settings and history, and gets its own card of limits on the Now tab. Switch with the pill in the header or Use in Settings. Turn on New terminals use the selected account (Settings › Accounts) and new terminals use the account you pick; terminals already open keep theirs. Keel never switches by itself, also not when a limit is reached, and it never reads, copies or moves a sign-in. It asks Claude Code who each account is signed in as, and says so if two accounts are signed in to the same Claude account, or if a variable such as ANTHROPIC_API_KEY makes every account use one sign-in. The Claude desktop app keeps its own sign-in and does not follow Keel’s accounts.',
  },
  {
    id: 'not-on-app-store',
    q: "Why isn't it on the Mac App Store?",
    a: "App Store apps can't see or stop other apps' processes, which is most of what Keel does. If macOS says it can't verify Keel the first time you open it, go to System Settings › Privacy & Security › Open Anyway (on macOS 13 and 14, right-click the app and choose Open). You do this once per Mac.",
  },
  {
    id: 'stops-something-needed',
    q: 'Can it stop something I still need?',
    a: 'Not on its own. Nothing stops without a confirm that names each process. Nothing a live agent uses is offered as a leftover, and system processes, Docker and the Codex helper while it is in use are kept safe.',
  },
  {
    id: 'asks-for-password',
    q: 'Does it ever ask for my password?',
    a: 'Only if you turn on lid-closed mode, and then each time a lid run starts. That is the standard macOS prompt; Keel never sees or stores the password. Normal sleep comes back when the run ends, and after a crash at the next restart or with one button in Keel.',
  },
  {
    id: 'pause-near-limit',
    q: 'How does pausing near a limit work?',
    a: 'Through the hooks Claude Code and Codex already offer. Before each step the agent checks with Keel; if you are past your line, Claude Code stops cleanly and Codex is told to stop. It is off until you turn it on, and Keel shows you exactly which settings files it adds itself to. Claude Code also needs Show limits and status turned on. In Codex, run /hooks once and trust Keel’s check.',
  },
  {
    id: 'tracks-credits',
    q: 'Does Keel spend my usage credits?',
    a: 'No. Keel never turns credits on and never spends them. Once a 5-hour or weekly limit is used up, your plan may let agents go on with paid usage credits, and Keel tells you when that starts: the account’s card says so, the menu bar turns amber and you get one notification. For Codex, Keel shows the credits left and how many were used in the last hour, read from Codex’s own session log. Claude Code does not tell any app whether usage credits are on or what the balance is, so Keel shows that you are on usage credits and an estimate (“≈ $4.20 since the 5-hour limit”), from Claude Code’s own cost figure for the sessions on your Mac. It is not your bill. If you would rather stop at the limit, turn on Pause agents instead of using credits, in Settings › Pause agents.',
  },
  {
    id: 'memory-freeze',
    q: 'Can Keel stop my Mac from freezing when memory runs out?',
    a: 'It can stop agents from making it worse. Turn on Pause agents when memory is tight and, while memory is that tight, working agents wait before their next step and carry on by themselves once it frees up. With Also freeze running commands, the builds and tests they started freeze too, at most 90 seconds at a time, and continue where they stopped, even if Keel quits. A command that was close to its time limit can be stopped by the agent and retried; the agent itself, its connected tools and your apps are never frozen. Pausing does not free memory already in use: stopping leftovers in the Memory tab does that. It works with Claude Code (once Show limits and status is on) and Codex (trust the check once with /hooks).',
  },
  {
    id: 'setup',
    q: 'Do I need to set anything up?',
    a: 'Only a short setup in three screens. The first time you open Keel it asks what you want it to do: not run out of usage, know when an agent needs you, keep your Mac fast, free up disk space, keep the Mac awake on long runs. The next screen lists every change it will make, and nothing happens until you press Turn on. For Claude Code that includes turning on Show limits and status, which adds Keel’s status line and hooks with a backup of the file first; your own status line keeps working. Codex needs nothing, except that you type /hooks and choose Trust if you want Keel to pause it or answer its prompts.',
  },
  {
    id: 'approve-from-keel',
    q: 'Can I approve what an agent wants to do from Keel?',
    a: 'Yes, if you turn on Answer permission prompts in Keel (Settings › Alerts and prompts). When Claude Code or Codex asks to run a command or edit a file, Keel shows what it wants with Allow, Deny and Answer in terminal, and the notification has Allow and Deny when the whole command fits in it. Allow is offered only for what Keel can show in full: a command over 300 characters or 8 lines, or one with hidden characters (shown as markers such as <U+202E>), gets only Deny and Answer in terminal. Keel never answers for you: without an answer within two minutes, or with Keel closed, the agent asks in its terminal as usual. Questions an agent asks you are still answered in the terminal, but Keel notifies you the moment one is asked.',
  },
  {
    id: 'stuck-subagent',
    q: 'How does Keel tell that a subagent may be stuck?',
    a: 'It only ever says “may be stuck”. Claude Code tells Keel when a subagent starts and stops, and when each of its tools starts and finishes. No progress with no tool running for 10 minutes (5, 10, 20 or 30, in Settings), a Bash command still running after 12 minutes, or any other tool past 35 minutes counts. It never counts while the agent waits for you, while Keel holds that session (a memory pause holds all of them, a limit or budget pause only the sessions it pauses), or while the Mac sleeps, and a subagent that stays stuck is announced once, not again after every wake. For Codex, Keel sees only a subagent start and stop and when its log last changed, so only the no-progress rule applies. The notification is on by default; turn it off in Settings › Alerts and prompts and the line on the Now tab stays.',
  },
  {
    id: 'notifications',
    q: 'What will Keel notify me about?',
    a: 'An agent needs you or is asking you a question, memory getting tight (or only very tight, or never: your choice), memory growing fast, a subagent that may be stuck, an account that starts using credits, a session that would use up your 5-hour limit within the hour, things quiet for a while, limits reset early, and new versions. Optional: an agent finished its turn. Settings › Alerts and prompts says whether macOS allows Keel’s notifications, with a button to send a test.',
  },
  {
    id: 'open-source',
    q: 'Is Keel open source?',
    a: 'Yes, MIT licensed, on GitHub. The disk image is built by GitHub Actions and published with its SHA-256, and you can build it yourself from the source.',
  },
  {
    id: 'updates',
    q: 'How do updates work?',
    a: 'Keel shows a short note when a new version is out. Download it and replace the app; your settings stay. The update check can be turned off in Settings.',
  },
  {
    id: 'analytics',
    q: 'Does Keel collect analytics?',
    a: 'Only if you say yes. Keel asks once whether to share anonymous usage stats, and it is off until you turn it on. When it is on, Keel sends which features are used and how often, with a random id that is not tied to you. Never names, paths, prompts or code. You can turn it off any time in Settings, and the full list of what is sent is in the app and on the privacy page. This website is separate: it counts anonymous visits and clicks with PostHog, with no cookies and no profiles, and sends nothing if your browser has Do Not Track or Global Privacy Control on.',
  },
  {
    id: 'why-free',
    q: 'Why is it free?',
    a: 'Because more people should have a calm Mac while agents work, and a price gets in the way of trying it. There is no paid version and nothing is held back. If Keel helps you, you can support it on GitHub Sponsors or buy me a coffee.',
  },
];
