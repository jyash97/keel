// FeatureGrid.tsx: "Also in Keel": what else Keel does, one small picture and one short line each. The feature
// blocks above cover the main jobs, so nothing here repeats them.
//
// Each picture is a tiny, still piece of the Keel panel (or the Mac's menu bar) on a piece of the wallpaper, drawn
// with the same colours as the illustrations above (the `--a-*` tokens: graphite and white, colour only where it
// means something). The pictures are decoration (aria-hidden): the term and the line carry the meaning. No letters
// stand for real products' logos. The styles are the "Also in Keel" block at the end of app/features.css.
import type { ReactNode } from 'react';
import { Dot, WORK } from './FeaturePanel';
import { KeelLogo } from '@/components/KeelLogo';

/** A placeholder line of text, `w` px wide: the parts of a picture that are not the point stay quiet. */
const Line = ({ w }: { w: number }) => <i className="ak-ln" style={{ width: `${w}px` }} />;

/** A tick in a circle (the notification check). */
const Tick = () => (
  <svg width="8" height="8" viewBox="0 0 12 12">
    <path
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

/** Three agents (letters, not their logos) whose lines meet in one shared skill. */
function SkillsArt() {
  return (
    <div className="ak-skills">
      <span className="ak-agents">
        <b>C</b>
        <b>X</b>
        <b>G</b>
      </span>
      <svg className="ak-wires" viewBox="0 0 40 72" preserveAspectRatio="none" aria-hidden="true">
        <path d="M0 10 C22 10 18 36 40 36 M0 36 H40 M0 62 C22 62 18 36 40 36" vectorEffect="non-scaling-stroke" />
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
        <span className="ak-row ak-kid">node</span>
        <span className="ak-row ak-kid ak-kid2">vite</span>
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

type Item = { term: string; text: string; art: ReactNode };

const items: Item[] = [
  { term: 'Menu bar', text: 'See your limits at a glance.', art: <MenuBarArt /> },
  { term: 'Fast sessions', text: 'Warns when a session burns your limit fast.', art: <FastArt /> },
  { term: 'Skills', text: 'Share one skill with every agent.', art: <SkillsArt /> },
  { term: 'Stop a session', text: 'Stops an agent and everything it started.', art: <StopArt /> },
  { term: 'Memory by app', text: 'See which agent or app uses memory.', art: <MemoryArt /> },
  { term: 'Docker', text: 'Lists containers from Docker, OrbStack and Colima.', art: <DockerArt /> },
  { term: 'Notification check', text: 'Tells you if macOS blocks Keel’s alerts.', art: <NotifyArt /> },
  { term: 'Keyboard and VoiceOver', text: 'Works without a mouse.', art: <KeysArt /> },
];

export function FeatureGrid() {
  return (
    <section id="feature-grid" data-analytics-section="more_features" className="ak">
      <h2 className="ak-h">Also in Keel</h2>
      <ul className="ak-grid">
        {items.map((item) => (
          <li key={item.term} className="ak-tile">
            <div className="ak-art" aria-hidden="true">
              {item.art}
            </div>
            <h3 className="ak-term">{item.term}</h3>
            <p className="ak-text">{item.text}</p>
          </li>
        ))}
      </ul>
    </section>
  );
}
