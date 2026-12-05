// FeatureMockups.tsx: the illustration of each feature, drawn as the Keel panel (the `--a-*` colours are the app's
// own palette), each with a short story (about 4 s) that plays by itself when the feature comes into view, then
// rests finished. They are decoration: FeatureBlock wraps each in an element that carries the text description from
// lib/content/features.ts (`mockupLabel`), which describes the resting state, the one drawn without a script.
//
// Reading one: <S b="0 1"> is shown at beats 0 and 1 only, `r` is the resting state; `at` / `out` say which part of
// its beat it arrives / leaves in (`AFTER`: after the pointer's click); `beats([...])` gives a meter or a number its
// value per beat. FeaturePanel.tsx explains them; app/features.css turns them into motion.
// To change a story, change the `b` lists (when), the windows (where in the beat) and the values (what); when the
// beats start and how long they last is the timeline at the top of app/features.css.
import type { ReactNode } from 'react';
import {
  AFTER,
  beats,
  Count,
  Dot,
  PanelFoot,
  PanelHead,
  PanelTabBar,
  PERSONAL,
  Pointer,
  S,
  Swap,
  vars,
  win,
  WORK,
  type Beats,
  type Win,
} from './FeaturePanel';
import { KeelLogo } from '@/components/KeelLogo';

/** The Keel panel: its header and tabs (hidden on wide screens, where the stage draws one shared set), the body,
 * and the footer where a story needs it. `over` is drawn on top of the panel, in its coordinates. */
function Panel({ children, foot, over }: { children: ReactNode; foot?: boolean; over?: ReactNode }) {
  return (
    <div className="app fx-app">
      <div className="fx-chrome">
        <PanelHead />
        <PanelTabBar />
      </div>
      <div className="fx-body">{children}</div>
      {foot ? (
        <div className="fx-chrome fx-chrome-foot">
          <PanelFoot />
        </div>
      ) : null}
      {over}
    </div>
  );
}

const Chevron = ({ open }: { open?: boolean }) => (
  <svg className={open ? 'fx-chev' : 'fx-chev fx-chev-shut'} width="10" height="10" viewBox="0 0 10 10">
    <path
      d="M2 3.5l3 3 3-3"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.5"
      strokeLinecap="round"
      strokeLinejoin="round"
    />
  </svg>
);

const Check = ({ size = 10, color = 'var(--a-bg)' }: { size?: number; color?: string }) => (
  <svg width={size} height={size} viewBox="0 0 12 12">
    <path
      d="M2.5 6.2l2.3 2.3 4.7-5"
      fill="none"
      stroke={color}
      strokeWidth="1.8"
      strokeLinecap="round"
      strokeLinejoin="round"
    />
  </svg>
);

/** A switch; `on` lists the beats where it is on (the thumb slides, the track turns green), `at` when it flips. */
const Switch = ({ on, at }: { on: string; at?: Win }) => (
  <span className="m-switch">
    <S b={on} className="m-switch-on" at={at} />
    <S b={on} className="m-thumb fx-keep" from={{ x: -14 }} at={at} />
  </span>
);

/** One meter line of an account card: the number first, the window, the bar with the pause tick, the reset. */
function Meter({
  v,
  window,
  reset,
  warn = '',
  plain = 'r 0 1 2 3',
  tick,
}: {
  v: Beats;
  window: string;
  reset: string;
  /** Beats where it is in the warning colour, and where not. */
  warn?: string;
  plain?: string;
  /** Beats where the pause tick at 90% shows. */
  tick?: string;
}) {
  return (
    <div className="fx-meter fxv" style={beats(v)}>
      <Swap className="fx-pct">
        <S b={plain} out={[0.42, 0.3]}>
          <Count unit="%" />
        </S>
        {warn ? (
          <S b={warn} className="m-warnText" at={[0.42, 0.36]}>
            <Count unit="%" />
          </S>
        ) : null}
      </Swap>
      <span className="fx-win">{window}</span>
      <span className="fx-bar">
        <span className="fx-track">
          <span className="fx-fill">{warn ? <S b={warn} className="fx-fill-warn" at={[0.42, 0.36]} /> : null}</span>
        </span>
        {tick ? <S b={tick} className="fx-tick" from={{ sy: 0 }} at={[0.3, 0.6]} /> : null}
      </span>
      <span className="fx-reset">{reset}</span>
    </div>
  );
}

