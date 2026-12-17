// FeatureGrid.tsx: "Also in Keel": what else Keel does, one small picture and one short line each. The feature
// blocks above cover the main jobs, so nothing here repeats them.
//
// Each picture is a tiny, still piece of the Keel panel (or the Mac's menu bar) on a piece of the wallpaper, drawn
// with the same colours as the illustrations above (the `--a-*` tokens: graphite and white, colour only where it
// means something). The pictures are decoration (aria-hidden): the term and the line carry the meaning. No letters
// stand for real products' logos. The styles are the "Also in Keel" block at the end of app/features.css.
//
// The tiles run by theme, a row of four on a wide screen each: limits, accounts and alerts, memory and disk, skills,
// then setup and the rest. Each entry is real and visible in the app (README Features, docs/USER_GUIDE.md).
import { Reveal } from '@/components/Reveal';
import type { ReactNode } from 'react';
import { Dot, PERSONAL, WORK } from './FeaturePanel';
import { KeelLogo } from '@/components/KeelLogo';

/** A placeholder line of text, `w` px wide: the parts of a picture that are not the point stay quiet. In the
 * pictures, `ak-wide` marks a detail that is left out when the tile is narrow (two columns on a phone), and
 * `ak-narrow` one that shows only then. */
const Line = ({ w }: { w: number }) => <i className="ak-ln" style={{ width: `${w}px` }} />;

/** A tick in a circle (the notification check). */
const Tick = () => (
  <svg width="8" height="8" viewBox="0 0 12 12">
    <path
      pathLength={1}
      d="M2.5 6.2l2.3 2.3 4.7-5"
      fill="none"
      stroke="#fff"
      strokeWidth="2"
      strokeLinecap="round"
      strokeLinejoin="round"
    />
  </svg>
);

/** The menu bar: Keel's item, the 5-hour use of two agents, one of them high (amber); the panel's two meters. */
function MenuBarArt() {
  return (
    <>
      <div className="ak-mb">
        <span className="ak-mb-menus">
          <Line w={22} />
          <Line w={16} />
          <Line w={18} />
        </span>
        <span className="ak-mb-keel">
          <span className="ak-mb-warn ak-acc m-dl">
            <Dot color="var(--a-warn)" />
            72%
          </span>
          <span className="ak-mb-x">
            <svg width="7" height="7" viewBox="0 0 8 8" aria-hidden="true">
              <path d="M1 1l6 6M7 1L1 7" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" />
            </svg>
            14%
          </span>
        </span>
      </div>
      <div className="ak-drop">
        <span className="ak-meter">
          <i className="ak-meter-fill ak-meter-warn" style={{ width: '72%' }} />
        </span>
        <span className="ak-meter">
          <i className="ak-meter-fill" style={{ width: '14%' }} />
        </span>
      </div>
    </>
  );
}

/** A session row with the amber note Keel adds when it is using the 5-hour limit fast. */
function FastArt() {
  return (
    <div className="ak-card ak-pad">
      <div className="ak-row m-dl">
        <Dot color={WORK} />
        <span className="ak-b ak-grow">fix-auth</span>
        <span className="ak-t3">42m</span>
      </div>
      <div className="ak-note ak-acc">
        <svg width="10" height="10" viewBox="0 0 12 12" aria-hidden="true">
          <path
            pathLength={1}
            d="M1.5 9l3.2-3.2 2.2 2.2L10.5 4.4M7.6 4.2h3v3"
            fill="none"
            stroke="currentColor"
            strokeWidth="1.5"
            strokeLinecap="round"
            strokeLinejoin="round"
          />
        </svg>
        18% in 15 min
      </div>
    </div>
  );
}

/** Three agents (letters, not their logos) whose lines meet in one shared skill: one line from each (so each can
 * be drawn in turn). */
const wires = ['M0 10 C22 10 18 36 40 36', 'M0 36 H40', 'M0 62 C22 62 18 36 40 36'];
function SkillsArt() {
  return (
    <div className="ak-skills">
      <span className="ak-agents">
        <b>C</b>
        <b>X</b>
        <b>G</b>
      </span>
      <svg className="ak-wires" viewBox="0 0 40 72" preserveAspectRatio="none" aria-hidden="true">
        {wires.map((d) => (
          <path key={d} d={d} pathLength={1} vectorEffect="non-scaling-stroke" />
        ))}
      </svg>
      <span className="ak-skill ak-acc m-dl">
        <Dot color="var(--a-good)" />
        review-pr
      </span>
    </div>
  );
}

