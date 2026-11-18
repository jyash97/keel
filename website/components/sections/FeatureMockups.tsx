// FeatureMockups.tsx: the small illustrations next to each feature, drawn as the Keel panel (the `--a-*`
// colours are the app's own palette). They are decorative: Features wraps each in an element that carries the
// text description from lib/content/features.ts. One illustration per feature id.
import { PanelHeader } from '@/components/PanelHeader';
import { PanelTabs } from '@/components/PanelTabs';

/** The Now tab while memory is very tight: agents on hold, and what they left running. */
export function MemoryMockup() {
  const button = {
    background: 'var(--a-raise2)',
    borderRadius: '7px',
    padding: '4px 10px',
    fontSize: '12px',
    fontWeight: '500',
    flex: '0 0 auto',
  } as const;
  const dot = (color: string) => ({
    width: '8px',
    height: '8px',
    borderRadius: '999px',
    background: color,
    flex: '0 0 auto',
  });
  return (
    <>
      <PanelHeader memory="veryTight" />
      <PanelTabs active="now" />
      <div style={{ padding: '16px', display: 'flex', flexDirection: 'column', gap: '10px' }}>
        <div style={{ fontSize: '13px', fontWeight: '600' }}>Paused for memory</div>
        <div style={{ background: 'var(--a-raise)', borderRadius: '10px', overflow: 'hidden' }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: '10px', padding: '12px' }}>
            <span style={dot('var(--a-crit)')}></span>
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontWeight: '500' }}>Agents paused</div>
              <div style={{ fontSize: '12px', color: 'var(--a-text2)' }}>
                Memory is very tight. They carry on by themselves when memory frees up.
              </div>
            </div>
            <span style={button}>Resume now</span>
          </div>
          <div
            style={{
              padding: '8px 12px 10px 30px',
              borderTop: '1px solid var(--a-line)',
              fontSize: '12px',
              color: 'var(--a-critText)',
              fontWeight: '500',
            }}
          >
            2 working sessions are on hold. 4 commands frozen.
          </div>
        </div>
        <div style={{ fontSize: '13px', fontWeight: '600', marginTop: '6px' }}>Memory</div>
        <div style={{ background: 'var(--a-raise)', borderRadius: '10px', padding: '10px 12px' }}>
          <div style={{ fontWeight: '500' }}>2.1 GB · 3 processes left running by agents</div>
          <div style={{ fontSize: '12px', color: 'var(--a-text2)' }}>Idle and no longer needed</div>
        </div>
        <div style={{ fontSize: '11px', color: 'var(--a-text3)' }}>
          Pausing stops agents adding to it; stopping what they left running frees it.
        </div>
      </div>
    </>
  );
}

const secondaryButton = {
  background: 'var(--a-raise2)',
  borderRadius: '7px',
  padding: '4px 10px',
  fontSize: '12px',
  fontWeight: '500',
  flex: '0 0 auto',
} as const;

const statusDot = (color: string) =>
  ({ width: '8px', height: '8px', borderRadius: '999px', background: color, flex: '0 0 auto' }) as const;

/** The daily usage chart's sample: points of the weekly limit used each day, oldest first (null: not read). */
const usageDays: { letter: string; points: number | null; hit5h?: boolean; today?: boolean }[] = [
  { letter: 'W', points: 6 },
  { letter: 'T', points: 11 },
  { letter: 'F', points: 9 },
  { letter: 'S', points: 3 },
  { letter: 'S', points: 2 },
  { letter: 'M', points: 10 },
  { letter: 'T', points: 12 },
  { letter: 'W', points: 8 },
  { letter: 'T', points: null },
  { letter: 'F', points: 13 },
  { letter: 'S', points: 14 },
  { letter: 'S', points: 16 },
  { letter: 'M', points: 18, hit5h: true },
  { letter: 'T', points: 9, today: true },
];
/** The top of the chart's scale and the even-pace line, in points. */
const usageMax = 20;
const usagePace = 7;
const usagePlot = 56;