/** The daily usage chart's sample: points of the weekly limit used each day, oldest first (null: not read). */
const usageDays: { letter: string; points: number | null; hit5h?: boolean }[] = [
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
  { letter: 'T', points: 9 },
];
/** The top of the chart's scale and the even-pace line, in points; the plot's height in px. */
const usageMax = 20;
const usagePace = 7;
const usagePlot = 48;
const barHeight = (points: number) => `${Math.max((points / usageMax) * usagePlot, 2)}px`;

/** Limits. Story: a calm morning (low, grey), Pause at 90% goes on and its tick appears, the work fills the
 * meters (they count up and turn amber), the 5-hour meter reaches the tick and the session pauses itself. */
export function LimitsMockup() {
  const today = usageDays[usageDays.length - 1].points ?? 0;
  return (
    <Panel>
      <div className="m-head">
        <span className="m-h">Your accounts</span>
        <Swap className="m-t3">
          <S b="0 1 2">1 working · 1 idle</S>
          <S b="r 3">1 paused · 1 idle</S>
        </Swap>
      </div>
      <div className="m-card">
        <div className="m-row fx-acct m-dl">
          <span className="fx-badge">W</span>
          <Dot color={WORK} />
          <span className="m-b">Claude · Work</span>
        </div>
        <div className="fx-meters">
          <Meter
            v={[12, 12, 86, 90, 90]}
            window="5-hour"
            reset="resets 2:30 pm"
            plain="0 1"
            warn="r 2 3"
            tick="r 1 2 3"
          />
          <Meter v={[58, 58, 71, 71, 71]} window="week" reset="resets Sat" plain="0 1" warn="r 2 3" tick="r 1 2 3" />
          <div className="fx-menus m-t2">
            <Swap>
              <S b="0">Pause off ⌄</S>
              <S b="r 1 2 3">Pause at 90% ⌄</S>
            </Swap>
            <span className="m-t3">·</span>
            <span>Budget $5 a chat ⌄</span>
          </div>
        </div>
        <div className="fx-usage">
          <div className="m-head">
            <Swap className="fx-grow fx-usage-line">
              <S b="0 1" className="m-t2">
                58% of week used · on pace
              </S>
              <S b="r 2 3" className="m-warnText">
                71% of week used · at this pace you run out Thu around 3 pm
              </S>
            </Swap>
            <span className="m-t2 fx-nowrap">Last 14 days</span>
          </div>
          <div className="fx-chart" style={{ height: `${usagePlot + 8}px` }}>
            {usageDays.map((d, i) => {
              const isToday = i === usageDays.length - 1;
              return (
                <div key={i} className="fx-day">
                  {d.hit5h ? <i className="fx-hit5h" /> : null}
                  {d.points === null ? (
                    <i className="fx-bar-none" />
                  ) : isToday ? (
                    <i
                      className="fx-bar-day fx-today fxv"
                      style={{ ...beats([3, 3, today, today, today], { '--max': today }), height: barHeight(today) }}
                    />
                  ) : (
                    <i className="fx-bar-day" style={{ height: barHeight(d.points) }} />
                  )}
                </div>
              );
            })}
            <i className="fx-pace" style={{ bottom: `${(usagePace / usageMax) * usagePlot}px` }} />
          </div>
          <div className="fx-days m-t3">
            {usageDays.map((d, i) => (
              <span key={i}>{(usageDays.length - 1 - i) % 2 === 0 ? d.letter : ' '}</span>
            ))}
          </div>
        </div>
        <div className="m-row m-sep">
          <Swap className="m-lead">
            <S b="0 1 2">
              <Dot color="var(--a-good)" />
            </S>
            <S b="r 3">
              <Dot color="var(--a-warn)" />
            </S>
          </Swap>
          <div className="fx-grow">
            <div className="m-b">
              Retry payments
              <Swap className="m-st">
                <S b="0 1 2" className="m-t3">
                  {' '}
                  · Working
                </S>
                <S b="r 3" className="m-warnText">
                  {' '}
                  · Paused near limit
                </S>
              </Swap>
            </div>
            <Swap className="m-t2">
              <S b="0 1 2">api · main · 12 m</S>
              <S b="r 3">Paused at 90% · back 2:30 pm</S>
            </Swap>
          </div>
          <div className="m-right m-t2">
            <div>$3.10 of $5</div>
            <div className="m-t3">62% context</div>
          </div>
        </div>
      </div>
      <div className="m-t3 fx-note">
        Bars: the share of the weekly limit used each day. Today is outlined; the dashed line is an even pace.
      </div>
    </Panel>
  );
}

