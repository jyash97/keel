// WaterSection.tsx: the closing strip: calm water with the boat. Hover or tap the boat and its motor starts
// (the scene drives it by the ids below). It is decoration, so the whole strip is hidden from screen readers.
import { wavePath } from '@/lib/wave-path';

// The four lines of water: where each sits, how tall and long its waves are, how it looks, and the CSS
// animation that slides it sideways (uwWave1..4 in landing.css). They run from x=-200 to x=1900 (the
// viewBox is 1600 wide), so the slide never shows an edge.
const waves = [
  {
    y: 96,
    amplitude: 3,
    wavelength: 60,
    strokeWidth: '1.3',
    opacity: '0.85',
    animation: 'uwWave1 7s linear infinite',
  },
  {
    y: 97,
    amplitude: 2,
    wavelength: 40,
    strokeWidth: '1',
    opacity: '0.55',
    animation: 'uwWave2 10s linear infinite',
  },
  {
    y: 95.5,
    amplitude: 3.6,
    wavelength: 88,
    strokeWidth: '0.9',
    opacity: '0.4',
    animation: 'uwWave3 13s linear infinite',
  },
  {
    y: 98,
    amplitude: 1.4,
    wavelength: 32,
    strokeWidth: '0.8',
    opacity: '0.35',
    animation: 'uwWave4 9s linear infinite',
  },
];