/** One meter line as on an account card: the number first, the window, a bar with the pause tick, the reset. */
function MeterLine({
  percent,
  window,
  reset,
  tone,
  tick,
}: {
  percent: number;
  window: string;
  reset: string;
  tone?: 'warn';
  tick?: number;
}) {
  return (
    <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
      <span
        style={{
          width: '38px',
          textAlign: 'right',
          fontWeight: '500',
          color: tone === 'warn' ? 'var(--a-warnText)' : 'var(--a-text)',
        }}
      >
        {percent}%
      </span>
      <span style={{ width: '44px', fontSize: '12px', color: 'var(--a-text2)' }}>{window}</span>
      <div
        style={{ position: 'relative', flex: '1', height: '6px', borderRadius: '9px', background: 'var(--a-track)' }}
      >
        <div
          style={{
            width: `${percent}%`,
            height: '6px',
            borderRadius: '9px',
            background: tone === 'warn' ? 'var(--a-warn)' : 'var(--a-text2)',
          }}
        ></div>
        {tick ? (
          <span
            style={{
              position: 'absolute',
              left: `${tick}%`,
              top: '-2px',
              width: '2px',
              height: '10px',
              borderRadius: '2px',
              background: 'var(--a-text)',
            }}
          ></span>
        ) : null}
      </div>
      <span style={{ fontSize: '12px', color: 'var(--a-text3)', whiteSpace: 'nowrap' }}>{reset}</span>
    </div>
  );
}

/** A small menu as written in a sentence: "Pause at 90% ⌄". */
function InlineMenu({ label }: { label: string }) {
  return (
    <span style={{ display: 'inline-flex', alignItems: 'center', gap: '4px', color: 'var(--a-text2)' }}>
      {label}
      <svg aria-hidden="true" width="8" height="8" viewBox="0 0 10 10">
        <path
          d="M2 3.5l3 3 3-3"
          fill="none"
          stroke="currentColor"
          strokeWidth="1.5"
          strokeLinecap="round"
          strokeLinejoin="round"
        ></path>
      </svg>
    </span>
  );
}

