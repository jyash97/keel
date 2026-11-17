// FeatureBlock.tsx: one feature, text on one side and an illustration on the other. It numbers itself
// ("02 / 06 · Label") and alternates sides: even blocks put the illustration on the left and get a rule above.
import type { ReactNode } from 'react';

export interface FeatureBlockProps {
  /** Short name after the number, e.g. "Memory". */
  eyebrow: string;
  /** Position in the list, from 0. */
  index: number;
  /** How many features there are. */
  total: number;
  title: string;
  body: string;
  specs: { term: string; text: string }[];
  /** Text for screen readers: the illustration is drawn as one image. */
  mockupLabel: string;
  /** Puts the illustration first. Defaults to every other block (odd index). */
  reverse?: boolean;
  /** The illustration. */
  children: ReactNode;
}

const pad = (n: number) => String(n).padStart(2, '0');

export function FeatureBlock({
  eyebrow,
  index,
  total,
  title,
  body,
  specs,
  mockupLabel,
  reverse = index % 2 === 1,
  children,
}: FeatureBlockProps) {
  const first = index === 0;
  return (
    <article
      style={{
        display: 'flex',
        flexWrap: 'wrap',
        flexDirection: reverse ? 'row-reverse' : undefined,
        alignItems: 'center',
        gap: '48px 72px',
        padding: first ? '96px 0 80px' : '80px 0',
        borderTop: first ? undefined : '1px solid var(--line)',
      }}
    >
      <div style={{ flex: '1 1 340px', minWidth: '0' }}>
        <p className="eyebrow">{`${pad(index + 1)} / ${pad(total)} · ${eyebrow}`}</p>
        <h3
          style={{
            margin: '0',
            fontSize: '34px',
            lineHeight: '1.12',
            fontWeight: '600',
            letterSpacing: '-0.025em',
          }}
        >
          {title}
        </h3>
        <p style={{ margin: '16px 0 24px', fontSize: '16px', color: 'var(--text2)' }}>{body}</p>
        <ul className="spec" style={{ margin: '0', padding: '0', listStyle: 'none' }}>
          {specs.map((s) => (
            <li key={s.term}>
              <b>{s.term}</b>
              {s.text}
            </li>
          ))}
        </ul>
      </div>
      <div className="stage" style={{ flex: '1.2 1 460px', minWidth: '0' }}>
        <div className="app" role="img" aria-label={mockupLabel}>
          {children}
        </div>
      </div>
    </article>
  );
}
