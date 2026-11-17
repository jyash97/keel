// wave-path.ts: the SVG path of a calm line of water: a row of gentle S-curves (quadratic Béziers) along y.
// One wave is two curves, up then down, so the line crosses `y` every half wavelength.

export interface WaveOptions {
  /** The line the wave crosses (the middle of the wave). */
  y: number;
  /** How far the curves reach above and below `y` (control points sit this far off the line). */
  amplitude: number;
  /** The distance from one crest to the next. */
  wavelength: number;
  /** Where the path starts. */
  from: number;
  /** The path runs until it reaches (or passes) this x. */
  to: number;
}

// 96, 93.5, -185: no trailing zeros, no float noise.
const n = (value: number) => String(Math.round(value * 100) / 100);

export function wavePath({ y, amplitude, wavelength, from, to }: WaveOptions): string {
  const half = wavelength / 2;
  let d = `M${n(from)} ${n(y)}`;
  // Count the curves instead of adding to x each time, so the numbers stay exact.
  for (let i = 0, x = from; x < to; i++) {
    const end = from + (i + 1) * half;
    const control = y + (i % 2 === 0 ? -amplitude : amplitude);
    d += ` Q${n(x + half / 2)} ${n(control)} ${n(end)} ${n(y)}`;
    x = end;
  }
  return d;
}