/** The Now tab's account card: meters with the pause tick, the pause and budget line, 14 days of usage, a session. */
export function LimitsMockup() {
  return (
    <>
      <PanelHeader />
      <PanelTabs active="now" />
      <div style={{ padding: '16px', display: 'flex', flexDirection: 'column', gap: '10px' }}>
        <div style={{ display: 'flex', alignItems: 'baseline', gap: '8px' }}>
          <span style={{ fontSize: '13px', fontWeight: '600', flex: '1' }}>Your accounts</span>
          <span style={{ fontSize: '12px', color: 'var(--a-text3)' }}>1 working · 1 idle</span>
        </div>
        <div style={{ background: 'var(--a-raise)', borderRadius: '10px', overflow: 'hidden' }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px', padding: '12px 12px 8px' }}>
            <span
              style={{
                width: '16px',
                height: '16px',
                borderRadius: '5px',
                background: 'var(--a-text)',
                color: 'var(--a-bg)',
                fontSize: '10px',
                fontWeight: '700',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
              }}
            >
              W
            </span>
            <span style={{ width: '8px', height: '8px', borderRadius: '999px', background: '#5B9DFF' }}></span>
            <span style={{ fontWeight: '500' }}>Claude · Work</span>
          </div>
          <div style={{ padding: '0 12px 10px', display: 'flex', flexDirection: 'column', gap: '8px' }}>
            <div style={{ display: 'flex', flexDirection: 'column', gap: '6px' }}>
              <MeterLine percent={86} window="5-hour" reset="resets 2:30 pm" tone="warn" tick={90} />
              <MeterLine percent={71} window="week" reset="resets Sat" tone="warn" tick={90} />
            </div>
            <div style={{ fontSize: '12px', display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: '0 8px' }}>
              <InlineMenu label="Pause at 90%" />
              <span style={{ color: 'var(--a-text3)' }}>·</span>
              <InlineMenu label="Budget $5 a chat" />
            </div>
          </div>
          <div style={{ padding: '2px 12px 12px', display: 'flex', flexDirection: 'column', gap: '6px' }}>
            <div style={{ display: 'flex', alignItems: 'baseline', gap: '8px' }}>
              <span style={{ flex: '1', fontSize: '12px', color: 'var(--a-warnText)' }}>
                71% of week used · at this pace you run out Thu around 3 pm
              </span>
              <span style={{ fontSize: '12px', color: 'var(--a-text2)', whiteSpace: 'nowrap' }}>Last 14 days</span>
            </div>
            <div
              style={{
                position: 'relative',
                height: `${usagePlot + 8}px`,
                display: 'flex',
                alignItems: 'flex-end',
                gap: '4px',
                borderBottom: '1px solid var(--a-line)',
              }}
            >
              {usageDays.map((d, i) => (
                <div
                  key={i}
                  style={{
                    flex: '1',
                    minWidth: '0',
                    display: 'flex',
                    flexDirection: 'column',
                    alignItems: 'center',
                    justifyContent: 'flex-end',
                    gap: '2px',
                  }}
                >
                  {d.hit5h ? (
                    <span
                      style={{ width: '5px', height: '5px', borderRadius: '999px', background: 'var(--a-text2)' }}
                    ></span>
                  ) : null}
                  {d.points === null ? (
                    <span style={{ width: '100%', height: '1px', background: 'var(--a-text3)', opacity: 0.4 }}></span>
                  ) : (
                    <span
                      style={{
                        width: '100%',
                        height: `${Math.max((d.points / usageMax) * usagePlot, 2)}px`,
                        boxSizing: 'border-box',
                        borderRadius: '2px',
                        background: d.today ? 'transparent' : 'var(--a-text3)',
                        border: d.today ? '1px solid var(--a-text2)' : undefined,
                      }}
                    ></span>
                  )}
                </div>
              ))}
              <span
                style={{
                  position: 'absolute',
                  left: '0',
                  right: '0',
                  bottom: `${(usagePace / usageMax) * usagePlot}px`,
                  borderTop: '1px dashed var(--a-text2)',
                }}
              ></span>
            </div>
            <div style={{ display: 'flex', gap: '4px', fontSize: '11px', color: 'var(--a-text3)' }}>
              {usageDays.map((d, i) => (
                <span key={i} style={{ flex: '1', textAlign: 'center' }}>
                  {(usageDays.length - 1 - i) % 2 === 0 ? d.letter : ' '}
                </span>
              ))}
            </div>
          </div>
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              gap: '10px',
              padding: '10px 12px',
              borderTop: '1px solid var(--a-line)',
            }}
          >
            <span style={statusDot('var(--a-good)')}></span>
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontWeight: '500' }}>
                Retry payments<span style={{ color: 'var(--a-text3)', fontWeight: '400' }}> · Working</span>
              </div>
              <div style={{ fontSize: '12px', color: 'var(--a-text2)' }}>api · main · 12 m</div>
            </div>
            <div style={{ textAlign: 'right', fontSize: '12px', color: 'var(--a-text2)' }}>
              <div>$3.10 of $5</div>
              <div style={{ color: 'var(--a-text3)' }}>62% context</div>
            </div>
          </div>
        </div>
        <div style={{ fontSize: '11px', color: 'var(--a-text3)' }}>
          Bars: the share of the weekly limit used each day. Today is outlined; the dashed line is an even pace.
        </div>
      </div>
    </>
  );
}

/** The Now tab when agents need you: a permission request to answer, a session asking a question, and a session
 * whose subagent may be stuck (its line in the warning colour, as in the app). */
