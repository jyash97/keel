// FeatureMockups.tsx: the small illustrations next to each feature, drawn as the Keel panel (the `--a-*`
// colours are the app's own palette). They are decorative: Features wraps each in an element that carries the
// text description from lib/content/features.ts. One illustration per feature id.
import { PanelHeader } from '@/components/PanelHeader';
import { PanelTabs } from '@/components/PanelTabs';

export function MemoryMockup() {
  return (
    <>
      <PanelHeader />
      <PanelTabs active="memory" />
      <div style={{ padding: '16px' }}>
        <div style={{ fontSize: '13px', fontWeight: '600', margin: '0 0 10px' }}>AI apps</div>
        <div style={{ background: 'var(--a-raise)', borderRadius: '10px', overflow: 'hidden' }}>
          <div style={{ padding: '10px 12px', display: 'flex', gap: '10px', alignItems: 'flex-start' }}>
            <svg
              aria-hidden="true"
              width="10"
              height="10"
              viewBox="0 0 10 10"
              style={{ marginTop: '4px', flex: '0 0 auto' }}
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
            <span
              style={{
                width: '7px',
                height: '7px',
                marginTop: '5px',
                borderRadius: '999px',
                background: 'var(--a-agents)',
                flex: '0 0 auto',
              }}
            ></span>
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontWeight: '500' }}>Codex helper</div>
              <div style={{ fontSize: '12px', color: 'var(--a-text3)' }}>Shared by 1 Codex session · 1 open thread</div>
              <div style={{ fontSize: '12px', color: 'var(--a-text3)' }}>
                Helper 321 MB · 3 dev servers 9.6 GB (quiet for 3 h)
              </div>
              <div style={{ fontSize: '12px', fontWeight: '500', marginTop: '6px' }}>
                Stop 3 idle dev servers · 9.6 GB
              </div>
            </div>
            <span style={{ fontWeight: '600' }}>9.9 GB</span>
          </div>
          <div
            style={{
              borderTop: '1px solid var(--a-line)',
              padding: '10px 12px 10px 40px',
              display: 'flex',
              gap: '10px',
              alignItems: 'center',
            }}
          >
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontWeight: '500' }}>Dev server · :3241</div>
              <div
                style={{
                  fontSize: '11px',
                  color: 'var(--a-text2)',
                  fontFamily: 'ui-monospace, Menlo, monospace',
                }}
              >
                ~/code/orbit
              </div>
              <div style={{ fontSize: '12px', color: 'var(--a-text3)' }}>3.3 GB · 3 processes · quiet for 3 h</div>
              <div style={{ fontSize: '12px', color: 'var(--a-text3)' }}>Started by Codex in orbit · Fix login</div>
            </div>
            <svg
              aria-hidden="true"
              width="16"
              height="16"
              viewBox="0 0 24 24"
              fill="none"
              stroke="var(--a-text2)"
              strokeWidth="1.7"
            >
              <circle cx="12" cy="12" r="9"></circle>
              <rect x="9" y="9" width="6" height="6" rx="1" fill="var(--a-text2)" stroke="none"></rect>
            </svg>
          </div>
          <div
            style={{
              borderTop: '1px solid var(--a-line)',
              padding: '10px 12px 10px 40px',
              display: 'flex',
              gap: '10px',
              alignItems: 'center',
            }}
          >
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontWeight: '500' }}>Dev server · :3242</div>
              <div
                style={{
                  fontSize: '11px',
                  color: 'var(--a-text2)',
                  fontFamily: 'ui-monospace, Menlo, monospace',
                }}
              >
                ~/code/orbit-pr-482
              </div>
              <div style={{ fontSize: '12px', color: 'var(--a-text3)' }}>3.2 GB · 3 processes · quiet for 3 h</div>
            </div>
            <svg
              aria-hidden="true"
              width="16"
              height="16"
              viewBox="0 0 24 24"
              fill="none"
              stroke="var(--a-text2)"
              strokeWidth="1.7"
            >
              <circle cx="12" cy="12" r="9"></circle>
              <rect x="9" y="9" width="6" height="6" rx="1" fill="var(--a-text2)" stroke="none"></rect>
            </svg>
          </div>
          <div
            style={{
              borderTop: '1px solid var(--a-line)',
              padding: '10px 12px 10px 40px',
              display: 'flex',
              gap: '10px',
              alignItems: 'center',
            }}
          >
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontWeight: '500' }}>Package install</div>
              <div
                style={{
                  fontSize: '11px',
                  color: 'var(--a-text2)',
                  fontFamily: 'ui-monospace, Menlo, monospace',
                }}
              >
                ~/code/api
              </div>
              <div style={{ fontSize: '12px', color: 'var(--a-warnText)' }}>
                Possibly stuck · no CPU or network for 4 h
              </div>
            </div>
            <svg
              aria-hidden="true"
              width="16"
              height="16"
              viewBox="0 0 24 24"
              fill="none"
              stroke="var(--a-text2)"
              strokeWidth="1.7"
            >
              <circle cx="12" cy="12" r="9"></circle>
              <rect x="9" y="9" width="6" height="6" rx="1" fill="var(--a-text2)" stroke="none"></rect>
            </svg>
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
          stroke="var(--a-text2)"
          strokeWidth="1.7"
          strokeLinecap="round"
        >
          <rect x="4" y="5" width="16" height="11" rx="1.5"></rect>
          <path d="M2 19h20"></path>
        </svg>
        <div style={{ flex: '1' }}>
          <div style={{ fontWeight: '500' }}>Agent Awake</div>
          <div style={{ fontSize: '11px', color: 'var(--a-text3)' }}>Agent Awake is off</div>
        </div>
        <span
          style={{
            width: '36px',
            height: '22px',
            borderRadius: '999px',
            background: 'var(--a-switchOff)',
            display: 'flex',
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
              boxShadow: '0 1px 2px rgba(0, 0, 0, 0.25)',
            }}
          ></span>
        </span>
      </div>
    </>
  );
}

