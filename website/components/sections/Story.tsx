'use client';
// Story.tsx: the scroll story at the top. A Mac fills with what AI agents leave behind until memory runs
// out, then Keel clears it. Every moving value comes from the scene (lib/scene), driven by the scroll position.
//
// Accessibility: the fake desktop is a picture, so it is hidden from screen readers (aria-hidden) except its two
// real buttons (Open Keel, Trash). The story is told again in words in the visually hidden list at the end.
import { Fragment } from 'react';
import { KeelLogo } from '@/components/KeelLogo';
import { PanelTabs } from '@/components/PanelTabs';
import { CAPTIONS, FIRE_ASIDE, FIRE_CAPTION, TERM_COLORS } from '@/lib/scene/story-script';
import { HeroBoat } from './HeroBoat';
import type { SceneVals } from '@/lib/scene/types';

// The captions of the story as plain text for screen readers: the same words the scene shows as you scroll
// (CAPTIONS in lib/scene/story-script.ts), in the order they appear.
const storyCaptions = CAPTIONS.map((c, i) => `${c.text} ${i === FIRE_CAPTION ? FIRE_ASIDE.scroll : c.aside}`.trim());

// The scene draws the "Last login..." line in TERM_COLORS.system (#6E727B), which is only 4.0:1 on the terminal's
// black. Lift it to 4.5:1 or better here. (Drop this once TERM_COLORS.system itself is #80848C or lighter.)
const terminalColor = (color: string) => (color === TERM_COLORS.system ? '#80848C' : color);