export function NeedsYouMockup() {
  return (
    <>
      <PanelHeader />
      <PanelTabs active="now" />
      <div style={{ padding: '16px', display: 'flex', flexDirection: 'column', gap: '10px' }}>
        <div style={{ fontSize: '13px', fontWeight: '600' }}>Waiting for you</div>
        <div style={{ background: 'var(--a-raise)', borderRadius: '10px', padding: '12px' }}>
          <div style={{ fontWeight: '500' }}>Claude Code · api</div>
          <div style={{ fontSize: '12px', color: 'var(--a-text2)', marginTop: '2px' }}>wants to run a command</div>
          <div
            style={{
              marginTop: '6px',
              fontFamily: 'ui-monospace, Menlo, monospace',
              fontSize: '12px',
              overflowWrap: 'anywhere',
            }}
          >
            npm run db:migrate -- --env staging
          </div>
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px', marginTop: '10px' }}>
            <span style={{ fontSize: '12px', color: 'var(--a-text2)', flex: '1' }}>Answer in terminal</span>
            <span style={secondaryButton}>Deny</span>
            <span
              style={{
                ...secondaryButton,
                background: 'var(--a-primary)',
                color: 'var(--a-primaryLabel)',
              }}
            >
              Allow
            </span>
          </div>
        </div>
        <div style={{ fontSize: '11px', color: 'var(--a-text3)' }}>
          Keel never allows anything by itself. Without an answer, the agent asks in its terminal.
        </div>
        <div style={{ display: 'flex', alignItems: 'baseline', gap: '8px', marginTop: '6px' }}>
          <span style={{ fontSize: '13px', fontWeight: '600', flex: '1' }}>Your accounts</span>
          <span style={{ fontSize: '12px', color: 'var(--a-text3)' }}>2 need you · 1 working</span>
        </div>
        <div style={{ background: 'var(--a-raise)', borderRadius: '10px', overflow: 'hidden' }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px', padding: '10px 12px 6px' }}>
            <span style={{ width: '8px', height: '8px', borderRadius: '999px', background: '#5B9DFF' }}></span>
            <span style={{ fontWeight: '500' }}>Claude · Work</span>
          </div>
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              gap: '10px',
              padding: '10px 12px',
              borderTop: '1px solid var(--a-line)',
              background: 'color-mix(in srgb, var(--a-warn) 12%, transparent)',
            }}
          >
            <span style={statusDot('var(--a-warn)')}></span>
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontWeight: '500' }}>
                Fix login redirect
                <span style={{ color: 'var(--a-warnText)', fontWeight: '400' }}> · Asking you a question</span>
              </div>
              <div style={{ fontSize: '12px', color: 'var(--a-text2)' }}>orbit · feat/login · 2 h 5 m</div>
            </div>
            <span style={{ ...secondaryButton, background: 'var(--a-primary)', color: 'var(--a-primaryLabel)' }}>
              Jump
            </span>
          </div>
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              gap: '10px',
              padding: '10px 12px',
              borderTop: '1px solid var(--a-line)',
            }}
          >
            <span style={statusDot('var(--a-warn)')}></span>
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontWeight: '500' }}>
                Retry payments<span style={{ color: 'var(--a-warnText)', fontWeight: '400' }}> · Needs you</span>
              </div>
              <div style={{ fontSize: '12px', color: 'var(--a-text2)' }}>api · main · 12 m</div>
            </div>
            <span style={{ fontSize: '12px', color: 'var(--a-text2)' }}>21% context</span>
          </div>
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              gap: '10px',
              padding: '10px 12px',
              borderTop: '1px solid var(--a-line)',
            }}
          >
            <span style={statusDot('var(--a-good)')}></span>
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontWeight: '500' }}>
                Build search index<span style={{ color: 'var(--a-text3)', fontWeight: '400' }}> · Working</span>
              </div>
              <div style={{ fontSize: '12px', color: 'var(--a-warnText)' }}>1 subagent may be stuck · 14 min</div>
            </div>
            <span style={{ fontSize: '12px', color: 'var(--a-text2)' }}>48% context</span>
          </div>
        </div>
      </div>
    </>
  );
}