/** The memory pause: the Now tab while memory is very tight (agents held, commands frozen). */
export function MemoryPauseMockup() {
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
              <div style={{ fontWeight: '500' }}>Agents paused · memory is very tight</div>
              <div style={{ fontSize: '12px', color: 'var(--a-text2)' }}>
                They carry on by themselves when memory frees up.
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

export function SessionsMockup() {
  return (
    <>
      <PanelHeader />
      <PanelTabs active="now" />
      <div style={{ padding: '16px', display: 'flex', flexDirection: 'column', gap: '10px' }}>
        <div style={{ fontSize: '13px', fontWeight: '600' }}>Usage limits</div>
        <div
          style={{
            background: 'var(--a-raise)',
            borderRadius: '10px',
            padding: '12px',
            display: 'flex',
            flexDirection: 'column',
            gap: '12px',
          }}
        >
          <div>
            <div style={{ display: 'flex', justifyContent: 'space-between', gap: '8px' }}>
              <span style={{ fontWeight: '500' }}>Claude · Work</span>
              <span style={{ fontSize: '12px', color: 'var(--a-text2)' }}>5-hour resets 2:30 pm</span>
            </div>
            <div style={{ display: 'flex', alignItems: 'center', gap: '10px', marginTop: '7px' }}>
              <div
                style={{
                  flex: '1',
                  height: '6px',
                  borderRadius: '9px',
                  background: 'var(--a-track)',
                }}
              >
                <div
                  style={{
                    width: '42%',
                    height: '6px',
                    borderRadius: '9px',
                    background: 'var(--a-text2)',
                  }}
                ></div>
              </div>
              <span style={{ fontSize: '12px', width: '32px', textAlign: 'right' }}>42%</span>
            </div>
          </div>
          <div>
            <div style={{ display: 'flex', justifyContent: 'space-between', gap: '8px' }}>
              <span style={{ fontWeight: '500' }}>Codex · weekly</span>
              <span style={{ fontSize: '12px', color: 'var(--a-goodText)', fontWeight: '500' }}>
                Reset early · today 4:40 pm
              </span>
            </div>
            <div style={{ display: 'flex', alignItems: 'center', gap: '10px', marginTop: '7px' }}>
              <div
                style={{
                  flex: '1',
                  height: '6px',
                  borderRadius: '9px',
                  background: 'var(--a-track)',
                }}
              >
                <div
                  style={{
                    width: '4%',
                    height: '6px',
                    borderRadius: '9px',
                    background: 'var(--a-text2)',
                  }}
                ></div>
              </div>
              <span style={{ fontSize: '12px', width: '32px', textAlign: 'right' }}>4%</span>
            </div>
          </div>
        </div>
        <div style={{ fontSize: '13px', fontWeight: '600', marginTop: '6px' }}>Sessions</div>
        <div style={{ background: 'var(--a-raise)', borderRadius: '10px', overflow: 'hidden' }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: '10px', padding: '10px 12px' }}>
            <span
              style={{
                width: '8px',
                height: '8px',
                borderRadius: '999px',
                background: 'var(--a-warn)',
                flex: '0 0 auto',
              }}
            ></span>
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontWeight: '500' }}>
                Fix login redirect<span style={{ color: 'var(--a-warnText)' }}> · Needs you</span>
              </div>
              <div style={{ fontSize: '12px', color: 'var(--a-text2)' }}>
                orbit · Claude Code · iTerm2 · feat/login · 2 h 5 m · 38% context
              </div>
            </div>
            <span
              style={{
                background: 'var(--a-raise2)',
                borderRadius: '7px',
                padding: '4px 10px',
                fontSize: '12px',
                fontWeight: '500',
              }}
            >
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
            <span
              style={{
                width: '8px',
                height: '8px',
                borderRadius: '999px',
                background: 'var(--a-good)',
                flex: '0 0 auto',
              }}
            ></span>
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontWeight: '500' }}>
                Retry payments<span style={{ color: 'var(--a-text3)', fontWeight: '400' }}> · Working</span>
              </div>
              <div style={{ fontSize: '12px', color: 'var(--a-text2)' }}>
                api · Codex · Terminal · main · 12 m · 21% context
              </div>
            </div>
            <span
              style={{
                background: 'var(--a-raise2)',
                borderRadius: '7px',
                padding: '4px 10px',
                fontSize: '12px',
                fontWeight: '500',
              }}
            >
              Jump
            </span>
          </div>
        </div>
      </div>
    </>
  );
}

