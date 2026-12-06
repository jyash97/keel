// KeelLogo.tsx: the Keel mark (a boat hull, keel and fin), drawn in the current text colour.
// Decorative: put the product name next to it as text.
// `tight` crops the drawing to the mark itself (the full 64×64 box leaves the mark low and off-centre next to
// text); `draw` adds the classes the header uses to trace the outline and then fill it once (app/landing.css,
// "Brand mark").
import type { CSSProperties } from 'react';

const PATHS = [
  'M5 22.5 H60 Q57.6 29.6 51 32.8 Q46.6 34.6 40 34.6 H17.5 Q10.4 34 7.6 28.6 Z',
  'M31.5 34.2 H40 L35 47.6 H29.6 Z',
  'M23.5 49.6 Q23.5 47 26.6 47 H37.8 Q41.6 47 42.2 49.4 Q41.6 52.2 37.8 52.2 H26.6 Q23.5 52.2 23.5 49.6 Z',
  'M11.6 32.6 H15.4 L14.4 40.2 Q13.4 41.4 12.4 40.2 Z',
];

export function KeelLogo({
  size = 22,
  style,
  tight = false,
  draw = false,
}: {
  size?: number;
  style?: CSSProperties;
  tight?: boolean;
  draw?: boolean;
}) {
  // The mark spans x 5–60 and y 22.5–52.2; one unit of room keeps the strokes of the drawing animation inside.
  const box = tight ? '4 21.5 57 31.7' : '0 0 64 64';
  return (
    <svg
      aria-hidden="true"
      width={tight ? (size * 57) / 31.7 : size}
      height={size}
      viewBox={box}
      style={style}
      className={draw ? 'mark-draw' : undefined}
    >
      {PATHS.map((d, i) => (
        <path
          key={i}
          d={d}
          fill="currentColor"
          pathLength={draw ? 1 : undefined}
          style={draw ? ({ '--i': i } as CSSProperties) : undefined}
        />
      ))}
    </svg>
  );
}