/** The same value at every beat. */
const same = (n: number): Beats => [n, n, n, n, n];

/** The accounts as the app colours them (Tk.profile in the app): Work blue, Personal purple. */
const accountSamples = [
  {
    name: 'Work',
    color: WORK,
    fiveHour: 41,
    week: 63,
    reset: 'resets 4:10 pm',
    current: 'r 0 1',
    move: [0, 0, 1, 1, 0],
  },
  {
    name: 'Personal',
    color: PERSONAL,
    fiveHour: 12,
    week: 30,
    reset: 'resets 6:40 pm',
    current: '2 3',
    move: [0, 0, -1, -1, 0],
  },
] as const;

const TerminalIcon = () => (
  <svg
    width="16"
    height="16"
    viewBox="0 0 24 24"
    fill="none"
    stroke="var(--a-text2)"
    strokeWidth="1.8"
    strokeLinecap="round"
    strokeLinejoin="round"
  >
    <rect x="3" y="4" width="18" height="16" rx="2.5" />
    <path d="M7 10l3 2.5L7 15M12.5 15H16" />
  </svg>
);

/** Accounts. Story: the Work pill opens the account list, Personal is picked, the list closes, the pill and the menu
 * bar take Personal's colour and its card moves to the top. */
export function AccountsMockup() {
  const menu = (
    <>
      <Pointer b="1" press="1" className="fx-at-pill" out={[0, 0.14]} />
      <S b="r 1" block className="fx-menu" from={{ y: -4, s: 0.97 }} at={AFTER} out={[0.62, 0.24]}>
        {accountSamples.map((a, i) => (
          <div key={a.name} className={i > 0 ? 'fx-menu-row m-sep' : 'fx-menu-row'}>
            {i > 0 ? <S b="2" className="fx-menu-hover" at={[0.26, 0.14]} /> : null}
            <Dot color={a.color} className="m-lead" />
            <div className="fx-grow">
              <div className="fx-menu-name">
                <span className="m-b">{a.name}</span>
                {i === 0 ? <span className="m-tag">Current</span> : null}
              </div>
              <div className="m-t3">Claude signed in · Codex signed in</div>
            </div>
            <TerminalIcon />
            {i > 0 ? (
              <Pointer b="2" press="2" from={{ x: -30, y: -34 }} at={[0.02, 0.36]} className="fx-at-row" />
            ) : null}
          </div>
        ))}
        <div className="fx-menu-note m-sep m-t3">
          Pick an account here. New terminals use it; open ones keep theirs.
        </div>
        <div className="fx-menu-more m-sep m-t2">Manage accounts…</div>
      </S>
    </>
  );
  return (
    <Panel over={menu}>
      <div className="m-head">
        <span className="m-h">Your accounts</span>
        <span className="m-t3">2 working</span>
      </div>
      <div className="fx-cards">
        {accountSamples.map((a) => (
          <div key={a.name} className="m-card fx-acard fxv" style={beats(a.move, win([0.62, 0.38]))}>
            <div className="fx-acard-head m-dl">
              <Dot color={a.color} />
              <span className="m-b">{`Claude · ${a.name}`}</span>
              <S b={a.current} className="m-tag" at={[0.72, 0.28]} out={[0.62, 0.2]}>
                Current
              </S>
            </div>
            <div className="fx-meters">
              <Meter v={same(a.fiveHour)} window="5-hour" reset={a.reset} tick="r 0 1 2 3" />
              <Meter v={same(a.week)} window="week" reset="resets Sat" tick="r 0 1 2 3" />
            </div>
          </div>
        ))}
      </div>
      <div className="m-t3 fx-note">Each account has its own sign-in, its own limits and its own colour.</div>
    </Panel>
  );
}

/** Needs you. Story: all calm; then a permission request arrives (a macOS notification, the session turns amber),
 * Allow is clicked in the notification, the session works again, and a stuck subagent is flagged. */