/** A session's process tree, and the button that stops all four. */
function StopArt() {
  return (
    <div className="ak-card ak-pad ak-stop">
      <span className="ak-tree">
        <span className="ak-row m-dl">
          <Dot color={WORK} />
          <span className="ak-b">claude</span>
        </span>
        <span className="ak-row ak-kid">
          <span>node</span>
        </span>
        <span className="ak-row ak-kid ak-kid2">
          <span>vite</span>
        </span>
      </span>
      <span className="ak-btn-stop ak-acc">Stop 4</span>
    </div>
  );
}

/** Memory in one bar, split by who uses it (two agents, then the apps), with its legend. */
const memory = [
  { share: 30, color: 'var(--a-agents)' },
  { share: 16, color: 'var(--a-agents)' },
  { share: 30, color: 'var(--a-text3)' },
];
const legend = [
  { label: 'Agents', color: 'var(--a-agents)' },
  { label: 'Apps', color: 'var(--a-text3)' },
];
function MemoryArt() {
  return (
    <div className="ak-card ak-pad">
      <div className="ak-row">
        <span className="ak-b ak-grow">Memory</span>
        <span className="ak-t3">27 of 32 GB</span>
      </div>
      <span className="ak-stack ak-acc">
        {memory.map((m, i) => (
          <i key={i} style={{ width: `${m.share}%`, background: m.color }} />
        ))}
      </span>
      <span className="ak-legend">
        {legend.map((m) => (
          <span key={m.label} className="m-dl">
            <Dot color={m.color} />
            {m.label}
          </span>
        ))}
      </span>
    </div>
  );
}

/** Running containers (a plain box, no engine's logo) and what each one uses. */
const containers = [
  { name: 'postgres', size: '412 MB' },
  { name: 'redis', size: '38 MB' },
];
function DockerArt() {
  return (
    <div className="ak-card ak-pad">
      <div className="ak-row ak-box-head">
        <svg width="12" height="12" viewBox="0 0 16 16" aria-hidden="true" className="ak-box">
          <path
            d="M8 1.5l5.6 3.1v6.8L8 14.5l-5.6-3.1V4.6zM2.6 4.7L8 7.8l5.4-3.1M8 7.8v6.5"
            fill="none"
            stroke="currentColor"
            strokeWidth="1.3"
            strokeLinejoin="round"
          />
        </svg>
        <span className="ak-b ak-grow">Containers</span>
        <span className="ak-t3">2</span>
      </div>
      {containers.map((c) => (
        <div key={c.name} className="ak-row ak-ctr m-dl">
          <Dot color="var(--a-good)" className="ak-acc" />
          <span className="ak-grow">{c.name}</span>
          <span className="ak-t3">{c.size}</span>
        </div>
      ))}
    </div>
  );
}

/** A notification from Keel, the check that says it got through, and the button that sends one. */
function NotifyArt() {
  return (
    <div className="ak-notify">
      <div className="ak-banner">
        <span className="ak-appicon">
          <KeelLogo size={14} />
        </span>
        <span className="ak-grow ak-banner-text">
          <span className="ak-b">Keel</span>
          <Line w={64} />
        </span>
        <span className="ak-t3">now</span>
      </div>
      <div className="ak-row ak-allowed">
        <span className="ak-tick ak-acc">
          <Tick />
        </span>
        <span className="ak-good ak-grow">Allowed</span>
        <span className="ak-pill">Send test</span>
      </div>
    </div>
  );
}

/** Three of Keel's shortcuts as keycaps. */
function KeysArt() {
  return (
    <div className="ak-keys">
      <kbd className="ak-key ak-key-on ak-acc">⌘1</kbd>
      <kbd className="ak-key">⌘,</kbd>
      <kbd className="ak-key ak-key-wide">esc</kbd>
    </div>
  );
}

/** A page with a folded corner: a file (lockfile, instruction files, settings). `wide`: left out in narrow tiles. */
const FileGlyph = ({ wide }: { wide?: boolean }) => (
  <svg width="10" height="12" viewBox="0 0 10 12" aria-hidden="true" className={wide ? 'ak-glyph ak-wide' : 'ak-glyph'}>
    <path
      d="M1.5 1.5h4.2L8.5 4.3v6.2h-7zM5.5 1.6v2.9h2.9"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.2"
      strokeLinejoin="round"
    />
  </svg>
);

