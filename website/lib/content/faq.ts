// faq.ts: the questions on the landing page, as plain text. FaqSection draws them as <details>, and the
// page's FAQ structured data (JSON-LD) is built from the same list, so the two can never disagree.
export const faqItems: { q: string; a: string }[] = [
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
    a: 'It can stop agents from making it worse. Turn on Pause agents when memory is tight and, while memory is that tight, working agents wait before their next step and carry on by themselves once it frees up. With Also freeze running commands, the builds and tests they started freeze too and continue where they were. Pausing does not free memory that is already in use; stopping leftovers in the Memory tab does that.',
  },
  {
    q: 'Will freezing a command break it?',
    a: 'Usually not: a frozen command continues exactly where it stopped. A freeze lasts at most 90 seconds, so an agent rarely notices, but a command that was close to its time limit can be stopped by the agent and retried. Keel never freezes the agent itself, its connected tools or your apps, and everything continues even if Keel quits or crashes.',
  },
  {
    q: 'Do I need to set anything up?',
    a: 'Codex: no. Claude Code: turn on Show limits and status once per account. Keel then adds its status line and hooks, with a backup of the file it changed, and your own status line keeps working. Pausing near a limit uses the same check. In Codex, type /hooks and choose Trust.',
  },
  {
    q: 'Can I approve what an agent wants to do from Keel?',
    a: 'Yes, if you turn on Answer permission prompts in Keel (Settings › Notifications). When Claude Code or Codex asks to run a command or edit a file, Keel shows exactly what it wants with Allow, Deny and Answer in terminal, and the notification has Allow and Deny when the whole command fits in it. Keel never answers for you: without an answer within two minutes, or with Keel closed, the agent asks in its terminal as usual. Claude’s multiple-choice questions are still answered in the terminal.',
  },
  {
    q: 'How do I know lid-closed mode really worked?',
    a: 'Keel checks every lid-closed run. When you open the lid it says whether your Mac stayed awake and the agents kept working, or when it slept and why, with a link to fix it. The last result is in Settings › Mac.',
  },
  {
    q: 'What will Keel notify me about?',
    a: 'Always: an agent needs you, memory getting tight, and memory growing fast. For memory you choose in Settings › Notifications whether to hear at getting tight, only at very tight, or never. Optional: an agent finished (off by default), things quiet for a while (on), limits reset early (on), and new versions.',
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