export function NeedsYouMockup() {
  return (
    <>
      <S b="r 1" block className="fx-notif" from={{ x: 28 }} at={[0, 0.6]} out={[0.6, 0.3]}>
        <span className="fx-notif-icon">
          <KeelLogo size={18} />
        </span>
        <div className="fx-grow">
          <div className="fx-notif-top">
            <span className="m-b">Claude Code in api</span>
            <span className="m-t3">now</span>
          </div>
          <div className="m-t2">wants to run a command</div>
          <div className="m-mono fx-notif-cmd">npm run db:migrate -- --env staging</div>
          <div className="fx-notif-acts">
            <span className="m-btn">Deny</span>
            <span className="m-btn m-btn-p fx-hit" data-press="2">
              Allow
              <Pointer b="2" press="2" />
            </span>
          </div>
        </div>
      </S>
      <Panel>
        <div className="m-h">Waiting for you</div>
        <Swap block className="fx-ask">
          <S b="0" block className="m-card fx-ask-calm m-t3">
            Nothing is waiting for you.
          </S>
          <S b="r 1" block className="m-card fx-ask-in" at={[0.3, 0.6]} out={[0.58, 0.24]}>
            <div className="m-b">Claude Code · api</div>
            <div className="m-t2">wants to run a command</div>
            <div className="m-mono fx-cmd">npm run db:migrate -- --env staging</div>
            <div className="fx-ask-acts">
              <span className="m-t2 fx-grow">Answer in terminal</span>
              <span className="m-btn">Deny</span>
              <span className="m-btn m-btn-p">Allow</span>
            </div>
          </S>
          <S b="2 3" block className="m-card fx-ask-in" at={[0.72, 0.28]}>
            <div className="fx-allowed m-b">
              <span className="fx-okdot">
                <Check size={9} color="#fff" />
              </span>
              Allowed from the notification
            </div>
            <div className="m-mono fx-cmd">npm run db:migrate -- --env staging</div>
            <div className="m-t2">Running in api · main</div>
          </S>
        </Swap>
        <div className="m-t3 fx-note">
          Keel never allows anything by itself. Without an answer, the agent asks in its terminal.
        </div>
        <div className="m-head fx-gap6">
          <span className="m-h">Your accounts</span>
          <Swap className="m-t3">
            <S b="0">3 working</S>
            <S b="r 1" out={[0.6, 0.2]}>
              2 need you · 1 working
            </S>
            <S b="2 3" at={[0.7, 0.3]}>
              1 needs you · 2 working
            </S>
          </Swap>
        </div>
        <div className="m-card">
          <div className="m-row fx-acct m-dl">
            <Dot color={WORK} />
            <span className="m-b">Claude · Work</span>
          </div>
          <div className="m-row m-sep">
            <S b="r 1 2 3" className="fx-rowwarn" />
            <Swap className="m-lead">
              <S b="0">
                <Dot color="var(--a-good)" />
              </S>
              <S b="r 1 2 3">
                <Dot color="var(--a-warn)" />
              </S>
            </Swap>
            <div className="fx-grow">
              <div className="m-b">
                Fix login redirect
                <Swap className="m-st">
                  <S b="0" className="m-t3">
                    {' '}
                    · Working
                  </S>
                  <S b="r 1 2 3" className="m-warnText">
                    {' '}
                    · Asking you a question
                  </S>
                </Swap>
              </div>
              <div className="m-t2">orbit · feat/login · 2 h 5 m</div>
            </div>
            <Swap>
              <S b="0" className="m-t2">
                40% context
              </S>
              <S b="r 1 2 3" className="m-btn m-btn-p">
                Jump
              </S>
            </Swap>
          </div>
          <div className="m-row m-sep">
            <Swap className="m-lead">
              <S b="0 2 3" at={[0.7, 0.3]}>
                <Dot color="var(--a-good)" />
              </S>
              <S b="r 1" out={[0.6, 0.2]}>
                <Dot color="var(--a-warn)" />
              </S>
            </Swap>
            <div className="fx-grow">
              <div className="m-b">
                Retry payments
                <Swap className="m-st">
                  <S b="0 2 3" className="m-t3" at={[0.7, 0.3]}>
                    {' '}
                    · Working
                  </S>
                  <S b="r 1" className="m-warnText" out={[0.6, 0.2]}>
                    {' '}
                    · Needs you
                  </S>
                </Swap>
              </div>
              <div className="m-t2">api · main · 12 m</div>
            </div>
            <span className="m-t2">21% context</span>
          </div>
          <div className="m-row m-sep">
            <Dot color="var(--a-good)" className="m-lead" />
            <div className="fx-grow">
              <div className="m-b">
                Build search index<span className="m-t3"> · Working</span>
              </div>
              <Swap className="m-t2">
                <S b="0 1 2">search · main · 48 m</S>
                <S b="r 3" className="m-warnText">
                  1 subagent may be stuck · 14 min
                </S>
              </Swap>
            </div>
            <span className="m-t2">48% context</span>
          </div>
        </div>
      </Panel>
    </>
  );
}