/** A folder (a worktree). */
const FolderGlyph = () => (
  <svg width="12" height="11" viewBox="0 0 12 11" aria-hidden="true" className="ak-glyph">
    <path
      d="M1 2.4c0-.5.4-.9.9-.9h2.6l1.2 1.3h4.4c.5 0 .9.4.9.9v5.4c0 .5-.4.9-.9.9H1.9c-.5 0-.9-.4-.9-.9z"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.2"
      strokeLinejoin="round"
    />
  </svg>
);

/** A budget for one chat: the session's row and how much of its $5 it has used. */
function BudgetArt() {
  return (
    <div className="ak-card ak-pad">
      <div className="ak-row m-dl">
        <Dot color={WORK} />
        <span className="ak-b ak-grow">fix-auth</span>
        <span className="ak-t3">$3.10 of $5</span>
      </div>
      <span className="ak-meter ak-meter-gap ak-acc">
        <span className="ak-meter-clip">
          <i className="ak-meter-fill" style={{ width: '62%' }} />
        </span>
      </span>
      <div className="ak-row ak-foot">
        <span className="ak-tag">Budget $5 a chat</span>
      </div>
    </div>
  );
}

/** A weekly limit that came back before its time: the meter empty again, and the green line that says so. */
function ResetArt() {
  return (
    <div className="ak-card ak-pad">
      <div className="ak-row">
        <span className="ak-b ak-grow">Weekly</span>
        <span className="ak-t3">72% → 0%</span>
      </div>
      <span className="ak-meter ak-meter-gap">
        <i className="ak-meter-fill" style={{ width: '3%' }} />
        {/* where the meter stood before the reset (72%): out of sight at rest; it drains away as the tile comes in */}
        <i className="ak-meter-fill ak-meter-was" style={{ width: '72%' }} />
      </span>
      <span className="ak-note ak-note-good ak-acc">
        <svg width="10" height="10" viewBox="0 0 12 12" aria-hidden="true">
          <path
            d="M2.2 6.4A3.9 3.9 0 1 0 3.4 3.1M3.4 1v2.3h2.3"
            fill="none"
            stroke="currentColor"
            strokeWidth="1.5"
            strokeLinecap="round"
            strokeLinejoin="round"
          />
        </svg>
        Reset early · 4:40 pm
      </span>
    </div>
  );
}

/** The menu bar with the badge of the account in use (W, in its colour) and an amber mark because another account
 * needs you; the list of accounts under it says which. */
function AccountInUseArt() {
  return (
    <>
      <div className="ak-mb">
        <span className="ak-mb-menus">
          <Line w={22} />
          <Line w={16} />
          <Line w={18} />
        </span>
        <span className="ak-mb-keel">
          <span className="ak-mb-acct">
            <b className="ak-badge ak-badge-w ak-acc">W</b>
            41%
          </span>
          <i className="ak-mb-need" />
        </span>
      </div>
      <div className="ak-drop ak-drop-accts">
        <span className="ak-row m-dl">
          <Dot color={WORK} />
          <span className="ak-b ak-grow">Work</span>
        </span>
        <span className="ak-row m-dl">
          <Dot color={PERSONAL} />
          <span className="ak-grow">Personal</span>
          <i className="ak-need-dot" />
        </span>
      </div>
    </>
  );
}

/** Two Claude folders signed in to one login: one account, Work, with both folders under it; the second is tagged
 * "Same login". */
function OneLoginArt() {
  return (
    <div className="ak-card ak-pad">
      <div className="ak-row m-dl">
        <Dot color={WORK} />
        <span className="ak-b ak-grow">Work</span>
        <span className="ak-t3 ak-wide">Signed in</span>
      </div>
      <div className="ak-row ak-kid ak-gap">
        <span className="ak-grow">~/.claude</span>
      </div>
      <div className="ak-row ak-kid ak-gap">
        <span className="ak-grow">~/.claude-2</span>
        <span className="ak-tag ak-acc">Same login</span>
      </div>
    </div>
  );
}

/** The notification when an agent's turn ends, over its session, now idle. */
function FinishedArt() {
  return (
    <div className="ak-notify">
      <div className="ak-banner">
        <span className="ak-appicon ak-acc">
          <KeelLogo size={14} />
        </span>
        <span className="ak-grow ak-banner-text">
          <span className="ak-b">api</span>
          <span className="ak-ell ak-body">
            <span className="ak-wide">Claude Code </span>finished
          </span>
        </span>
        <span className="ak-t3">now</span>
      </div>
      <div className="ak-row m-dl ak-allowed">
        <Dot color={WORK} />
        <span className="ak-grow">api</span>
        <span className="ak-t3">Idle</span>
      </div>
    </div>
  );
}