export function WaterSection() {
  return (
    <>
      <section
        id="keel-uwsec"
        className="uw-sec"
        aria-hidden="true"
        style={{
          position: 'relative',
          overflow: 'hidden',
          height: '300px',
          background: 'var(--bg)',
          borderTop: '1px solid var(--line)',
        }}
      >
        <div
          className="uw-water"
          aria-hidden="true"
          style={{
            position: 'absolute',
            left: '0',
            right: '0',
            top: '96px',
            bottom: '0',
            background:
              'radial-gradient(60% 75% at 50% 0%, var(--uwGlow), rgba(0,0,0,0) 72%), linear-gradient(var(--uwTop), var(--bg) 88%)',
          }}
        ></div>
        <div
          aria-hidden="true"
          style={{
            position: 'absolute',
            left: '0',
            right: '0',
            top: '0',
            height: '120px',
            pointerEvents: 'none',
          }}
        >
          <svg
            width="100%"
            height="120"
            preserveAspectRatio="none"
            viewBox="0 0 1600 120"
            style={{ position: 'absolute', inset: '0' }}
          >
            {waves.map((w, i) => (
              <path
                key={i}
                className="uw-anim"
                d={wavePath({
                  y: w.y,
                  amplitude: w.amplitude,
                  wavelength: w.wavelength,
                  from: -200,
                  to: 1900,
                })}
                fill="none"
                stroke="var(--wl)"
                strokeWidth={w.strokeWidth}
                strokeLinecap="round"
                opacity={w.opacity}
                style={{ animation: w.animation }}
              />
            ))}
          </svg>
          <div
            id="keel-uwboat"
            className="uw-boat"
            title="Start the motor"
            style={{
              position: 'absolute',
              top: '14px',
              left: '0',
              pointerEvents: 'auto',
              cursor: 'pointer',
              willChange: 'transform',
            }}
          >
            <div className="uwb-shake">
              <div
                className="uw-anim"
                style={{
                  transformOrigin: '75px 96px',
                  animation: 'hbFloat 6.4s cubic-bezier(.45,0,.55,1) infinite',
                }}
              >
                <div className="uwb-tilt">
                  <svg width="150" height="129" viewBox="0 0 200 172" style={{ display: 'block', overflow: 'visible' }}>
                    <defs>
                      <linearGradient id="uw-depth" x1="0" y1="0" x2="0" y2="1">
                        <stop offset="0" stopColor="#fff"></stop>
                        <stop offset="1" stopColor="#fff" stopOpacity="0"></stop>
                      </linearGradient>
                      <mask id="uw-m">
                        <rect x="-20" y="110" width="240" height="62" fill="url(#uw-depth)"></rect>
                      </mask>
                      <clipPath id="uw-a">
                        <rect x="-20" y="-20" width="240" height="130"></rect>
                      </clipPath>
                      <clipPath id="uw-b">
                        <rect x="-20" y="110" width="240" height="80"></rect>
                      </clipPath>
                    </defs>
                    <g clipPath="url(#uw-a)">
                      <path
                        d="M110.6 17 C97 41 72 76 47 96.6 L110.6 96.6 Z"
                        fill="var(--ilSail)"
                        stroke="var(--ink)"
                        strokeLinejoin="round"
                        strokeWidth="1.4"
                      ></path>
                      <path
                        d="M110.6 44 C101 60 88 77 74 89"
                        fill="none"
                        stroke="var(--ink)"
                        strokeWidth="0.8"
                        strokeLinecap="round"
                        opacity="0.3"
                      ></path>
                      <path
                        d="M110.6 70 C105 78 99 85 92 91"
                        fill="none"
                        stroke="var(--ink)"
                        strokeWidth="0.8"
                        strokeLinecap="round"
                        opacity="0.3"
                      ></path>
                      <path
                        d="M115.4 21 C128.6 47 151 74 175.4 94.6 L116.8 96 Z"
                        fill="var(--ilSail2)"
                        stroke="var(--ink)"
                        strokeLinejoin="round"
                        strokeWidth="1.4"
                      ></path>
                      <path d="M111.6 8 L113.4 8 L113.6 101 L111.4 101 Z" fill="var(--ink)"></path>
                      <path
                        d="M113.4 8.6 C118 9.4 122 10.2 127 11.8 C122 13.2 118 14.2 113.4 15 Z"
                        fill="var(--ilFlag)"
                        stroke="var(--ink)"
                        strokeLinejoin="round"
                        strokeWidth="1"
                      ></path>
                      <path d="M18 90.6 L31 93.2 C31.8 93.4 31.8 94.6 31 94.6 L18 92.6 Z" fill="var(--ink)"></path>
                      <path d="M18.6 96.4 L23.4 96.8 L23.8 102 L19.2 101.6 Z" fill="var(--ink)"></path>
                      <path
                        d="M10.6 98.4 L15.8 98.4 L15.2 121 L11.2 121 Z"
                        fill="var(--ilMetal)"
                        stroke="var(--ink)"
                        strokeLinejoin="round"
                        strokeWidth="1"
                      ></path>
                      <path
                        d="M20.4 90.4 C20.4 87.6 18.6 86 15.6 86 L9.6 86.4 C7 86.6 5.6 88.4 5.8 91 L6.4 95.8 C6.6 97.6 7.8 98.6 9.6 98.6 L18.4 98.6 C19.8 98.6 20.4 97.8 20.4 96.4 Z"
                        fill="var(--ilHull)"
                        stroke="var(--ink)"
                        strokeLinejoin="round"
                        strokeWidth="1.2"
                      ></path>
                      <path
                        d="M8 90.4 C8.6 88.8 9.8 88.2 11.6 88.1 L15.6 88"
                        fill="none"
                        stroke="var(--ilTrim)"
                        strokeWidth="1"
                        strokeLinecap="round"
                        opacity="0.8"
                      ></path>
                      <path
                        d="M20 99 C70 102.4 130 102.4 182 94 C181.2 101.6 177.4 108.6 170 113 C140 120.4 70 120.4 36 113 L20 99 Z"
                        fill="var(--ilHull)"
                        stroke="var(--ink)"
                        strokeLinejoin="round"
                        strokeWidth="1.4"
                      ></path>
                      <path
                        d="M24.5 104.4 C70 106.8 132 106.6 179.4 99.8"
                        fill="none"
                        stroke="var(--ilTrim)"
                        strokeWidth="2.2"
                        strokeLinecap="round"
                      ></path>
                      <path
                        d="M30 109.6 C70 112.6 132 112.2 174 106.2"
                        fill="none"
                        stroke="var(--ink)"
                        strokeWidth="0.8"
                        strokeLinecap="round"
                        opacity="0.25"
                      ></path>
                    </g>
                    <g clipPath="url(#uw-b)" mask="url(#uw-m)">
                      <path
                        d="M20 99 C70 102.4 130 102.4 182 94 C181.2 101.6 177.4 108.6 170 113 C140 120.4 70 120.4 36 113 L20 99 Z"
                        fill="var(--uwBoat)"
                      ></path>
                      <path d="M101 117.6 L117 117 L108.6 152.4 L101.4 152.4 Z" fill="var(--uwBoat)"></path>
                      <path
                        d="M123 156 C123 152.2 117 151 111 151 L92 152 C87.5 152.6 84 154.6 81 156 C84 157.4 87.5 159.4 92 160 L111 161 C117 161 123 159.8 123 156 Z"
                        fill="var(--uwBoat)"
                      ></path>
                      <path d="M46 115 L54 115 L52.2 138 C51.8 140.6 48.6 140.6 48.2 138 Z" fill="var(--uwBoat)"></path>
                      <path d="M10.6 98.4 L15.8 98.4 L15.2 121 L11.2 121 Z" fill="var(--uwBoat)"></path>
                      <path d="M6.2 120.6 L19 120.6 L19 122 L6.2 122 Z" fill="var(--uwBoat)"></path>
                      <path
                        d="M8.4 123.6 C8.4 122.6 10 122 12.4 122 L18.6 122.3 C20.6 122.6 21.4 123.8 21.4 125 C21.4 126.2 20.6 127.3 18.6 127.6 L12.4 127.9 C10 127.9 8.4 127.4 8.4 126.4 Z"
                        fill="var(--uwBoat)"
                      ></path>
                      <path d="M13.2 127.6 L16.4 127.6 L15 133.6 L14 133.6 Z" fill="var(--uwBoat)"></path>
                      <g className="hb-prop uwb-prop">
                        <path
                          d="M7.4 125 C6.2 122.6 6 120.4 7 119.4 C7.6 120.6 8 122.8 7.8 125 C8 127.2 7.6 129.4 7 130.6 C6 129.6 6.2 127.4 7.4 125 Z"
                          fill="var(--uwBoat)"
                        ></path>
                      </g>
                      <circle cx="7.8" cy="125" r="1.1" fill="var(--uwBoat)"></circle>
                    </g>
                  </svg>
                </div>
              </div>
            </div>
          </div>
          <canvas
            id="keel-uwwake"
            aria-hidden="true"
            style={{
              position: 'absolute',
              left: '0',
              top: '0',
              width: '100%',
              height: '150px',
              pointerEvents: 'none',
              display: 'block',
            }}
          ></canvas>
        </div>
      </section>
    </>
  );
}