/** Memory. Story: memory fills up, turns tight (amber), then very tight (red): Keel holds the agents before their
 * next step and freezes what they started; memory frees up and they carry on by themselves. */
export function MemoryMockup() {
  return (
    <>
      <i className="fxs fx-layer fx-heat" />
      <Panel>
        <div className="m-head">
          <span className="m-h">Memory</span>
          <span className="m-t2 fxv" style={beats([18, 26, 30, 20, 30])}>
            <Count unit=" of 32 GB used" />
          </span>
        </div>
        <div className="fx-membar fxv" style={beats([18, 26, 30, 20, 30], { '--max': 32 })}>
          <span className="fx-track">
            <span className="fx-fill">
              <S b="1" className="fx-fill-warn" />
              <S b="r 2" className="fx-fill-crit" />
            </span>
          </span>
        </div>
        <div className="m-card">
          <Swap block className="fx-memstate">
            <S b="0" block className="m-row">
              <Dot color="var(--a-good)" className="m-lead" />
              <div className="fx-grow">
                <div className="m-b">Agents are working</div>
                <div className="m-t2">Keel holds them only if memory runs out.</div>
              </div>
            </S>
            <S b="1" block className="m-row">
              <Dot color="var(--a-warn)" className="m-lead" />
              <div className="fx-grow">
                <div className="m-b">Memory is getting tight</div>
                <div className="m-t2">Builds and tests keep starting. Keel is watching.</div>
              </div>
            </S>
            <S b="r 2" block className="m-row">
              <Dot color="var(--a-crit)" className="m-lead" />
              <div className="fx-grow">
                <div className="m-b">Agents paused</div>
                <div className="m-t2">Memory is very tight. They carry on by themselves when memory frees up.</div>
              </div>
              <span className="m-btn">Resume now</span>
            </S>
            <S b="3" block className="m-row">
              <Dot color="var(--a-good)" className="m-lead" />
              <div className="fx-grow">
                <div className="m-b">Agents carried on by themselves</div>
                <div className="m-t2">Memory freed up. Nothing was killed, nothing needs retyping.</div>
              </div>
            </S>
          </Swap>
          {['Retry payments', 'Build search index'].map((name) => (
            <div key={name} className="m-row m-sep fx-memrow m-dl">
              <Swap>
                <S b="0 1 3">
                  <Dot color="var(--a-good)" />
                </S>
                <S b="r 2">
                  <Dot color="var(--a-text3)" />
                </S>
              </Swap>
              <span className="m-b fx-grow">
                {name}
                <Swap className="m-st">
                  <S b="0 1 3" className="m-t3">
                    {' '}
                    · Working
                  </S>
                  <S b="r 2" className="m-t2">
                    {' '}
                    · On hold
                  </S>
                </Swap>
              </span>
            </div>
          ))}
          <Swap block className="m-sep fx-memfoot">
            <S b="0 1" className="m-t3">
              4 commands running: next build, vitest, tsc, eslint
            </S>
            <S b="r 2" className="m-critText m-b">
              2 working sessions are on hold. 4 commands frozen.
            </S>
            <S b="3" className="m-goodText m-b">
              2 sessions carried on. 4 commands continued.
            </S>
          </Swap>
        </div>
        <div className="m-card m-row">
          <div className="fx-grow">
            <div className="m-b">2.1 GB · 3 processes left running by agents</div>
            <div className="m-t2">Idle and no longer needed</div>
          </div>
          <span className="m-btn">Review</span>
        </div>
        <div className="m-t3 fx-note">Pausing stops agents adding to it; stopping what they left running frees it.</div>
      </Panel>
    </>
  );
}

/** Walk away. Story: Agent Awake is turned on in the footer, night falls and the lid closes while the agent keeps
 * working, then the lid opens to a Lid check that passed. */