export function CleanupMockup() {
  return (
    <>
      <PanelHeader />
      <PanelTabs active="cleanup" />
      <div style={{ padding: '16px' }}>
        <div style={{ display: 'flex', alignItems: 'baseline', gap: '6px' }}>
          <span style={{ fontSize: '28px', fontWeight: '600', letterSpacing: '-0.02em' }}>52 GB</span>
          <span style={{ color: 'var(--a-text2)' }}>in 6 old worktrees</span>
        </div>
        <div style={{ fontSize: '12px', color: 'var(--a-text3)', marginTop: '2px' }}>
          3 repos in ~/code · scanned 2 min ago
        </div>
        <div style={{ fontSize: '13px', fontWeight: '600', margin: '18px 0 10px' }}>Old worktrees</div>
        <div style={{ background: 'var(--a-raise)', borderRadius: '10px', padding: '4px 0' }}>
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              gap: '12px',
              padding: '8px 12px',
              borderBottom: '1px solid var(--a-line)',
            }}
          >
            <span
              style={{
                width: '16px',
                height: '16px',
                borderRadius: '5px',
                background: 'var(--a-text)',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
              }}
            >
              <svg aria-hidden="true" width="10" height="10" viewBox="0 0 12 12">
                <path
                  d="M2.5 6.2l2.3 2.3 4.7-5"
                  fill="none"
                  stroke="var(--a-bg)"
                  strokeWidth="1.8"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                ></path>
              </svg>
            </span>
            <span style={{ flex: '1', fontWeight: '500' }}>Select all</span>
            <span style={{ fontSize: '12px', color: 'var(--a-text3)' }}>6 of 6 selected</span>
          </div>
          <div style={{ display: 'flex', alignItems: 'center', gap: '12px', padding: '8px 12px' }}>
            <span
              style={{
                width: '16px',
                height: '16px',
                borderRadius: '5px',
                background: 'var(--a-text)',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
              }}
            >
              <svg aria-hidden="true" width="10" height="10" viewBox="0 0 12 12">
                <path
                  d="M2.5 6.2l2.3 2.3 4.7-5"
                  fill="none"
                  stroke="var(--a-bg)"
                  strokeWidth="1.8"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                ></path>
              </svg>
            </span>
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontFamily: 'ui-monospace, Menlo, monospace', fontSize: '12px' }}>deps/api-client</div>
              <div style={{ fontSize: '11px', color: 'var(--a-text3)' }}>orbit · Untouched for 18 days</div>
            </div>
            <span style={{ fontWeight: '600' }}>8.8 GB</span>
          </div>
          <div style={{ display: 'flex', alignItems: 'center', gap: '12px', padding: '8px 12px' }}>
            <span
              style={{
                width: '16px',
                height: '16px',
                borderRadius: '5px',
                background: 'var(--a-text)',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
              }}
            >
              <svg aria-hidden="true" width="10" height="10" viewBox="0 0 12 12">
                <path
                  d="M2.5 6.2l2.3 2.3 4.7-5"
                  fill="none"
                  stroke="var(--a-bg)"
                  strokeWidth="1.8"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                ></path>
              </svg>
            </span>
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontFamily: 'ui-monospace, Menlo, monospace', fontSize: '12px' }}>deps/ajv-8.20</div>
              <div style={{ fontSize: '11px', color: 'var(--a-text3)' }}>orbit · Untouched for 18 days</div>
            </div>
            <span style={{ fontWeight: '600' }}>9.4 GB</span>
          </div>
          <div style={{ display: 'flex', alignItems: 'center', gap: '12px', padding: '8px 12px' }}>
            <span
              style={{
                width: '16px',
                height: '16px',
                borderRadius: '5px',
                background: 'var(--a-text)',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
              }}
            >
              <svg aria-hidden="true" width="10" height="10" viewBox="0 0 12 12">
                <path
                  d="M2.5 6.2l2.3 2.3 4.7-5"
                  fill="none"
                  stroke="var(--a-bg)"
                  strokeWidth="1.8"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                ></path>
              </svg>
            </span>
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontFamily: 'ui-monospace, Menlo, monospace', fontSize: '12px' }}>feat/onboarding</div>
              <div style={{ fontSize: '11px', color: 'var(--a-text3)' }}>orbit · Merged and untouched for 9 days</div>
            </div>
            <span style={{ fontWeight: '600' }}>9.3 GB</span>
          </div>
          <div style={{ display: 'flex', alignItems: 'center', gap: '12px', padding: '8px 12px' }}>
            <span
              style={{
                width: '16px',
                height: '16px',
                borderRadius: '5px',
                background: 'var(--a-text)',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
              }}
            >
              <svg aria-hidden="true" width="10" height="10" viewBox="0 0 12 12">
                <path
                  d="M2.5 6.2l2.3 2.3 4.7-5"
                  fill="none"
                  stroke="var(--a-bg)"
                  strokeWidth="1.8"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                ></path>
              </svg>
            </span>
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontFamily: 'ui-monospace, Menlo, monospace', fontSize: '12px' }}>deps/axios-1.20</div>
              <div style={{ fontSize: '11px', color: 'var(--a-text3)' }}>api · Untouched for 18 days</div>
            </div>
            <span style={{ fontWeight: '600' }}>9.1 GB</span>
          </div>
        </div>
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            gap: '10px',
            marginTop: '10px',
            padding: '10px 12px',
            background: 'var(--a-raise)',
            borderRadius: '10px',
          }}
        >
          <svg
            aria-hidden="true"
            width="14"
            height="14"
            viewBox="0 0 24 24"
            fill="none"
            stroke="var(--a-text2)"
            strokeWidth="2"
            strokeLinecap="round"
            strokeLinejoin="round"
          >
            <rect x="5" y="11" width="14" height="10" rx="2"></rect>
            <path d="M8 11V8a4 4 0 0 1 8 0v3"></path>
          </svg>
          <div style={{ flex: '1', minWidth: '0' }}>
            <div style={{ fontFamily: 'ui-monospace, Menlo, monospace', fontSize: '12px' }}>fix/payments-retry</div>
            <div style={{ fontSize: '11px', color: 'var(--a-text3)' }}>Kept safe: 1 — it has unsaved work</div>
          </div>
        </div>
        <div
          style={{
            marginTop: '14px',
            display: 'flex',
            background: 'var(--a-raise2)',
            borderRadius: '8px',
            padding: '2px',
            fontSize: '12px',
            fontWeight: '500',
          }}
        >
          <span
            style={{
              flex: '1',
              textAlign: 'center',
              padding: '5px',
              borderRadius: '6px',
              background: 'var(--a-segOn)',
            }}
          >
            Move to Trash
          </span>
          <span style={{ flex: '1', textAlign: 'center', padding: '5px', color: 'var(--a-text2)' }}>Delete for good</span>
        </div>
        <div
          style={{
            marginTop: '8px',
            background: 'var(--a-primary)',
            color: 'var(--a-primaryLabel)',
            borderRadius: '8px',
            padding: '10px',
            textAlign: 'center',
            fontWeight: '600',
          }}
        >
          Move 6 to Trash · 52 GB
        </div>
        <div
          style={{
            marginTop: '8px',
            background: 'var(--a-raise2)',
            borderRadius: '8px',
            padding: '10px',
            textAlign: 'center',
            fontWeight: '500',
          }}
        >
          Remove node_modules · 31 GB
        </div>
        <div
          style={{
            marginTop: '10px',
            textAlign: 'center',
            fontSize: '11px',
            color: 'var(--a-text3)',
          }}
        >
          Folders go to the Trash. Empty the Trash to free the space.
        </div>
      </div>
    </>
  );
}

