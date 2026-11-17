// KeelLogo.tsx: the Keel mark (a boat hull, keel and fin), drawn in the current text colour.
// Decorative: put the product name next to it as text.
import type { CSSProperties } from 'react';

export function KeelLogo({ size = 22, style }: { size?: number; style?: CSSProperties }) {
  return (
    <svg aria-hidden="true" width={size} height={size} viewBox="0 0 64 64" style={style}>
      <path d="M5 22.5 H60 Q57.6 29.6 51 32.8 Q46.6 34.6 40 34.6 H17.5 Q10.4 34 7.6 28.6 Z" fill="currentColor" />
      <path d="M31.5 34.2 H40 L35 47.6 H29.6 Z" fill="currentColor" />
      <path
        d="M23.5 49.6 Q23.5 47 26.6 47 H37.8 Q41.6 47 42.2 49.4 Q41.6 52.2 37.8 52.2 H26.6 Q23.5 52.2 23.5 49.6 Z"
        fill="currentColor"
      />
      <path d="M11.6 32.6 H15.4 L14.4 40.2 Q13.4 41.4 12.4 40.2 Z" fill="currentColor" />
    </svg>
  );
}