export function AwakeMockup() {
  return (
    <>
      <i className="fxs fx-layer fx-night" />
      <Panel foot over={<Pointer b="1" press="1" className="fx-at-awake" out={[0, 0.14]} />}>
        <div className="m-card fx-lid">
          <svg className="fx-laptop" width="92" height="66" viewBox="0 0 92 66" aria-hidden="true">
            <g className="fx-lidpart fxv" style={beats([1, 1, 0.07, 1, 1], win([0.14, 0.6]))}>
              <rect
                x="12"
                y="6"
                width="68"
                height="46"
                rx="4"
                fill="var(--a-raise2)"
                stroke="var(--a-text3)"
                strokeWidth="1.5"
              />
              <rect x="17" y="11" width="58" height="36" rx="1.5" fill="var(--a-bg)" />
              <path d="M22 18h22M22 24h30M22 30h18" stroke="var(--a-text3)" strokeWidth="2" strokeLinecap="round" />
              <path d="M22 36h12" stroke="var(--a-good)" strokeWidth="2" strokeLinecap="round" />
            </g>
            <path
              d="M4 53h84l-4 6H8z"
              fill="var(--a-raise2)"
              stroke="var(--a-text3)"
              strokeWidth="1.5"
              strokeLinejoin="round"
            />
            <circle
              className="fxs"
              data-b="2"
              style={vars(win([0.6, 0.3]))}
              cx="46"
              cy="56"
              r="1.6"
              fill="var(--a-good)"
            />
          </svg>
          <S b="2" className="fx-moon" from={{ y: 6 }} at={[0.45, 0.5]}>
            <svg width="22" height="22" viewBox="0 0 12 12">
              <path
                d="M8.6 9.4A4.6 4.6 0 0 1 4.2 1.6a4.6 4.6 0 1 0 6.2 6.2 4.6 4.6 0 0 1-1.8 1.6z"
                fill="var(--a-text2)"
              />
            </svg>
          </S>
          <Swap block className="fx-grow">
            <S b="0" block out={[0.5, 0.2]}>
              <div className="m-b">Lid open</div>
              <div className="m-t2">An agent is working. Close the lid and the Mac would sleep.</div>
            </S>
            <S b="1" block at={AFTER}>
              <div className="m-b">Agent Awake is on</div>
              <div className="m-t2">The Mac stays awake while an agent works.</div>
            </S>
            <S b="2" block>
              <div className="m-b">Lid closed, still awake</div>
              <div className="m-t2">Claude Code in orbit keeps working.</div>
            </S>
            <S b="r 3" block>
              <div className="fx-lidcheck">
                <span className="m-b">Lid check</span>
                <span className="m-goodText m-b">Passed</span>
              </div>
              <div className="m-t2">
                Lid closed 1 h 20 min. Your Mac stayed awake and Claude Code in orbit kept working.
              </div>
            </S>
          </Swap>
        </div>
        <div className="m-h fx-gap6">Lid-closed mode</div>
        <div className="m-card">
          <div className="m-row">
            <div className="fx-grow">
              <div className="m-b">Keep running with the lid closed</div>
              <div className="m-t3">Asks for your password when a run starts</div>
            </div>
            <Switch on="r 0 1 2 3" />
          </div>
          <div className="m-row m-sep fx-kv">
            <span>Longest run</span>
            <span className="m-t2">4 hours</span>
          </div>
          <div className="m-row m-sep fx-kv">
            <span>Let the Mac sleep below</span>
            <span className="m-t2">25%</span>
          </div>
        </div>
      </Panel>
    </>
  );
}

/** The first three of the six old worktrees (the list scrolls in the app). */
const worktrees = [
  { name: 'deps/api-client', where: 'orbit · Untouched for 18 days', size: '8.8 GB' },
  { name: 'feat/onboarding', where: 'orbit · Merged and untouched for 9 days', size: '9.3 GB' },
  { name: 'deps/axios-1.20', where: 'api · Untouched for 18 days', size: '9.1 GB' },
];

/** A checkbox that ticks at the listed beats; `at` is when, within the beat. */
const Tick = ({ on, at }: { on: string; at?: Win }) => (
  <span className="fx-box">
    <S b={on} className="fx-box-on" from={{ s: 0.6 }} at={at}>
      <Check />
    </S>
  </span>
);

const TrashCan = () => (
  <svg
    width="30"
    height="34"
    viewBox="0 0 30 34"
    fill="none"
    stroke="var(--a-text2)"
    strokeWidth="1.6"
    strokeLinejoin="round"
  >
    <path d="M3 7h24M11 7V4h8v3" strokeLinecap="round" />
    <path d="M5.5 7l1.8 23.2a2 2 0 0 0 2 1.8h11.4a2 2 0 0 0 2-1.8L24.5 7" fill="var(--a-raise)" />
    <path d="M11.5 12v15M15 12v15M18.5 12v15" strokeLinecap="round" />
  </svg>
);

/** Cleanup. Story: old worktrees are found, all six are ticked, Move to Trash is clicked, the rows leave for the
 * Trash one after another (the worktree with unsaved work stays put), the Trash fills and the space freed counts
 * up. Names are one line each and end in an ellipsis if a font runs wide, so a row never wraps or gets cut. */