export function LimitsMockup() {
  return (
    <>
      <PanelHeader />
      <PanelTabs active="now" />
      <div style={{ padding: '16px', display: 'flex', flexDirection: 'column', gap: '10px' }}>
        <div style={{ fontSize: '13px', fontWeight: '600' }}>Paused near a limit</div>
        <div style={{ background: 'var(--a-raise)', borderRadius: '10px', overflow: 'hidden' }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: '10px', padding: '10px 12px' }}>
            <span
              style={{
                width: '8px',
                height: '8px',
                borderRadius: '999px',
                background: 'var(--a-warn)',
                flex: '0 0 auto',
              }}
            ></span>
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontWeight: '500' }}>Claude · Work</div>
              <div style={{ fontSize: '12px', color: 'var(--a-warnText)', fontWeight: '500' }}>
                5-hour at 91%, back at 2:30 pm
              </div>
            </div>
            <span
              style={{
                background: 'var(--a-raise2)',
                borderRadius: '7px',
                padding: '4px 10px',
                fontSize: '12px',
                fontWeight: '500',
              }}
            >
              Resume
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
            <span
              style={{
                width: '8px',
                height: '8px',
                borderRadius: '999px',
                background: 'var(--a-warn)',
                flex: '0 0 auto',
              }}
            ></span>
            <div style={{ flex: '1', minWidth: '0' }}>
              <div style={{ fontWeight: '500' }}>Codex · api</div>
              <div style={{ fontSize: '12px', color: 'var(--a-warnText)', fontWeight: '500' }}>2.1M of 2M tokens</div>
            </div>
            <span
              style={{
                background: 'var(--a-raise2)',
                borderRadius: '7px',
                padding: '4px 10px',
                fontSize: '12px',
                fontWeight: '500',
              }}
            >
              Resume
            </span>
          </div>
        </div>
        <div style={{ fontSize: '11px', color: 'var(--a-text3)' }}>
          After Resume, send the agent a message to continue.
        </div>
        <div style={{ fontSize: '13px', fontWeight: '600', marginTop: '6px' }}>Usage limits</div>
        <div style={{ background: 'var(--a-raise)', borderRadius: '10px', padding: '12px' }}>
          <div style={{ display: 'flex', justifyContent: 'space-between', gap: '8px' }}>
            <span style={{ fontWeight: '500' }}>Claude · Work</span>
            <span style={{ fontSize: '12px', color: 'var(--a-text2)' }}>5-hour resets 2:30 pm</span>
          </div>
          <div
            style={{
              position: 'relative',
              display: 'flex',
              alignItems: 'center',
              gap: '10px',
              marginTop: '7px',
            }}
          >
            <div
              style={{
                position: 'relative',
                flex: '1',
                height: '6px',
                borderRadius: '9px',
                background: 'var(--a-track)',
              }}
            >
              <div
                style={{
                  width: '91%',
                  height: '6px',
                  borderRadius: '9px',
                  background: 'var(--a-warn)',
                }}
              ></div>
              <span
                style={{
                  position: 'absolute',
                  left: '90%',
                  top: '-3px',
                  width: '2px',
                  height: '12px',
                  borderRadius: '2px',
                  background: 'var(--a-text)',
                }}
              ></span>
            </div>
            <span style={{ fontSize: '12px', width: '32px', textAlign: 'right' }}>91%</span>
          </div>
        </div>
        <div style={{ fontSize: '13px', fontWeight: '600', marginTop: '6px' }}>In the terminal</div>
        <div
          style={{
            background: '#0C0D0F',
            color: '#E6E7EA',
            borderRadius: '10px',
            padding: '10px 12px',
            fontFamily: 'ui-monospace, Menlo, monospace',
            fontSize: '11px',
            lineHeight: '1.55',
          }}
        >
          <div style={{ color: '#B5B8C0' }}>⏺ Update src/auth/session.ts (+12 −4)</div>
          <div style={{ color: '#E0A93A' }}>
            Keel paused Claude Code (Work): the 5-hour limit is at 91%. Resume in Keel or wait until 2:30 pm, then send
            a message to continue.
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
            Delete for good
          </span>
          <span style={{ flex: '1', textAlign: 'center', padding: '5px', color: 'var(--a-text2)' }}>Move to Trash</span>
        </div>
        <div
          style={{
            marginTop: '8px',
            background: 'var(--a-crit)',
            color: '#fff',
            borderRadius: '8px',
            padding: '10px',
            textAlign: 'center',
            fontWeight: '600',
          }}
        >
          Delete 6 · 52 GB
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
          node_modules folders go to the Trash.
        </div>
      </div>
    </>
  );
}