/** The bottom of the Now tab: two wins, amount first, each with Review. */
const wins = [
  { size: '2.4 GB', what: '3 left running' },
  { size: '4.2 GB', what: '6 old worktrees' },
];
function WorthArt() {
  return (
    <div className="ak-card ak-pad">
      <div className="ak-row ak-head">
        <span className="ak-b">Worth a look</span>
      </div>
      {wins.map((w, i) => (
        <div key={w.size} className="ak-row ak-ctr">
          <span className="ak-b">{w.size}</span>
          <span className="ak-grow ak-t2">{w.what}</span>
          <span className={i === 0 ? 'ak-pill ak-pill-sm ak-wide ak-acc' : 'ak-pill ak-pill-sm ak-wide'}>Review</span>
        </div>
      ))}
    </div>
  );
}

/** An old worktree: its code stays, its installed packages (node_modules) go to the Trash. */
function NodeModulesArt() {
  return (
    <div className="ak-card ak-pad">
      <span className="ak-row ak-box-head">
        <FolderGlyph />
        <span className="ak-b ak-grow">fix-auth</span>
      </span>
      <span className="ak-row ak-kid">
        <span className="ak-grow">src</span>
        <span className="ak-t3 ak-wide">38 MB</span>
      </span>
      <span className="ak-row ak-kid ak-kid-last">
        <span className="ak-grow ak-b">node_modules</span>
        <span className="ak-t3 ak-wide">1.2 GB</span>
        <span className="ak-trash ak-acc">
          <svg width="10" height="11" viewBox="0 0 10 11" aria-hidden="true">
            <path
              d="M1 2.6h8M3.6 2.4V1.4h2.8v1M2 2.8l.5 6.8h5l.5-6.8"
              fill="none"
              stroke="currentColor"
              strokeWidth="1.2"
              strokeLinecap="round"
              strokeLinejoin="round"
            />
          </svg>
        </span>
      </span>
    </div>
  );
}

/** Two skills after the security check: one is fine, one needs a look and says why. */
function SecurityArt() {
  return (
    <div className="ak-card ak-pad">
      <div className="ak-row">
        <span className="ak-b ak-grow">deploy</span>
        <span className="ak-tag ak-tag-warn ak-acc">Needs a look</span>
      </div>
      <div className="ak-sub">Runs commands with sudo</div>
      <div className="ak-row ak-ctr ak-ctr-gap">
        <span className="ak-grow">review-pr</span>
      </div>
    </div>
  );
}

/** One folder's two instruction files, paired by a bracket that leads to the amber word: they say different things. */
function InstructionsArt() {
  return (
    <div className="ak-card ak-pad ak-split">
      <span className="ak-files">
        <span className="ak-row">
          <FileGlyph wide />
          <span className="ak-b">CLAUDE.md</span>
        </span>
        <span className="ak-row">
          <FileGlyph wide />
          <span className="ak-b">AGENTS.md</span>
        </span>
      </span>
      <span className="ak-brace" />
      <span className="ak-stem" />
      <span className="ak-tag ak-tag-warn ak-acc">Different</span>
    </div>
  );
}

/** The lockfile: a list of what is installed, what changed since, and Export. */
function LockfileArt() {
  return (
    <div className="ak-card ak-pad">
      <span className="ak-row ak-box-head">
        <FileGlyph />
        <span className="ak-b ak-grow">keel-lock.json</span>
      </span>
      <div className="ak-row ak-ctr ak-ctr-gap">
        <span className="ak-grow ak-t3">
          2 changed<span className="ak-wide"> · 1 new</span>
        </span>
        <span className="ak-pill ak-pill-sm ak-acc">Export…</span>
      </div>
    </div>
  );
}

/** Setup's second screen: what it will change, before anything is written. */
function SetupArt() {
  return (
    <div className="ak-card ak-pad">
      <div className="ak-b">Here’s what changes</div>
      <span className="ak-row ak-ctr ak-ctr-gap">
        <FileGlyph wide />
        <span className="ak-grow">settings.json</span>
        <span className="ak-t3 ak-wide">backup kept</span>
      </span>
      <div className="ak-row ak-btns">
        <span className="ak-pill ak-pill-sm">Back</span>
        <span className="ak-pill ak-pill-sm ak-primary ak-acc">Turn on</span>
      </div>
    </div>
  );
}

