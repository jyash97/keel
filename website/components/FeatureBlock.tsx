// FeatureBlock.tsx: one feature of the features voyage (components/sections/Features.tsx): its text, then its
// illustration. On phones and with Reduce motion the two sit side by side (or stacked) and alternate sides; on wide
// screens this wrapper steps aside (`display: contents`), the text joins the scrolling column and the illustration
// is stacked into the pinned stage (app/features.css). The text is always plain HTML in reading order.
import type { CSSProperties, ReactNode } from 'react';

export interface FeatureBlockProps {
  /** The feature id (lib/content/features.ts): the anchor `#feature-<id>` and the illustration's `data-ch`. */
  id: string;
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
  /** Its name in the website's analytics (section_viewed, lib/analytics.ts), e.g. "feature_limits". */
  analyticsSection?: string;
  /** The panel tab its illustration is on (0 = Now, 2 = Cleanup, 3 = Skills): the tab pill's place. */
  tab?: number;
  /** Puts the illustration first on phones and tablets. Defaults to every other block (odd index). */
  reverse?: boolean;
  /** The illustration. */
  children: ReactNode;
}

const pad = (n: number) => String(n).padStart(2, '0');

export function FeatureBlock({
  id,
  eyebrow,
  index,
  total,
  title,
  body,
  specs,
  mockupLabel,
  analyticsSection,
  tab = 0,
  reverse = index % 2 === 1,
  children,
}: FeatureBlockProps) {
  const classes = ['fx-chapter', index === 0 ? 'fx-first' : '', reverse ? 'fx-rev' : ''].filter(Boolean).join(' ');
  return (
    <div className={classes}>
      <article id={`feature-${id}`} className="fx-copy" data-fx-row data-analytics-section={analyticsSection}>
        <p className="eyebrow">{`${pad(index + 1)} / ${pad(total)} · ${eyebrow}`}</p>
        <h3 className="fx-title">{title}</h3>
        <p className="fx-lede">{body}</p>
        <ul className="spec">
          {specs.map((s) => (
            <li key={s.term}>
              <b>{s.term}</b>
              {s.text}
            </li>
          ))}
        </ul>
      </article>
      <div
        className="fx-fig"
        data-fx-fig
        data-ch={id}
        data-first={index === 0 ? '' : undefined}
        style={{ '--tab': tab } as CSSProperties}
      >
        <div className="fx-scene" role="img" aria-label={mockupLabel}>
          {children}
        </div>
      </div>
    </div>
  );
}