/** The Skills tab: skills from every agent in one list, with the Use everywhere switch. */
export function SkillsMockup() {
  const skills = [
    { name: 'write-tests', works: 'Works in: Claude Code (every account), Codex', on: true },
    { name: 'review-pr', works: 'Works in: only Claude Code (Work)', on: false },
    { name: 'deploy', works: 'Works in: only Codex', on: false },
  ];
  return (
    <>
      <PanelHeader />
      <PanelTabs active="skills" />
      <div style={{ padding: '16px', display: 'flex', flexDirection: 'column', gap: '10px' }}>
        <div style={{ display: 'flex', alignItems: 'baseline', gap: '12px' }}>
          <span style={{ fontSize: '15px', fontWeight: '600', flex: '1' }}>Skills</span>
          <span style={{ fontSize: '12px', color: 'var(--a-text2)' }}>Rescan</span>
          <span style={{ fontSize: '12px', color: 'var(--a-text2)' }}>Snapshot</span>
        </div>
        <div style={{ fontSize: '12px', color: 'var(--a-text2)' }}>
          Instructions your agents can use, like 'how we write tests here'.
        </div>
        <div style={{ fontSize: '13px', fontWeight: '600', marginTop: '6px' }}>Your skills</div>
        <div style={{ background: 'var(--a-raise)', borderRadius: '10px', overflow: 'hidden' }}>
          {skills.map((skill, i) => (
            <div
              key={skill.name}
              style={{
                display: 'flex',
                alignItems: 'center',
                gap: '12px',
                padding: '10px 12px',
                borderTop: i === 0 ? 'none' : '1px solid var(--a-line)',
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
        </div>
      </div>
    </>
  );
}

export function AwakeMockup() {
  return (
    <>
      <div style={{ padding: '16px' }}>
        <div style={{ fontSize: '13px', fontWeight: '600', marginBottom: '10px' }}>Agent Awake</div>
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
            Keeping your Mac awake with the lid closed until 02:30 · stops at 25% battery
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
