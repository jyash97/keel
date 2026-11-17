// HeroBoat.tsx: the boat on the water above the hero headline (the scene finds it by `.hero-boat svg` and
// drives its wake and float). It is decoration. The scene's values (`v`) drive the boat's float, the sea
// patch and the ripples.
import { wavePath } from '@/lib/wave-path';
import type { SceneVals } from '@/lib/scene/types';

// The four lines of water under the hero boat: where each sits, how tall and long its waves are, and how it
// looks. They run from x=-200 to x=600 (the viewBox is 300 wide) so the sideways slide never shows an edge.
const heroWaves = [
  { className: 'hb-wave1', y: 110, amplitude: 1.6, wavelength: 32, strokeWidth: '1.1', opacity: '0.8' },
  { className: 'hb-wave2', y: 110.8, amplitude: 1, wavelength: 20, strokeWidth: '0.8', opacity: '0.5' },
  { className: 'hb-wave3', y: 109.4, amplitude: 2, wavelength: 48, strokeWidth: '0.7', opacity: '0.38' },
  { className: 'hb-wave4', y: 111.6, amplitude: 0.8, wavelength: 16, strokeWidth: '0.6', opacity: '0.3' },
];

export function HeroBoat({ v }: { v: SceneVals }) {
  return (
    <div
      aria-hidden="true"
      className="hero-boat"
      style={{
        width: '300px',
        maxWidth: '100%',
        height: '176px',
        margin: '0 auto 10px',
        color: 'var(--text)',
      }}
    >
      <svg
        width="300"
        height="176"
        viewBox="0 0 300 176"
        style={{ display: 'block', width: '100%', height: 'auto', overflow: 'visible' }}
      >
        <defs>
          <linearGradient id="hb-sea" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0" stopColor="var(--sea)" stopOpacity="1"></stop>
            <stop offset="0.6" stopColor="var(--sea)" stopOpacity="0.35"></stop>
            <stop offset="1" stopColor="var(--sea)" stopOpacity="0"></stop>
          </linearGradient>
          <linearGradient id="hb-fade" x1="0" y1="0" x2="1" y2="0">
            <stop offset="0" stopColor="#fff" stopOpacity="0"></stop>
            <stop offset="0.2" stopColor="#fff"></stop>
            <stop offset="0.8" stopColor="#fff"></stop>
            <stop offset="1" stopColor="#fff" stopOpacity="0"></stop>
          </linearGradient>
          <linearGradient id="hb-depth" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0" stopColor="#fff"></stop>
            <stop offset="0.6" stopColor="#fff" stopOpacity="0.85"></stop>
            <stop offset="1" stopColor="#fff" stopOpacity="0"></stop>
          </linearGradient>
          <mask id="hb-deep">
            <rect x="-200" y="110" width="2000" height="66" fill="url(#hb-depth)"></rect>
          </mask>
          <linearGradient id="hb-depth2" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0" stopColor="#fff"></stop>
            <stop offset="0.55" stopColor="#fff" stopOpacity="0.9"></stop>
            <stop offset="1" stopColor="#fff" stopOpacity="0"></stop>
          </linearGradient>
          <mask id="hb-deep2">
            <rect x="-200" y="110" width="2000" height="66" fill="url(#hb-depth2)"></rect>
          </mask>
          <mask id="hb-edges">
            <rect x="0" y="-20" width="300" height="216" fill="url(#hb-fade)"></rect>
          </mask>
          <clipPath id="hb-above">
            <rect x="-200" y="-80" width="2000" height="190"></rect>
          </clipPath>
          <clipPath id="hb-below">
            <rect x="-200" y="110" width="2000" height="176"></rect>
          </clipPath>
          <filter id="hb-refract" x="-20%" y="-20%" width="140%" height="140%">
            <feTurbulence type="fractalNoise" baseFrequency="0.012 0.06" numOctaves="1" seed="4" result="n">
              <animate
                attributeName="baseFrequency"
                values="0.012 0.06;0.015 0.075;0.012 0.06"
                dur="9s"
                repeatCount="indefinite"
              ></animate>
            </feTurbulence>
            <feDisplacementMap
              in="SourceGraphic"
              in2="n"
              scale="2.4"
              xChannelSelector="R"
              yChannelSelector="G"
            ></feDisplacementMap>
          </filter>
          <radialGradient id="hb-glow" cx="0.5" cy="0" r="0.7">
            <stop offset="0" stopColor="var(--wl)" stopOpacity="0.2"></stop>
            <stop offset="1" stopColor="var(--wl)" stopOpacity="0"></stop>
          </radialGradient>
        </defs>
        <g mask="url(#hb-edges)" style={{ opacity: v.seaPatch }}>
          <rect y="110" width="300" height="66" fill="url(#hb-sea)"></rect>
          <ellipse cx="149" cy="110" rx="130" ry="30" fill="url(#hb-glow)" clipPath="url(#hb-below)"></ellipse>
        </g>
        <g clipPath="url(#hb-below)" mask="url(#hb-deep)">
          <g className="hb-under" filter="url(#hb-refract)">
            <g
              style={{
                transform: v.boatDrive,
                transformBox: 'view-box',
                transformOrigin: '149px 110px',
              }}
            >
              <g style={{ animation: v.boatRev, transformBox: 'view-box' }}>
                <g className="hb-float">
                  <g transform="translate(49 0)">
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
                    <g className="hb-prop" style={{ animation: v.propAnim }}>
                      <path
                        d="M7.4 125 C6.2 122.6 6 120.4 7 119.4 C7.6 120.6 8 122.8 7.8 125 C8 127.2 7.6 129.4 7 130.6 C6 129.6 6.2 127.4 7.4 125 Z"
                        fill="var(--uwBoat)"
                      ></path>
                    </g>
                    <circle cx="7.8" cy="125" r="1.1" fill="var(--uwBoat)"></circle>
                  </g>
                </g>
              </g>
            </g>
          </g>
        </g>
        <g mask="url(#hb-edges)" style={{ opacity: v.rippleOpacity }}>
          <ellipse
            className="hb-ripple"
            cx="149"
            cy="110"
            rx="80"
            ry="3"
            fill="none"
            stroke="var(--wl)"
            strokeWidth="0.8"
            opacity="0"
          >
            <animate attributeName="rx" values="80;145" dur="5s" begin="0s" repeatCount="indefinite"></animate>
            <animate attributeName="ry" values="2.6;6" dur="5s" begin="0s" repeatCount="indefinite"></animate>
            <animate
              attributeName="opacity"
              values="0;0.4;0"
              keyTimes="0;0.15;1"
              dur="5s"
              begin="0s"
              repeatCount="indefinite"
            ></animate>
          </ellipse>
          <ellipse
            className="hb-ripple"
            cx="149"
            cy="110"
            rx="80"
            ry="3"
            fill="none"
            stroke="var(--wl)"
            strokeWidth="0.8"
            opacity="0"
          >
            <animate attributeName="rx" values="80;145" dur="5s" begin="2.5s" repeatCount="indefinite"></animate>
            <animate attributeName="ry" values="2.6;6" dur="5s" begin="2.5s" repeatCount="indefinite"></animate>
            <animate
              attributeName="opacity"
              values="0;0.4;0"
              keyTimes="0;0.15;1"
              dur="5s"
              begin="2.5s"
              repeatCount="indefinite"
            ></animate>
          </ellipse>
        </g>
        <g clipPath="url(#hb-above)">
          <g
            style={{
              transform: v.boatDrive,
              transformBox: 'view-box',
              transformOrigin: '149px 110px',
            }}
          >
            <g style={{ animation: v.boatRev, transformBox: 'view-box' }}>
              <g className="hb-float">
                <g transform="translate(49 0)">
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
              </g>
            </g>
          </g>
        </g>
        <g mask="url(#hb-edges)" style={{ opacity: v.seaPatch }}>
          {heroWaves.map((w) => (
            <path
              key={w.className}
              className={w.className}
              d={wavePath({
                y: w.y,
                amplitude: w.amplitude,
                wavelength: w.wavelength,
                from: -200,
                to: 600,
              })}
              fill="none"
              stroke="var(--wl)"
              strokeWidth={w.strokeWidth}
              strokeLinecap="round"
              opacity={w.opacity}
            />
          ))}
        </g>
      </svg>
    </div>
  );
}