export function CleanupMockup() {
  return (
    <>
      <div className="fx-trash">
        <span className="fx-trash-can fx-hit" data-press="2">
          <TrashCan />
          <S b="2 3" className="fx-trash-full" from={{ y: -6 }} at={[0.66, 0.3]}>
            <i />
            <i />
          </S>
        </span>
        <span className="fx-trash-name">Trash</span>
      </div>
      <Panel>
        <Swap block className="fx-clean-top">
          <S b="r 0 1 2" block out={[0, 0.3]}>
            <div className="fx-big">
              <span className="fx-big-n">52 GB</span>
              <span className="m-t2">in 6 old worktrees</span>
            </div>
            <div className="m-t3">3 repos in ~/code · scanned 2 min ago</div>
          </S>
          <S b="3" block at={[0.2, 0.3]}>
            <div className="fx-big">
              <span className="fx-big-n fxv" style={beats([0, 0, 0, 52, 52], win([0.15, 0.8]))}>
                <Count unit=" GB" />
              </span>
              <span className="m-t2">moved to the Trash</span>
            </div>
            <div className="m-t3">Empty the Trash to free the space.</div>
          </S>
        </Swap>
        <div className="m-h fx-gap6">Old worktrees</div>
        <div className="m-card fx-wts">
          <div className="m-row fx-wt-all">
            <Tick on="r 1 2 3" at={[0.04, 0.3]} />
            <span className="m-b fx-grow m-1">Select all</span>
            <Swap className="m-t3">
              <S b="0">0 of 6 selected</S>
              <S b="r 1" at={[0.5, 0.3]} out={[0.6, 0.2]}>
                6 of 6 selected
              </S>
              <S b="2 3" at={[0.74, 0.26]}>
                Nothing old left
              </S>
            </Swap>
          </div>
          <S b="2 3" block className="fx-wts-empty m-t2" at={[0.72, 0.28]}>
            <Check size={12} color="var(--a-goodText)" />
            Nothing old is left in your code folders.
          </S>
          {worktrees.map((w, i) => (
            <S
              key={w.name}
              b="r 0 1"
              block
              className="m-row fx-wt"
              from={{ x: -14, y: 4, s: 0.97 }}
              out={[0.52 + i * 0.05, 0.34]}
            >
              <Tick on="r 1 2 3" at={[0.12 + i * 0.06, 0.3]} />
              <div className="fx-grow">
                <div className="m-mono m-1">{w.name}</div>
                <div className="m-t3 fx-small m-1">{w.where}</div>
              </div>
              <span className="m-b fx-nowrap">{w.size}</span>
            </S>
          ))}
        </div>
        <div className="m-card m-row">
          <svg
            width="14"
            height="14"
            viewBox="0 0 24 24"
            fill="none"
            stroke="var(--a-text2)"
            strokeWidth="2"
            strokeLinecap="round"
            strokeLinejoin="round"
          >
            <rect x="5" y="11" width="14" height="10" rx="2" />
            <path d="M8 11V8a4 4 0 0 1 8 0v3" />
          </svg>
          <div className="fx-grow">
            <div className="m-mono m-1">fix/payments-retry</div>
            <div className="m-t3 fx-small m-1">Kept safe: it has unsaved work</div>
          </div>
        </div>
        <div className="fx-seg">
          <span className="fx-seg-on">Move to Trash</span>
          <span>Delete for good</span>
        </div>
        <Swap block className="fx-move">
          <S b="0" className="m-bigbtn fx-move-off" out={[0.6, 0.2]}>
            Select worktrees to remove
          </S>
          <S b="r 1" className="m-bigbtn m-btn-p fx-hit" press="2" at={[0.55, 0.35]} out={[0.6, 0.2]}>
            Move 6 to Trash · 52 GB
            <Pointer b="2" press="2" />
          </S>
          <S b="2 3" className="m-bigbtn fx-move-done" at={[0.68, 0.24]}>
            <Check size={11} color="var(--a-goodText)" /> Moved 6 to the Trash
          </S>
        </Swap>
      </Panel>
    </>
  );
}

/** Where each skill comes from, before Keel lists them as one (the beat-0 picture of the Skills story). */
const sources = [
  { tool: 'Claude Code', count: 12, items: ['write-tests', 'review-pr'] },
  { tool: 'Codex', count: 7, items: ['write-tests', 'deploy'] },
  { tool: 'Gemini CLI', count: 3, items: ['write-tests'] },
  { tool: 'Cursor', count: 1, items: ['lint-rules'] },
];