/** The Skills tab: one collapsible section per kind with a count, Skills open with the Use everywhere switch. */
export function SkillsMockup() {
  const skills = [
    { name: 'write-tests', works: 'Works in: Claude Code (every account), Codex', on: true },
    { name: 'review-pr', works: 'Works in: only Claude Code (Work)', on: false },
    { name: 'deploy', works: 'Works in: only Codex', on: false },
  ];
  const others: { title: string; line: string; count: number; problem?: boolean }[] = [
    { title: 'Connected tools (MCP)', line: 'Apps and services your agents can call.', count: 6 },
    { title: 'Commands', line: 'Shortcuts you type to start a job, like /review.', count: 14 },
    { title: 'Sub-agents', line: 'Helper agents your main agent can hand work to.', count: 3 },
    { title: 'Hooks', line: 'Scripts that run at certain moments.', count: 5, problem: true },
    { title: 'Plugins', line: 'Bundles of skills and tools you installed.', count: 2 },
    { title: 'Instruction files', line: 'The notes each agent reads first (CLAUDE.md, AGENTS.md).', count: 3 },
  ];
  const chevron = (open: boolean) => (
    <svg
      aria-hidden="true"
      width="10"
      height="10"
      viewBox="0 0 10 10"
      style={{ flex: '0 0 auto', transform: open ? undefined : 'rotate(-90deg)', color: 'var(--a-text3)' }}
    >
      <path
        d="M2 3.5l3 3 3-3"
        fill="none"
        stroke="currentColor"
        strokeWidth="1.5"
        strokeLinecap="round"
        strokeLinejoin="round"
      ></path>
    </svg>
  );
  return (
    <>
      <PanelHeader />
      <PanelTabs active="skills" />
      <div style={{ padding: '16px', display: 'flex', flexDirection: 'column', gap: '8px' }}>
        <div style={{ display: 'flex', alignItems: 'baseline', gap: '12px' }}>
          <span style={{ fontSize: '15px', fontWeight: '600', flex: '1' }}>Skills</span>
          <span style={{ fontSize: '12px', color: 'var(--a-text2)' }}>Rescan</span>
          <span style={{ fontSize: '12px', color: 'var(--a-text2)' }}>Snapshot</span>
        </div>
        <div style={{ background: 'var(--a-raise)', borderRadius: '10px', overflow: 'hidden' }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: '10px', padding: '10px 12px' }}>
            {chevron(true)}
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontWeight: '500' }}>Skills</div>
              <div style={{ fontSize: '12px', color: 'var(--a-text2)' }}>
                Folders that teach an agent how to do one job.
              </div>
            </div>
            <span style={{ fontSize: '12px', color: 'var(--a-text2)' }}>23</span>
          </div>
          <div
            style={{
              padding: '6px 12px',
              borderTop: '1px solid var(--a-line)',
              fontSize: '12px',
              color: 'var(--a-text2)',
            }}
          >
            Use everywhere is on for 4 of 23 skills.
          </div>
          {skills.map((skill) => (
            <div
              key={skill.name}
              style={{
                display: 'flex',
                alignItems: 'center',
                gap: '12px',
                padding: '10px 12px',
                borderTop: '1px solid var(--a-line)',
              }}
            >
              <div style={{ flex: '1', minWidth: '0' }}>
                <div style={{ fontWeight: '500' }}>{skill.name}</div>
                <div style={{ fontSize: '12px', color: 'var(--a-text2)' }}>{skill.works}</div>
              </div>
              <span style={{ fontSize: '11px', color: 'var(--a-text3)' }}>Use everywhere</span>
              <span
                style={{
                  width: '36px',
                  height: '22px',
                  borderRadius: '999px',
                  background: skill.on ? 'var(--a-good)' : 'var(--a-switchOff)',
                  display: 'flex',
                  justifyContent: skill.on ? 'flex-end' : 'flex-start',
                  padding: '2px',
                  boxSizing: 'border-box',
                  flex: '0 0 auto',
                }}
              >
                <span
                  style={{
                    width: '18px',
                    height: '18px',
                    borderRadius: '999px',
                    background: '#FFFFFF',
                    boxShadow: '0 1px 2px rgba(0, 0, 0, 0.25)',
                  }}
                ></span>
              </span>
            </div>
          ))}
          <div
            style={{
              padding: '8px 12px',
              borderTop: '1px solid var(--a-line)',
              fontSize: '12px',
              color: 'var(--a-text2)',
            }}
          >
            Show all 23
          </div>
        </div>
        {others.map((o) => (
          <div
            key={o.title}
            style={{
              background: 'var(--a-raise)',
              borderRadius: '10px',
              display: 'flex',
              alignItems: 'center',
              gap: '10px',
              padding: '10px 12px',
            }}
          >
            {chevron(false)}
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontWeight: '500' }}>
                {o.title}
                {o.problem ? (
                  <span
                    style={{
                      marginLeft: '8px',
                      padding: '1px 7px',
                      borderRadius: '999px',
                      background: 'var(--a-raise2)',
                      color: 'var(--a-warnText)',
                      fontSize: '11px',
                      fontWeight: '500',
                    }}
                  >
                    Needs a look
                  </span>
                ) : null}
              </div>
              <div style={{ fontSize: '12px', color: 'var(--a-text2)' }}>{o.line}</div>
            </div>
            <span style={{ fontSize: '12px', color: 'var(--a-text2)' }}>{o.count}</span>
          </div>
        ))}
      </div>
    </>
  );
}

