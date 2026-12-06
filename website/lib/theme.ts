// theme.ts: the colour theme. One place for the storage key, reading and applying the choice.
//
// The visitor's choice (`ThemePref`) is 'system' | 'light' | 'dark'. The header button calls the first one
// "Auto" (it follows the Mac / phone setting): "Auto" is the label, 'system' is what is stored and what the
// code uses. What is applied to the page is always the resolved 'dark' | 'light' on <html data-theme>; the
// colour tokens in globals.css and `color-scheme` follow from that.
//
// layout.tsx inlines `themeInitScript` in <head> so the theme is on <html> before the first paint (no flash);
// after hydration the scene (keel-scene.ts) takes over through the functions below.

export const THEME_KEY = 'keel-theme';

export type ThemePref = 'system' | 'light' | 'dark';
export type ResolvedTheme = 'dark' | 'light';

const DARK_QUERY = '(prefers-color-scheme: dark)';

/** The saved choice; 'system' when nothing is saved or storage is blocked. */
export function readTheme(): ThemePref {
  try {
    const v = window.localStorage.getItem(THEME_KEY);
    if (v === 'light' || v === 'dark' || v === 'system') return v;
  } catch {
    /* storage blocked (private window, cookies off): fall through */
  }
  return 'system';
}

export function saveTheme(pref: ThemePref): void {
  try {
    window.localStorage.setItem(THEME_KEY, pref);
  } catch {
    /* the choice just won't survive a reload */
  }
}

export function systemPrefersDark(): boolean {
  try {
    return window.matchMedia(DARK_QUERY).matches;
  } catch {
    return true;
  }
}

export function resolveTheme(pref: ThemePref, systemDark: boolean = systemPrefersDark()): ResolvedTheme {
  return pref === 'dark' || (pref !== 'light' && systemDark) ? 'dark' : 'light';
}

/** Puts the resolved theme on <html> (data-theme and color-scheme) and returns it. */
export function applyTheme(pref: ThemePref, systemDark?: boolean): ResolvedTheme {
  const resolved = resolveTheme(pref, systemDark);
  const root = document.documentElement;
  root.dataset.theme = resolved;
  root.style.colorScheme = resolved;
  return resolved;
}

/** The same logic as readTheme + applyTheme as one string, for the inline <script> that runs before paint. */
export const themeInitScript = `(function(){var p=null,d=true;try{p=localStorage.getItem(${JSON.stringify(THEME_KEY)})}catch(e){}try{d=matchMedia(${JSON.stringify(DARK_QUERY)}).matches}catch(e){}var t=p==='dark'||(p!=='light'&&d)?'dark':'light',r=document.documentElement;r.dataset.theme=t;r.style.colorScheme=t;r.setAttribute('data-js','')})();`;
