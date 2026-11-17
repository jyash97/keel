// faq.ts: the questions on the landing page, as plain text. FaqSection draws them as <details>, and the
// page's FAQ structured data (JSON-LD) is built from the same list, so the two can never disagree.
export const faqItems: { q: string; a: string }[] = [
  {
    q: 'How is this different from usage trackers?',
    a: 'A tracker shows you a number. Keel acts on it. It pauses agents before they pass the line you set (a percent of the 5-hour or weekly limit, or a budget per conversation), shows which account is paused with a Resume button, jumps you to the terminal of the agent that needs you, and lets you allow or deny a permission prompt from the menu bar if you opt in. It also shows each account’s limits, the daily usage chart and its sessions in one card.',
  },
  {
    q: 'What does the daily usage chart show?',
    a: 'For each account, how much of its weekly limit you used on each of the last 14 days, as 14 bars. Today is outlined, a dashed line marks an even pace, and a line above says things like “58% of week used · on pace” or when you would run out at this pace. Keel works it out from the usage numbers it already reads and keeps them in a small file on your Mac (dates and percents, nothing else, 35 days at most). It needs about a day of data before it says more than “Tracking since”.',
  },
  {
    q: 'Does it read my transcripts?',
    a: 'Not their content, and it keeps none of it. For Claude Code it reads only the status line and hook events that Claude sends it. For Codex it reads the end of the session log in memory, only to find the usage numbers and what kind of event each line is, and drops the rest at once. Your prompts, replies and code are never stored, logged or sent anywhere. It also never reads tokens or the Keychain.',
  },
  {
    q: 'Which tools does it work with?',
    a: 'Claude Code and Codex for sessions, limits and accounts. Gemini CLI and opencode sessions show up too. The Skills tab also reads Gemini CLI and Cursor. Jump opens the exact tab in Terminal and iTerm2; in other terminals Keel brings the app to the front. Docker Desktop, OrbStack and Colima containers are listed in Memory.',
  },
  {
    q: "Why isn't it on the Mac App Store?",
    a: "App Store apps can't see or stop other apps' processes, which is most of what Keel does. Keel is also not notarized by Apple, so the first time you open it macOS asks you to confirm: System Settings › Privacy & Security › Open Anyway (on macOS 13 and 14, right-click the app and choose Open). You do this once per Mac.",
  },
  {
    q: 'Can it stop something I still need?',
    a: 'Not on its own. Nothing stops without a confirm that names each process, and nothing a live agent uses is offered as a leftover, and system processes, Docker and the Codex helper while it is in use are kept safe.',
  },
  {
    q: 'Does it ever ask for my password?',
    a: 'Only if you turn on lid-closed mode, and then each time a lid run starts. That uses the standard macOS prompt; Keel never sees or stores the password, and normal sleep always comes back.',
  },
  {
    q: 'How does pausing near a limit work?',
    a: 'Through the hooks Claude Code and Codex already offer. Before each step the agent checks with Keel; if you are past your line, Claude Code stops cleanly and Codex is told to stop. It is off until you turn it on, and Keel shows you exactly which settings files it adds itself to. Claude Code also needs Show limits and status turned on. In Codex, run /hooks once and trust Keel’s check.',
  },
  {
    q: 'Can Keel stop my Mac from freezing when memory runs out?',
    a: 'It can stop agents from making it worse. Turn on Pause agents when memory is tight and, while memory is that tight, working agents wait before their next step and carry on by themselves once it frees up. With Also freeze running commands, the builds and tests they started freeze too and continue where they were. Pausing does not free memory that is already in use; stopping leftovers in the Memory tab does that. It works with Claude Code (once Show limits and status is on) and Codex (trust the check once with /hooks).',
  },
  {
    q: 'Will freezing a command break it?',
    a: 'Usually not: a frozen command continues exactly where it stopped. A freeze lasts at most 90 seconds, so an agent rarely notices, but a command that was close to its time limit can be stopped by the agent and retried. Keel never freezes the agent itself, its connected tools or your apps, and everything continues even if Keel quits or crashes.',
  },
  {
    q: 'Do I need to set anything up?',
    a: 'Only three choices. The first time you open Keel it asks what you want it to do: not run out of usage, know when an agent needs you, keep your Mac fast, free up disk space, keep the Mac awake on long runs. One screen then lists every change it will make, and nothing happens until you agree. For Claude Code that includes turning on Show limits and status, which adds Keel’s status line and hooks with a backup of the file it changed; your own status line keeps working. Codex needs nothing, except that you type /hooks and choose Trust if you want it to pause near a limit.',
  },
  {
    q: 'Can I approve what an agent wants to do from Keel?',
    a: 'Yes, if you turn on Answer permission prompts in Keel (Settings › Alerts and prompts). When Claude Code or Codex asks to run a command or edit a file, Keel shows exactly what it wants with Allow, Deny and Answer in terminal, and the notification has Allow and Deny when the whole command fits in it. Keel never answers for you: without an answer within two minutes, or with Keel closed, the agent asks in its terminal as usual. Questions an agent asks you are still answered in the terminal, but Keel notifies you the moment one is asked.',
  },
  {
    q: 'How do I know lid-closed mode really worked?',
    a: 'Keel checks every lid-closed run. When you open the lid it says whether your Mac stayed awake and the agents kept working, or when it slept and why, with a link to fix it. The last result is in Settings › Mac.',
  },
  {
    q: 'How does Keel know a subagent is stuck?',
    a: 'Claude Code tells Keel when a subagent starts, stops, and starts or finishes each step. Keel also checks when the subagent’s log file last changed, without reading it. No step and no log change for 10 minutes (you can pick 5 to 30), or one command still running past Claude’s 10-minute limit, counts as may be stuck. It never counts while the agent is waiting for you, while Keel itself is holding agents, or while the Mac sleeps. For Codex, Keel only sees subagents start and stop, so it is rougher there.',
  },
  {
    q: 'What will Keel notify me about?',
    a: 'Always: an agent needs you or is asking you a question, memory getting tight, and memory growing fast. Settings › Alerts and prompts has a Send a test notification button and says if macOS has notifications off for Keel. For memory you choose in Settings › Alerts and prompts whether to hear at getting tight, only at very tight, or never. Optional: a subagent that may be stuck (on), an agent finished (off by default), things quiet for a while (on), limits reset early (on), and new versions.',
  },
  {
    q: 'Is Keel open source?',
    a: 'Yes, MIT licensed, on GitHub. The disk image is built by GitHub Actions and published with its SHA-256, and you can build it yourself from the source.',
  },
  {
    q: 'How do updates work?',
    a: 'Keel shows a short note when a new version is out. Download it and replace the app; your settings stay. The update check can be turned off in Settings.',
  },
  {
    q: 'Does Keel collect analytics?',
    a: 'Only if you say yes. Keel asks once whether to share anonymous usage stats, and it is off until you turn it on. When it is on, Keel sends which features are used and how often, with a random id that is not tied to you. Never names, paths, prompts or code. You can turn it off any time in Settings, and the full list of what is sent is in the app and on the privacy page.',
  },
  {
    q: 'Why is it free?',
    a: 'Because more people should have a calm Mac while agents work, and a price gets in the way of trying it. There is no paid version and nothing is held back. If Keel helps you, you can support it on GitHub Sponsors or buy me a coffee.',
  },
];