export function Story({ v }: { v: SceneVals }) {
  return (
    <>
      {/* Scroll story: the promise, a day of agents, the alarm, Keel drops in, everything clears */}
      <section
        id="keel-story"
        aria-labelledby="keel-story-title"
        // story_progress (lib/analytics.ts): how far into the story a visitor scrolled, at 25/50/75/100%.
        data-analytics-progress
        style={{ position: 'relative', height: v.storyHeight }}
      >
        <div
          style={{
            position: 'sticky',
            top: '64px',
            height: v.stageHeight,
            overflow: 'hidden',
            boxSizing: 'border-box',
            padding: '22px 24px 24px',
            display: 'flex',
            flexDirection: 'column',
            gap: '16px',
            maxWidth: '1360px',
            margin: '0 auto',
          }}
        >
          <div
            aria-hidden="true"
            style={{
              flex: '0 0 auto',
              display: 'grid',
              gridTemplateColumns: 'repeat(4, minmax(0, 1fr))',
              gap: '6px',
              opacity: v.progOpacity,
            }}
          >
            <div style={{ minWidth: '0' }}>
              <span
                style={{
                  display: 'block',
                  height: '2px',
                  borderRadius: '2px',
                  background: 'var(--line2)',
                  overflow: 'hidden',
                }}
              >
                <span
                  style={{
                    display: 'block',
                    height: '2px',
                    background: 'var(--text)',
                    transformOrigin: '0 50%',
                    transform: `scaleX(${v.prog1})`,
                  }}
                ></span>
              </span>
              <span
                className="hide-sm"
                style={{ display: 'block', marginTop: '6px', fontSize: '11px', color: v.progC1 }}
              >
                01 · The day
              </span>
            </div>
            <div style={{ minWidth: '0' }}>
              <span
                style={{
                  display: 'block',
                  height: '2px',
                  borderRadius: '2px',
                  background: 'var(--line2)',
                  overflow: 'hidden',
                }}
              >
                <span
                  style={{
                    display: 'block',
                    height: '2px',
                    background: 'var(--text)',
                    transformOrigin: '0 50%',
                    transform: `scaleX(${v.prog2})`,
                  }}
                ></span>
              </span>
              <span
                className="hide-sm"
                style={{ display: 'block', marginTop: '6px', fontSize: '11px', color: v.progC2 }}
              >
                02 · The crash
              </span>
            </div>
            <div style={{ minWidth: '0' }}>
              <span
                style={{
                  display: 'block',
                  height: '2px',
                  borderRadius: '2px',
                  background: 'var(--line2)',
                  overflow: 'hidden',
                }}
              >
                <span
                  style={{
                    display: 'block',
                    height: '2px',
                    background: 'var(--text)',
                    transformOrigin: '0 50%',
                    transform: `scaleX(${v.prog3})`,
                  }}
                ></span>
              </span>
              <span
                className="hide-sm"
                style={{ display: 'block', marginTop: '6px', fontSize: '11px', color: v.progC3 }}
              >
                03 · Keel
              </span>
            </div>
            <div style={{ minWidth: '0' }}>
              <span
                style={{
                  display: 'block',
                  height: '2px',
                  borderRadius: '2px',
                  background: 'var(--line2)',
                  overflow: 'hidden',
                }}
              >
                <span
                  style={{
                    display: 'block',
                    height: '2px',
                    background: 'var(--text)',
                    transformOrigin: '0 50%',
                    transform: `scaleX(${v.prog4})`,
                  }}
                ></span>
              </span>
              <span
                className="hide-sm"
                style={{ display: 'block', marginTop: '6px', fontSize: '11px', color: v.progC4 }}
              >
                04 · After
              </span>
            </div>
          </div>
          <div className="capbox" aria-hidden="true" style={{ position: 'relative', height: '84px', flex: '0 0 auto' }}>
            {(v.captions || []).map((c: any, cIndex: number) => (
              <Fragment key={cIndex}>
                <p
                  className="cap"
                  style={{
                    position: 'absolute',
                    left: '0',
                    right: '0',
                    top: '0',
                    margin: '0',
                    fontSize: '38px',
                    lineHeight: '1.12',
                    fontWeight: '600',
                    letterSpacing: '-0.025em',
                    opacity: c.opacity,
                    transform: `translateY(${c.shift})`,
                  }}
                >
                  {c.text}
                  <span style={{ color: 'var(--text3)' }}> {c.aside}</span>
                </p>
              </Fragment>
            ))}
          </div>
          <div style={{ flex: '1 1 auto', minHeight: '0', display: 'flex', gap: '16px' }}>
            <div
              className="story-term mono"
              aria-hidden="true"
              style={{
                flex: '1 1 0',
                minWidth: '0',
                maxWidth: '440px',
                background: '#0C0D0F',
                borderRadius: '12px',
                boxShadow: '0 0 0 1px rgba(255,255,255,0.08), 0 24px 60px rgba(0,0,0,0.35)',
                display: 'flex',
                flexDirection: 'column',
                overflow: 'hidden',
                color: '#E6E7EA',
              }}
            >
              <div
                style={{
                  display: 'flex',
                  alignItems: 'center',
                  gap: '8px',
                  padding: '0 10px',
                  height: '34px',
                  background: '#17181B',
                  borderBottom: '1px solid rgba(255,255,255,0.06)',
                  flex: '0 0 auto',
                }}
              >
                <span style={{ width: '12px', height: '12px', borderRadius: '999px', background: '#FF5F57' }}></span>{' '}
                <span style={{ width: '12px', height: '12px', borderRadius: '999px', background: '#FEBC2E' }}></span>{' '}
                <span style={{ width: '12px', height: '12px', borderRadius: '999px', background: '#28C840' }}></span>
                <div style={{ flex: '1', display: 'flex', gap: '4px', marginLeft: '8px', minWidth: '0' }}>
                  <span
                    style={{
                      flex: '1',
                      minWidth: '0',
                      textAlign: 'center',
                      fontSize: '11px',
                      color: '#EDEEF0',
                      background: '#232529',
                      borderRadius: '6px',
                      padding: '4px 6px',
                      whiteSpace: 'nowrap',
                      overflow: 'hidden',
                      textOverflow: 'ellipsis',
                    }}
                  >
                    orbit — claude
                  </span>{' '}
                  <span
                    style={{
                      flex: '1',
                      minWidth: '0',
                      textAlign: 'center',
                      fontSize: '11px',
                      color: '#878B95',
                      padding: '4px 6px',
                      whiteSpace: 'nowrap',
                      overflow: 'hidden',
                      textOverflow: 'ellipsis',
                    }}
                  >
                    api — codex
                  </span>
                </div>
              </div>
              <div
                style={{
                  flex: '1 1 auto',
                  minHeight: '0',
                  padding: '12px 14px 14px',
                  display: 'flex',
                  flexDirection: 'column',
                  justifyContent: 'flex-end',
                  gap: '3px',
                  fontSize: '12px',
                  lineHeight: '1.55',
                  overflow: 'hidden',
                }}
              >
                {(v.lines || []).map((ln: any, lnIndex: number) => (
                  <Fragment key={lnIndex}>
                    <div
                      style={{
                        display: 'flex',
                        gap: '6px',
                        color: terminalColor(ln.color),
                        opacity: ln.opacity,
                        marginTop: ln.gap,
                      }}
                    >
                      <span style={{ flex: '0 0 auto', whiteSpace: 'pre' }}>
                        <span style={{ color: '#7AA2F7' }}>{ln.path}</span>
                        <span style={{ color: '#878B95' }}>{ln.branch}</span>
                        <span style={{ color: ln.caretColor }}>{ln.caret}</span>
                      </span>
                      <span style={{ minWidth: '0', overflowWrap: 'anywhere', whiteSpace: 'pre-wrap' }}>
                        {ln.text}
                        <span
                          style={{
                            display: 'inline-block',
                            width: '7px',
                            height: '14px',
                            marginLeft: '1px',
                            verticalAlign: '-2px',
                            background: '#E6E7EA',
                            opacity: ln.cursor,
                          }}
                        ></span>
                      </span>
                    </div>
                  </Fragment>
                ))}
              </div>
            </div>
            <div style={{ flex: '2 1 0', minWidth: '0', display: 'flex', flexDirection: 'column', gap: '12px' }}>
              <div
                id="keel-desk"
                className="alarm-anim"
                style={{
                  flex: '1 1 auto',
                  minHeight: '0',
                  position: 'relative',
                  borderRadius: '16px',
                  background: 'var(--raise2)',
                  boxShadow: 'var(--shadowLg)',
                  overflow: 'hidden',
                  animation: v.shakeAnim,
                  cursor: v.deskCursor,
                  userSelect: 'none',
                  WebkitUserSelect: 'none',
                }}
              >
                <canvas
                  id="keel-wallpaper"
                  aria-hidden="true"
                  style={{
                    position: 'absolute',
                    inset: '0',
                    width: '100%',
                    height: '100%',
                    display: 'block',
                  }}
                ></canvas>
                <div
                  style={{
                    position: 'absolute',
                    inset: '0',
                    pointerEvents: 'none',
                    zIndex: '5',
                    opacity: v.alarm,
                  }}
                >
                  <div
                    className="alarm-anim"
                    style={{
                      position: 'absolute',
                      inset: '0',
                      boxShadow: 'inset 0 0 0 3px rgba(255,59,48,0.9), inset 0 0 160px rgba(255,40,30,0.75)',
                      background: 'radial-gradient(ellipse at 50% 120%, rgba(255,40,30,0.35), rgba(255,40,30,0) 60%)',
                      animation: v.alarmAnim,
                    }}
                  ></div>
                </div>
                <div
                  className="num mb-bar"
                  style={{
                    position: 'absolute',
                    left: '0',
                    right: '0',
                    top: '0',
                    height: '30px',
                    display: 'flex',
                    alignItems: 'center',
                    gap: '14px',
                    padding: '0 14px',
                    background: 'var(--glass)',
                    backdropFilter: 'blur(20px) saturate(1.4)',
                    WebkitBackdropFilter: 'blur(20px) saturate(1.4)',
                    boxShadow: '0 1px 0 var(--line)',
                    fontSize: '12px',
                    color: 'var(--text2)',
                    zIndex: '6',
                  }}
                >
                  <span aria-hidden="true" style={{ fontWeight: '600', color: 'var(--text)' }}>
                    Finder
                  </span>{' '}
                  <span aria-hidden="true" className="hide-sm">
                    File
                  </span>{' '}
                  <span aria-hidden="true" className="hide-sm">
                    Edit
                  </span>{' '}
                  <span aria-hidden="true" className="hide-sm">
                    View
                  </span>{' '}
                  <span style={{ flex: '1' }}></span>{' '}
                  <span
                    aria-hidden="true"
                    style={{
                      display: 'inline-flex',
                      alignItems: 'center',
                      gap: '6px',
                      padding: '2px 8px',
                      borderRadius: '999px',
                      background: 'rgba(255,59,48,0.16)',
                      color: 'var(--crit)',
                      fontWeight: '600',
                      opacity: v.alarmPill,
                    }}
                  >
                    <span
                      className="alarm-anim"
                      style={{
                        width: '6px',
                        height: '6px',
                        borderRadius: '999px',
                        background: 'var(--crit)',
                        animation: v.alarmAnim,
                      }}
                    ></span>
                    {v.pillText}
                  </span>{' '}
                  <span style={{ position: 'relative', display: 'inline-flex' }}>
                    {' '}
                    <button
                      id="keel-icon"
                      type="button"
                      // The visible text is the two usage numbers (Claude, Codex); the name starts with the action.
                      aria-label={`Open Keel, Claude${v.menuC}, Codex${v.menuX}`}
                      onClick={v.runKeel}
                      data-analytics="desk_open_keel"
                      data-analytics-location="story_desk"
                      style={{
                        display: 'inline-flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                        height: '24px',
                        margin: '-1px -3px',
                        font: 'inherit',
                        fontVariantNumeric: 'tabular-nums',
                        border: '0',
                        padding: '0',
                        borderRadius: '6px',
                        cursor: 'pointer',
                        background: v.keelIconBg,
                        color: 'var(--text)',
                        transform: `scale(${v.keelGulp})`,
                        boxShadow: v.keelIconRing,
                      }}
                    >
                      {' '}
                      <span
                        style={{
                          display: 'inline-flex',
                          alignItems: 'center',
                          gap: '4px',
                          fontWeight: '500',
                          color: 'var(--text)',
                        }}
                      >
                        <svg
                          aria-hidden="true"
                          width="13"
                          height="13"
                          viewBox="0 0 14 14"
                          style={{ display: 'block', flex: '0 0 auto' }}
                        >
                          <defs>
                            <mask id="bc-story">
                              <rect width="14" height="14" rx="3.5" fill="#fff"></rect>
                              <path
                                d="M9.15 4.85 A3.05 3.05 0 1 0 9.15 9.15"
                                fill="none"
                                stroke="#000"
                                strokeWidth="1.75"
                                strokeLinecap="round"
                              ></path>
                            </mask>
                          </defs>
                          <rect width="14" height="14" rx="3.5" fill="currentColor" mask="url(#bc-story)"></rect>
                        </svg>
                        {v.menuC}
                        <span style={{ width: '5px' }}></span>
                        <svg
                          aria-hidden="true"
                          width="13"
                          height="13"
                          viewBox="0 0 14 14"
                          style={{ display: 'block', flex: '0 0 auto' }}
                        >
                          <rect
                            x="0.65"
                            y="0.65"
                            width="12.7"
                            height="12.7"
                            rx="2.9"
                            fill="none"
                            stroke="currentColor"
                            strokeWidth="1.3"
                          ></rect>
                          <path
                            d="M4.6 4.6 L9.4 9.4 M9.4 4.6 L4.6 9.4"
                            fill="none"
                            stroke="currentColor"
                            strokeWidth="1.55"
                            strokeLinecap="round"
                          ></path>
                        </svg>
                        {v.menuX}
                      </span>{' '}
                    </button>{' '}
                  </span>
                  <svg
                    className="hide-sm"
                    aria-hidden="true"
                    width="15"
                    height="15"
                    viewBox="0 0 24 24"
                    fill="none"
                    stroke="currentColor"
                    strokeWidth="2"
                    strokeLinecap="round"
                  >
                    <path d="M2 9a15 15 0 0 1 20 0M5 13a10 10 0 0 1 14 0M8.5 16.5a5 5 0 0 1 7 0"></path>
                  </svg>
                  <svg
                    className="hide-xs"
                    aria-hidden="true"
                    width="22"
                    height="15"
                    viewBox="0 0 28 16"
                    fill="none"
                    stroke="currentColor"
                    strokeWidth="1.6"
                  >
                    <rect x="1" y="2" width="22" height="12" rx="3.5"></rect>
                    <rect x="4" y="5" width="12" height="6" rx="1.2" fill="currentColor" stroke="none"></rect>
                    <path d="M25.5 6.5v3"></path>
                  </svg>
                  <span aria-hidden="true" style={{ color: 'var(--text)' }}>
                    {v.clock}
                  </span>
                </div>
                {(v.items || []).map((it: any, itIndex: number) => (
                  <Fragment key={itIndex}>
                    <div
                      id={it.domId}
                      aria-hidden="true"
                      style={{
                        position: 'absolute',
                        left: it.left,
                        top: it.top,
                        width: v.chipWidth,
                        transform: it.transform,
                        opacity: it.opacity,
                        zIndex: it.z,
                        transformOrigin: 'center',
                        willChange: 'transform',
                      }}
                    >
                      <div
                        className="alarm-anim"
                        style={{
                          background: 'var(--chip)',
                          borderRadius: '12px',
                          padding: '8px 10px',
                          boxShadow: it.shadow,
                          animation: it.jitter,
                        }}
                      >
                        <div style={{ display: 'flex', alignItems: 'center', gap: '7px' }}>
                          <span
                            className="mono"
                            style={{
                              flex: '0 0 auto',
                              width: '18px',
                              height: '18px',
                              borderRadius: '5px',
                              background: it.badgeBg,
                              color: it.badgeFg,
                              display: 'inline-flex',
                              alignItems: 'center',
                              justifyContent: 'center',
                              fontSize: '9.5px',
                              fontWeight: '600',
                            }}
                          >
                            {it.badge}
                          </span>{' '}
                          <span
                            style={{
                              flex: '1 1 auto',
                              minWidth: '0',
                              fontWeight: '600',
                              fontSize: '12px',
                              whiteSpace: 'nowrap',
                              overflow: 'hidden',
                              textOverflow: 'ellipsis',
                            }}
                          >
                            {it.name}
                          </span>
                        </div>
                        <div style={{ display: 'flex', alignItems: 'baseline', gap: '6px', marginTop: '3px' }}>
                          <span
                            className="mono"
                            style={{
                              flex: '1 1 auto',
                              minWidth: '0',
                              fontSize: '10.5px',
                              color: 'var(--text3)',
                              whiteSpace: 'nowrap',
                              overflow: 'hidden',
                              textOverflow: 'ellipsis',
                            }}
                          >
                            {it.sub}
                          </span>{' '}
                          <span
                            className="num"
                            style={{
                              flex: '0 0 auto',
                              fontSize: '11px',
                              fontWeight: '500',
                              color: 'var(--text2)',
                              whiteSpace: 'nowrap',
                            }}
                          >
                            {it.size}
                          </span>
                        </div>
                        <div
                          style={{
                            fontSize: '10.5px',
                            fontWeight: '500',
                            color: it.tagColor,
                            opacity: it.tagOpacity,
                            whiteSpace: 'nowrap',
                            overflow: 'hidden',
                            textOverflow: 'ellipsis',
                          }}
                        >
                          {it.tag}
                        </div>
                      </div>
                    </div>
                  </Fragment>
                ))}
                {(v.notes || []).map((n: any, nIndex: number) => (
                  <Fragment key={nIndex}>
                    <div
                      aria-hidden="true"
                      style={{
                        position: 'absolute',
                        top: n.top,
                        right: '2%',
                        pointerEvents: 'none',
                        width: '300px',
                        maxWidth: '70%',
                        boxSizing: 'border-box',
                        transform: `translate(${n.dx}, ${n.dy}) rotate(${n.rot})`,
                        opacity: n.opacity,
                        zIndex: '7',
                        background: 'var(--glass)',
                        backdropFilter: 'blur(24px) saturate(1.5)',
                        WebkitBackdropFilter: 'blur(24px) saturate(1.5)',
                        borderRadius: '16px',
                        padding: '10px 12px',
                        boxShadow: 'var(--shadow)',
                        display: 'flex',
                        gap: '10px',
                      }}
                    >
                      <span
                        style={{
                          flex: '0 0 auto',
                          width: '8px',
                          height: '8px',
                          marginTop: '6px',
                          borderRadius: '999px',
                          background: n.dot,
                        }}
                      ></span>{' '}
                      <span style={{ minWidth: '0' }}>
                        <span style={{ display: 'block', fontSize: '12px', fontWeight: '600' }}>{n.title}</span>
                        <span style={{ display: 'block', fontSize: '12px', color: 'var(--text2)' }}>{n.body}</span>
                      </span>
                    </div>
                  </Fragment>
                ))}
                <div
                  aria-hidden="true"
                  style={{
                    position: 'absolute',
                    left: '50%',
                    top: '46%',
                    width: '340px',
                    maxWidth: '86%',
                    zIndex: '8',
                    pointerEvents: 'none',
                    transform: `translate(-50%, -50%) translate(0px, ${v.modalDy}) scale(${v.modalScale}) rotate(${v.modalRot})`,
                    opacity: v.modalOpacity,
                    background: 'var(--glass)',
                    backdropFilter: 'blur(30px) saturate(1.6)',
                    WebkitBackdropFilter: 'blur(30px) saturate(1.6)',
                    borderRadius: '14px',
                    boxShadow: 'var(--shadowLg)',
                    padding: '18px',
                    fontSize: '12px',
                    textAlign: 'center',
                  }}
                >
                  <svg
                    aria-hidden="true"
                    width="34"
                    height="34"
                    viewBox="0 0 24 24"
                    fill="none"
                    stroke="var(--crit)"
                    strokeWidth="1.8"
                    strokeLinecap="round"
                    strokeLinejoin="round"
                    style={{ display: 'block', margin: '0 auto 8px' }}
                  >
                    <path d="M12 3l9.5 17h-19z"></path>
                    <path d="M12 10v4.5M12 17.5v.01"></path>
                  </svg>
                  <div style={{ fontWeight: '700', fontSize: '13px' }}>
                    Your system has run out of application memory
                  </div>
                  <div style={{ marginTop: '6px', color: 'var(--text2)' }}>
                    To avoid problems with your computer, quit any applications you are not using.
                  </div>
                  <div
                    style={{
                      marginTop: '12px',
                      background: 'var(--raise)',
                      borderRadius: '8px',
                      textAlign: 'left',
                      overflow: 'hidden',
                    }}
                  >
                    <div style={{ display: 'flex', justifyContent: 'space-between', padding: '6px 10px' }}>
                      <span>next-server</span>
                      <span style={{ color: 'var(--crit)', fontWeight: '600' }}>Paused</span>
                    </div>
                    <div
                      style={{
                        display: 'flex',
                        justifyContent: 'space-between',
                        padding: '6px 10px',
                        borderTop: '1px solid var(--line)',
                      }}
                    >
                      <span>vite</span>
                      <span style={{ color: 'var(--crit)', fontWeight: '600' }}>Paused</span>
                    </div>
                    <div
                      style={{
                        display: 'flex',
                        justifyContent: 'space-between',
                        padding: '6px 10px',
                        borderTop: '1px solid var(--line)',
                      }}
                    >
                      <span>Chrome</span>
                      <span style={{ color: 'var(--text3)' }}>Not responding</span>
                    </div>
                  </div>
                  <div style={{ marginTop: '12px', display: 'flex', justifyContent: 'flex-end', gap: '8px' }}>
                    <span
                      style={{
                        padding: '5px 14px',
                        borderRadius: '6px',
                        background: 'var(--raise2)',
                        fontWeight: '500',
                      }}
                    >
                      Force Quit
                    </span>
                  </div>
                </div>
                <div
                  className="app"
                  aria-hidden="true"
                  style={{
                    position: 'absolute',
                    left: v.panelX,
                    top: v.panelY,
                    width: '330px',
                    maxWidth: '86%',
                    zIndex: '9',
                    pointerEvents: 'none',
                    fontSize: '12px',
                    opacity: v.panelOpacity,
                    transform: `translate(-50%, 0) scale(${v.panelScale})`,
                    transformOrigin: 'top center',
                  }}
                >
                  <div style={{ display: 'flex', alignItems: 'center', gap: '6px', padding: '12px 12px 8px' }}>
                    <KeelLogo size={15} />
                    <span style={{ fontWeight: '600', fontSize: '14px', paddingLeft: '2px' }}>Keel</span>{' '}
                    <span
                      style={{
                        display: 'inline-flex',
                        alignItems: 'center',
                        gap: '5px',
                        background: 'var(--a-raise)',
                        borderRadius: '999px',
                        padding: '2px 8px',
                        fontSize: '11px',
                        fontWeight: '500',
                      }}
                    >
                      <span
                        style={{ width: '6px', height: '6px', borderRadius: '999px', background: '#5B9DFF' }}
                      ></span>
                      Work
                    </span>{' '}
                    <span style={{ flex: '1' }}></span>{' '}
                    <span
                      style={{
                        display: 'inline-flex',
                        alignItems: 'center',
                        gap: '6px',
                        color: 'var(--a-text2)',
                        fontSize: '11px',
                      }}
                    >
                      <span
                        style={{ width: '7px', height: '7px', borderRadius: '999px', background: v.memColor }}
                      ></span>
                      Memory is {v.memWordLower}
                    </span>
                  </div>
                  <PanelTabs active="now" size="sm" />
                  <div style={{ padding: '0 10px 10px', display: 'flex', flexDirection: 'column', gap: '4px' }}>
                    {(v.actions || []).map((a: any, aIndex: number) => (
                      <Fragment key={aIndex}>
                        <div
                          style={{
                            background: a.bg,
                            color: a.fg,
                            borderRadius: '8px',
                            padding: '9px 10px',
                            display: 'flex',
                            alignItems: 'center',
                            gap: '8px',
                          }}
                        >
                          <span style={{ flex: '1', minWidth: '0', fontWeight: '600' }}>{a.label}</span>{' '}
                          <span style={{ fontSize: '11px', fontWeight: '500', color: a.stateColor }}>{a.state}</span>
                        </div>
                      </Fragment>
                    ))}
                    <div
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        gap: '8px',
                        color: 'var(--a-text2)',
                        padding: '6px 4px 0',
                      }}
                    >
                      <span
                        style={{
                          width: '7px',
                          height: '7px',
                          borderRadius: '999px',
                          background: 'var(--a-good)',
                        }}
                      ></span>
                      <span style={{ flex: '1' }}>Claude Code and Codex keep working</span>
                      <span className="num" style={{ fontWeight: '600', color: 'var(--a-text)' }}>
                        {v.freedText}
                      </span>
                    </div>
                  </div>
                  <div
                    style={{
                      borderTop: '1px solid var(--a-line)',
                      padding: '10px 12px',
                      display: 'flex',
                      alignItems: 'center',
                      gap: '10px',
                    }}
                  >
                    <span style={{ flex: '1' }}>
                      Agent Awake <span style={{ color: 'var(--a-text3)' }}>· {v.awakeWord}</span>
                    </span>{' '}
                    <span
                      style={{
                        width: '32px',
                        height: '19px',
                        borderRadius: '999px',
                        background: v.awakeBg,
                        display: 'flex',
                        justifyContent: v.awakeJustify,
                        padding: '2px',
                        boxSizing: 'border-box',
                      }}
                    >
                      <span
                        style={{
                          width: '15px',
                          height: '15px',
                          borderRadius: '999px',
                          background: '#FFFFFF',
                          boxShadow: '0 1px 2px rgba(0,0,0,0.25)',
                        }}
                      ></span>
                    </span>
                  </div>
                </div>
                <p
                  className="hide-sm"
                  aria-hidden="true"
                  style={{
                    position: 'absolute',
                    left: '14px',
                    bottom: '16px',
                    margin: '0',
                    zIndex: '3',
                    fontSize: '12px',
                    color: 'var(--text2)',
                    opacity: v.dragHint,
                    pointerEvents: 'none',
                  }}
                >
                  Go on, grab one and throw it.
                </p>
                <div
                  style={{
                    position: 'absolute',
                    left: '0',
                    right: '0',
                    bottom: '8px',
                    display: 'flex',
                    justifyContent: 'center',
                    zIndex: '3',
                  }}
                >
                  <div
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      gap: '6px',
                      background: 'var(--glass)',
                      backdropFilter: 'blur(20px)',
                      WebkitBackdropFilter: 'blur(20px)',
                      borderRadius: '16px',
                      padding: '6px',
                      boxShadow: 'var(--shadow)',
                    }}
                  >
                    <span
                      style={{
                        width: '26px',
                        height: '26px',
                        borderRadius: '7px',
                        background: 'var(--raise2)',
                      }}
                    ></span>{' '}
                    <span
                      style={{
                        width: '26px',
                        height: '26px',
                        borderRadius: '7px',
                        background: 'var(--raise2)',
                      }}
                    ></span>{' '}
                    <span
                      style={{
                        width: '26px',
                        height: '26px',
                        borderRadius: '7px',
                        background: 'var(--raise2)',
                      }}
                    ></span>{' '}
                    <span
                      style={{
                        width: '26px',
                        height: '26px',
                        borderRadius: '7px',
                        background: 'var(--raise2)',
                      }}
                    ></span>{' '}
                    <span style={{ width: '1px', height: '20px', background: 'var(--line2)' }}></span>{' '}
                    <button
                      id="keel-trash"
                      type="button"
                      // The tooltip is the visible text: when it shows, the name says the same thing after the action.
                      aria-label={Number(v.trashTip) > 0.05 ? `${v.trashLabel}, ${v.trashText}` : v.trashLabel}
                      onClick={v.emptyTrash}
                      data-analytics="desk_trash"
                      data-analytics-location="story_desk"
                      style={{
                        position: 'relative',
                        width: '26px',
                        height: '26px',
                        border: '0',
                        padding: '0',
                        borderRadius: '7px',
                        display: 'inline-flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                        background: 'var(--raise2)',
                        color: 'var(--text)',
                        cursor: 'pointer',
                        transform: `translateY(${v.trashLift}) scale(${v.trashGulp})`,
                      }}
                    >
                      <svg
                        aria-hidden="true"
                        width="15"
                        height="15"
                        viewBox="0 0 24 24"
                        fill="none"
                        stroke="currentColor"
                        strokeWidth="1.8"
                        strokeLinecap="round"
                        strokeLinejoin="round"
                      >
                        <path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13"></path>
                        <path d="M10 11v6M14 11v6" style={{ opacity: v.trashFull }}></path>
                      </svg>
                      <span
                        className="num"
                        style={{
                          position: 'absolute',
                          bottom: '32px',
                          left: '50%',
                          transform: 'translateX(-50%)',
                          whiteSpace: 'nowrap',
                          fontSize: '11px',
                          fontWeight: '600',
                          padding: '4px 9px',
                          borderRadius: '999px',
                          background: 'var(--btn)',
                          color: 'var(--btnText)',
                          opacity: v.trashTip,
                          pointerEvents: 'none',
                        }}
                      >
                        {v.trashText}
                      </span>{' '}
                    </button>
                  </div>
                </div>
                <div
                  className="hero-ov"
                  style={{
                    position: 'absolute',
                    inset: '30px 0 0 0',
                    zIndex: '10',
                    isolation: 'isolate',
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    padding: '24px',
                    background: v.heroScrim,
                    opacity: v.heroOpacity,
                    pointerEvents: v.heroPointer,
                  }}
                >
                  <canvas
                    id="keel-sea"
                    aria-hidden="true"
                    style={{
                      position: 'absolute',
                      inset: '0',
                      width: '100%',
                      height: '100%',
                      zIndex: '-1',
                      pointerEvents: 'none',
                      display: 'block',
                    }}
                  ></canvas>
                  <canvas
                    id="keel-wake"
                    aria-hidden="true"
                    style={{
                      position: 'absolute',
                      inset: '0',
                      width: '100%',
                      height: '100%',
                      zIndex: '1',
                      pointerEvents: 'none',
                      display: 'block',
                    }}
                  ></canvas>
                  <div style={{ textAlign: 'center', maxWidth: '620px' }}>
                    <HeroBoat v={v} />
                    <h1
                      className="hero-h1"
                      style={{
                        margin: '0',
                        fontSize: '60px',
                        lineHeight: '1.0',
                        fontWeight: '600',
                        letterSpacing: '-0.04em',
                      }}
                    >
                      Keep Claude Code and Codex running.
                    </h1>
                    <p
                      className="hero-p"
                      style={{
                        margin: '20px auto 0',
                        maxWidth: '520px',
                        fontSize: '18px',
                        color: 'var(--text2)',
                      }}
                    >
                      See how much of your limits is left, pause agents before they run out, and know the moment one
                      needs you. Keel also clears the memory and disk they leave behind.
                    </p>
                    <div
                      className="hero-ctas"
                      data-analytics-location="hero"
                      // Faded out while you scroll: keep the buttons out of the tab order and away from clicks.
                      inert={v.heroPointer === 'none'}
                      style={{
                        display: 'flex',
                        flexWrap: 'wrap',
                        gap: '10px',
                        justifyContent: 'center',
                        marginTop: '30px',
                      }}
                    >
                      <a
                        className="btn btn-primary"
                        href={v.downloadHref}
                        style={{ minHeight: '48px', padding: '0 22px' }}
                      >
                        Download for Mac
                      </a>{' '}
                      <a
                        className="btn btn-ghost"
                        href="#features"
                        data-analytics="see_features"
                        style={{ minHeight: '48px', padding: '0 22px', background: 'var(--glass)' }}
                      >
                        See how it works
                      </a>
                    </div>
                    <p
                      className="num hero-meta"
                      style={{ margin: '18px 0 0', fontSize: '13px', color: 'var(--text3)' }}
                    >
                      Free · open source · native Swift · never keeps your transcripts
                    </p>
                  </div>
                </div>
                <div
                  style={{
                    position: 'absolute',
                    inset: '30px 0 0 0',
                    zIndex: '10',
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    padding: '24px',
                    background: v.ctaScrim,
                    backdropFilter: `blur(${v.ctaBlur})`,
                    WebkitBackdropFilter: `blur(${v.ctaBlur})`,
                    opacity: v.ctaOpacity,
                    pointerEvents: v.ctaPointer,
                  }}
                >
                  <div style={{ textAlign: 'center', maxWidth: '600px' }}>
                    <h2
                      className="big-h"
                      style={{
                        margin: '0',
                        fontSize: '48px',
                        lineHeight: '1.04',
                        fontWeight: '600',
                        letterSpacing: '-0.035em',
                      }}
                    >
                      Your agents never stopped.
                    </h2>
                    <p
                      style={{
                        margin: '16px auto 0',
                        maxWidth: '440px',
                        fontSize: '17px',
                        color: 'var(--text2)',
                      }}
                    >
                      Keel stayed quiet all day, then gave back 12 GB of memory and 52 GB of disk, each after a confirm.
                    </p>
                    <div
                      // Faded in only at the end of the story.
                      inert={v.ctaPointer === 'none'}
                      data-analytics-location="story_end"
                      style={{
                        display: 'flex',
                        flexWrap: 'wrap',
                        gap: '10px',
                        justifyContent: 'center',
                        marginTop: '28px',
                      }}
                    >
                      <a
                        className="btn btn-primary"
                        href={v.downloadHref}
                        style={{ minHeight: '48px', padding: '0 22px' }}
                      >
                        Download for Mac
                      </a>{' '}
                      <button
                        className="btn btn-ghost"
                        type="button"
                        onClick={v.replay}
                        data-analytics="replay"
                        style={{ minHeight: '48px', padding: '0 22px', background: 'var(--glass)' }}
                      >
                        Make a mess again
                      </button>
                    </div>
                  </div>
                </div>
              </div>
              <div
                className="num"
                aria-hidden="true"
                style={{ flex: '0 0 auto', display: 'flex', flexWrap: 'wrap', gap: '12px' }}
              >
                <div
                  style={{
                    flex: '1 1 260px',
                    minWidth: '0',
                    background: 'var(--raise)',
                    borderRadius: '14px',
                    padding: '12px 14px 10px',
                    boxShadow: 'var(--shadow)',
                  }}
                >
                  <div style={{ display: 'flex', alignItems: 'baseline', gap: '8px', fontSize: '13px' }}>
                    <span style={{ fontWeight: '600' }}>Memory</span>
                    <span style={{ color: v.memColor, fontWeight: '600' }}>{v.memWord}</span>
                    <span style={{ flex: '1' }}></span>
                    <span style={{ color: 'var(--text2)' }}>{v.memText}</span>
                  </div>
                  <svg
                    aria-hidden="true"
                    viewBox="0 0 300 56"
                    preserveAspectRatio="none"
                    style={{
                      display: 'block',
                      width: '100%',
                      height: '52px',
                      marginTop: '8px',
                      overflow: 'visible',
                    }}
                  >
                    <line
                      x1="0"
                      x2="300"
                      y1="16.8"
                      y2="16.8"
                      style={{ stroke: 'var(--warn)', strokeOpacity: '0.45', strokeDasharray: '3 4' }}
                      vectorEffect="non-scaling-stroke"
                    ></line>
                    <line
                      x1="0"
                      x2="300"
                      y1="5.6"
                      y2="5.6"
                      style={{ stroke: 'var(--crit)', strokeOpacity: '0.55', strokeDasharray: '3 4' }}
                      vectorEffect="non-scaling-stroke"
                    ></line>
                    <path d={v.memArea} style={{ fill: v.memColor, fillOpacity: '0.16' }}></path>
                    <path
                      d={v.memLine}
                      style={{ fill: 'none', stroke: v.memColor, strokeWidth: '2', strokeLinejoin: 'round' }}
                      vectorEffect="non-scaling-stroke"
                    ></path>
                  </svg>
                  <div
                    style={{
                      display: 'flex',
                      justifyContent: 'space-between',
                      fontSize: '11px',
                      color: 'var(--text3)',
                      marginTop: '4px',
                    }}
                  >
                    <span>Memory today</span>
                    <span>9:41 → {v.clock}</span>
                  </div>
                </div>
                <div
                  style={{
                    flex: '1 1 260px',
                    minWidth: '0',
                    background: 'var(--raise)',
                    borderRadius: '14px',
                    padding: '12px 14px',
                    boxShadow: 'var(--shadow)',
                  }}
                >
                  <div style={{ display: 'flex', alignItems: 'baseline', gap: '8px', fontSize: '13px' }}>
                    <span style={{ fontWeight: '600' }}>Storage</span>
                    <span style={{ color: v.diskColor, fontWeight: '600' }}>{v.diskWord}</span>
                    <span style={{ flex: '1' }}></span>
                    <span style={{ color: 'var(--text2)' }}>{v.diskText}</span>
                  </div>
                  <div
                    style={{
                      display: 'flex',
                      gap: '2px',
                      height: '14px',
                      marginTop: '14px',
                      borderRadius: '5px',
                      overflow: 'hidden',
                      background: 'var(--raise2)',
                    }}
                  >
                    <span style={{ width: v.segSys, background: 'var(--text3)' }}></span>{' '}
                    <span style={{ width: v.segDocs, background: '#5B9DFF' }}></span>{' '}
                    <span style={{ width: v.segWt, background: 'var(--a-agents)' }}></span>{' '}
                    <span style={{ width: v.segTrash, background: 'var(--a-agents)', opacity: '0.4' }}></span>
                  </div>
                  <div
                    style={{
                      display: 'flex',
                      flexWrap: 'wrap',
                      gap: '4px 14px',
                      fontSize: '11px',
                      color: 'var(--text2)',
                      marginTop: '12px',
                    }}
                  >
                    <span style={{ display: 'inline-flex', alignItems: 'center', gap: '6px' }}>
                      <span
                        style={{
                          width: '8px',
                          height: '8px',
                          borderRadius: '2px',
                          background: 'var(--text3)',
                        }}
                      ></span>
                      System and apps
                    </span>{' '}
                    <span style={{ display: 'inline-flex', alignItems: 'center', gap: '6px' }}>
                      <span style={{ width: '8px', height: '8px', borderRadius: '2px', background: '#5B9DFF' }}></span>
                      Documents
                    </span>{' '}
                    <span style={{ display: 'inline-flex', alignItems: 'center', gap: '6px' }}>
                      <span
                        style={{
                          width: '8px',
                          height: '8px',
                          borderRadius: '2px',
                          background: 'var(--a-agents)',
                        }}
                      ></span>
                      Agent worktrees {v.wtText}
                    </span>{' '}
                    <span
                      style={{
                        display: 'inline-flex',
                        alignItems: 'center',
                        gap: '6px',
                        color: 'var(--text3)',
                      }}
                    >
                      {v.freeText} free
                    </span>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </div>
        {/* The story in words, for screen readers (the picture above is hidden from them). */}
        <h2 id="keel-story-title" className="sr-only">
          A day on a Mac that runs AI agents
        </h2>
        <ol className="sr-only">
          {storyCaptions.map((text) => (
            <li key={text}>{text}</li>
          ))}
        </ol>
      </section>
    </>
  );
}