export function AwakeMockup() {
  return (
    <>
      <PanelHeader />
      <PanelTabs active="now" />
      <div style={{ padding: '16px 16px 0' }}>
        <div style={{ background: 'var(--a-raise)', borderRadius: '10px', padding: '12px' }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px' }}>
            <span style={{ fontWeight: '500', flex: '1' }}>Lid check</span>
            <span style={{ fontSize: '12px', fontWeight: '500', color: 'var(--a-goodText)' }}>Passed</span>
          </div>
          <div style={{ fontSize: '12px', color: 'var(--a-text2)', marginTop: '2px' }}>
            Lid closed 1 h 20 min. Your Mac stayed awake and Claude Code in orbit kept working.
          </div>
        </div>
      </div>
      <div style={{ padding: '16px' }}>
        <div style={{ fontSize: '13px', fontWeight: '600', marginBottom: '10px' }}>Lid-closed mode</div>
        <div style={{ background: 'var(--a-raise)', borderRadius: '10px', overflow: 'hidden' }}>
          <div style={{ padding: '12px', display: 'flex', gap: '12px', alignItems: 'center' }}>
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontWeight: '500' }}>Keep running with the lid closed</div>
              <div style={{ fontSize: '12px', color: 'var(--a-text3)' }}>Asks for your password when a run starts</div>
            </div>
            <span
              style={{
                width: '36px',
                height: '22px',
                borderRadius: '999px',
                background: 'var(--a-good)',
                display: 'flex',
                justifyContent: 'flex-end',
                padding: '2px',
                boxSizing: 'border-box',
              }}
            >
              <span
                style={{
                  width: '18px',
                  height: '18px',
                  borderRadius: '999px',
                  background: '#FFFFFF',
                }}
              ></span>
            </span>
          </div>
          <div
            style={{
              padding: '12px',
              borderTop: '1px solid var(--a-line)',
              display: 'flex',
              justifyContent: 'space-between',
              gap: '12px',
            }}
          >
            <span>Longest run</span>
            <span style={{ color: 'var(--a-text2)' }}>4 hours</span>
          </div>
          <div
            style={{
              padding: '12px',
              borderTop: '1px solid var(--a-line)',
              display: 'flex',
              justifyContent: 'space-between',
              gap: '12px',
            }}
          >
            <span>Let the Mac sleep below</span>
            <span style={{ color: 'var(--a-text2)' }}>25%</span>
          </div>
        </div>
      </div>
      <div
        style={{
          borderTop: '1px solid var(--a-line)',
          padding: '12px 16px 6px',
          display: 'flex',
          alignItems: 'center',
          gap: '12px',
        }}
      >
        <svg
          aria-hidden="true"
          width="18"
          height="18"
          viewBox="0 0 24 24"
          fill="none"
          stroke="var(--a-good)"
          strokeWidth="1.7"
          strokeLinecap="round"
        >
          <rect x="4" y="5" width="16" height="11" rx="1.5"></rect>
          <path d="M2 19h20"></path>
        </svg>
        <div style={{ flex: '1', minWidth: '0' }}>
          <div style={{ fontWeight: '500' }}>Agent Awake</div>
          <div style={{ fontSize: '11px', color: 'var(--a-text3)' }}>
            Keeping your Mac awake with the lid closed until 2:30 am · stops at 25% battery
          </div>
        </div>
        <span
          style={{
            width: '36px',
            height: '22px',
            borderRadius: '999px',
            background: 'var(--a-good)',
            display: 'flex',
            justifyContent: 'flex-end',
            padding: '2px',
            boxSizing: 'border-box',
          }}
        >
          <span style={{ width: '18px', height: '18px', borderRadius: '999px', background: '#FFFFFF' }}></span>
        </span>
      </div>
    </>
  );
}