/** The skills as one list; `from` is where each one streams in from (its tool in `sources`, a 2 by 2 grid). */
const skills = [
  { name: 'write-tests', from: { x: -60, y: 4 }, on: 'r 1 2 3', works: 'Claude Code, Codex, Gemini CLI' },
  { name: 'review-pr', from: { x: -60, y: -46 }, on: 'r 2 3', works: '' },
  { name: 'deploy', from: { x: 60, y: -96 }, on: '', works: 'only Codex' },
];

const others: { title: string; count: number; problem?: boolean }[] = [
  { title: 'Connected tools (MCP)', count: 6 },
  { title: 'Commands', count: 14 },
  { title: 'Sub-agents', count: 3 },
  { title: 'Hooks', count: 5, problem: true },
  { title: 'Plugins', count: 2 },
  { title: 'Instruction files', count: 3 },
];

/** Skills. Story: four tools, four folders; their skills stream into one list (the count runs up to 23), Use
 * everywhere is switched on for review-pr, and the security check flags a hook that needs a look. */
export function SkillsMockup() {
  return (
    <Panel>
      <div className="m-head">
        <span className="fx-skills-h">Skills</span>
        <span className="m-t2">Rescan</span>
        <span className="m-t2">Snapshot</span>
      </div>
      <div className="m-card">
        <div className="m-row">
          <Chevron open />
          <div className="fx-grow">
            <div className="m-b">Skills</div>
            <div className="m-t2 m-1">Folders that teach an agent how to do one job.</div>
          </div>
          <span className="m-t2 fxv" style={beats([0, 23, 23, 23, 23], win([0.12, 0.74]))}>
            <Count />
          </span>
        </div>
        <Swap block className="m-sep fx-sk-sum m-t2">
          <S b="0" out={[0.5, 0.2]}>
            Found in 4 places, one for each tool
          </S>
          <S b="1" at={[0.7, 0.3]} out={[0.58, 0.16]}>
            Use everywhere is on for 4 of 23 skills.
          </S>
          <S b="r 2 3" at={[0.66, 0.3]}>
            Use everywhere is on for 5 of 23 skills.
          </S>
        </Swap>
        <div className="fx-sk-list">
          <S b="0" block className="fx-sources" from={{ y: 10 }} out={[0, 0.42]}>
            {sources.map((s) => (
              <div key={s.tool} className="fx-src">
                <div className="fx-src-tool">
                  {s.tool} <span className="m-t3">{s.count}</span>
                </div>
                {s.items.map((it) => (
                  <span key={it} className="fx-chip m-mono">
                    {it}
                  </span>
                ))}
              </div>
            ))}
          </S>
          {skills.map((sk, i) => (
            <S key={sk.name} b="r 1 2 3" block className="m-row m-sep fx-sk" from={sk.from} at={[0.1 + i * 0.06, 0.44]}>
              <div className="fx-grow">
                <div className="m-b m-1">{sk.name}</div>
                {sk.works ? (
                  <div className="m-t2 m-1">{`Works in: ${sk.works}`}</div>
                ) : (
                  <Swap block className="m-t2">
                    <S b="1" block className="m-1" out={[0.58, 0.16]}>
                      Works in: only Claude Code (Work)
                    </S>
                    <S b="r 2 3" block className="m-1" at={[0.66, 0.3]}>
                      Works in: Claude Code (every account), Codex
                    </S>
                  </Swap>
                )}
              </div>
              <span className="fx-rel">
                <Switch on={sk.on || 'none'} at={sk.name === 'review-pr' ? AFTER : undefined} />
                {sk.name === 'review-pr' ? <Pointer b="2" press="2" /> : null}
              </span>
            </S>
          ))}
        </div>
      </div>
      <div className="m-card fx-others">
        {others.map((o, i) => (
          <div key={o.title} className={i > 0 ? 'm-row m-sep' : 'm-row'}>
            <Chevron />
            <span className="m-b fx-grow">
              {o.title}
              {o.problem ? (
                <S b="r 3" className="m-tag m-warnText" from={{ s: 0.9 }} at={[0.2, 0.5]}>
                  Needs a look
                </S>
              ) : null}
            </span>
            <span className="m-t2">{o.count}</span>
          </div>
        ))}
      </div>
    </Panel>
  );
}