/** The note Keel shows when a new version is out, with Update now. No version number: the picture must never name
 * a version that is not (or no longer) the newest. */
function UpdateArt() {
  return (
    <div className="ak-card ak-pad">
      <div className="ak-row">
        <span className="ak-appicon ak-appicon-sm">
          <KeelLogo size={12} />
        </span>
        <span className="ak-b ak-grow">A new version is out</span>
      </div>
      <div className="ak-row ak-btns">
        <Line w={44} />
        <span className="ak-grow" />
        <span className="ak-pill ak-pill-sm ak-acc">Update now</span>
      </div>
    </div>
  );
}

/** `v` names the picture's short story (app/features.css, "Also in Keel: stories"). */
type Item = { term: string; v: string; text: string; art: ReactNode };

const items: Item[] = [
  // Limits
  { term: 'Menu bar', v: 'menubar', text: 'See your limits at a glance.', art: <MenuBarArt /> },
  { term: 'Fast sessions', v: 'fast', text: 'Warns when a session burns your limit fast.', art: <FastArt /> },
  { term: 'Chat budget', v: 'budget', text: 'Pauses a chat at the budget you set.', art: <BudgetArt /> },
  { term: 'Early resets', v: 'reset', text: 'Says when a limit resets early.', art: <ResetArt /> },
  // Accounts and alerts
  {
    term: 'Account in use',
    v: 'accounts',
    text: 'The menu bar shows only the account you use, and marks when another needs you.',
    art: <AccountInUseArt />,
  },
  {
    term: 'One login, one account',
    v: 'onelogin',
    text: 'Two Claude folders on the same login count as one account.',
    art: <OneLoginArt />,
  },
  { term: 'Finished turns', v: 'finished', text: 'Notifies you when an agent finishes.', art: <FinishedArt /> },
  { term: 'Notification check', v: 'notify', text: 'Tells you if macOS blocks Keel’s alerts.', art: <NotifyArt /> },
  // Memory and disk
  { term: 'Stop a session', v: 'stop', text: 'Stops an agent and everything it started.', art: <StopArt /> },
  { term: 'Memory by app', v: 'memory', text: 'See which agent or app uses memory.', art: <MemoryArt /> },
  { term: 'Docker', v: 'docker', text: 'Lists containers from Docker, OrbStack and Colima.', art: <DockerArt /> },
  { term: 'Worth a look', v: 'worth', text: 'Points to memory and disk you can free.', art: <WorthArt /> },
  // Skills
  { term: 'Skills', v: 'skills', text: 'Share one skill with every agent.', art: <SkillsArt /> },
  { term: 'Security check', v: 'security', text: 'Flags risky commands in skills and hooks.', art: <SecurityArt /> },
  {
    term: 'Instruction files',
    v: 'instructions',
    text: 'Spots when CLAUDE.md and AGENTS.md differ.',
    art: <InstructionsArt />,
  },
  { term: 'Lockfile', v: 'lockfile', text: 'Exports your skills and tools to compare later.', art: <LockfileArt /> },
  // Disk, setup and the rest
  {
    term: 'node_modules',
    v: 'nodemodules',
    text: 'Trashes installed packages; your code stays.',
    art: <NodeModulesArt />,
  },
  { term: 'Setup', v: 'setup', text: 'Shows each change first and keeps a backup.', art: <SetupArt /> },
  { term: 'Updates', v: 'updates', text: 'Updates itself when you click Update now.', art: <UpdateArt /> },
  { term: 'Keyboard and VoiceOver', v: 'keys', text: 'Works without a mouse.', art: <KeysArt /> },
];

export function FeatureGrid() {
  return (
    <section id="feature-grid" data-analytics-section="more_features" className="ak">
      <h2 className="ak-h">Also in Keel</h2>
      <ul className="ak-grid">
        {items.map((item) => (
          <li key={item.term} className="ak-tile">
            <div className={`ak-art ak-v-${item.v}`} aria-hidden="true">
              {item.art}
            </div>
            <h3 className="ak-term">{item.term}</h3>
            <p className="ak-text">{item.text}</p>
          </li>
        ))}
      </ul>
      <Reveal selector=".ak-tile" />
    </section>
  );
}
