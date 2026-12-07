'use client';
// DownloadNotice.tsx: when someone clicks any link to the disk image (the header's Download, the hero, the end of
// the story, the Download section), the download starts as usual and a small popover opens next to that link: drag
// Keel to Applications and open it there; the first time, macOS says it can't verify it, because Apple only drops
// that warning for notarized apps and Keel isn't notarized yet; then the one-time way through (macOS 15, then 13
// and 14) and a link to the full steps (#first-open).
//
// One document listener, so links drawn by the scene are covered too. It never stops the click (no
// preventDefault). Placement: under the link (above it when there is no room); on a narrow screen, a sheet at the
// bottom. A link inside a fixed bar (the header) keeps the popover fixed to the screen; anywhere else it scrolls
// with the page. Closes with its × button, Esc, or a click outside it. It does not take focus (the download
// should not be interrupted); its text is announced politely. Styles: `.dn-*` in app/globals.css.
// When Keel is notarized, remove this with FirstOpenSection.
import { useEffect, useRef, useState, type ReactElement } from 'react';

type Place = { top: number; left: number; fixed: boolean; sheet: boolean; above: boolean };

const WIDTH = 340;
const GAP = 10;
const EDGE = 12;

/** Whether the element sits in a fixed or sticky bar, so the popover should stay fixed to the screen too. */
function inFixedBar(el: Element | null): boolean {
  for (let node = el; node && node !== document.body; node = node.parentElement) {
    const position = getComputedStyle(node).position;
    if (position === 'fixed' || position === 'sticky') return true;
  }
  return false;
}

function placeFor(link: HTMLElement): Place {
  const rect = link.getBoundingClientRect();
  if (window.innerWidth < 560) return { top: 0, left: 0, fixed: true, sheet: true, above: false };
  const fixed = inFixedBar(link);
  const width = Math.min(WIDTH, window.innerWidth - EDGE * 2);
  const left = Math.min(Math.max(EDGE, rect.left + rect.width / 2 - width / 2), window.innerWidth - width - EDGE);
  // About 280 px tall: under the link when it fits, otherwise above it.
  const above = rect.bottom + GAP + 280 > window.innerHeight && rect.top - GAP - 280 > 0;
  const top = above ? rect.top - GAP : rect.bottom + GAP;
  const scrollY = fixed ? 0 : window.scrollY;
  const scrollX = fixed ? 0 : window.scrollX;
  return { top: top + scrollY, left: left + scrollX, fixed, sheet: false, above };
}

export function DownloadNotice(): ReactElement | null {
  const [place, setPlace] = useState<Place | null>(null);
  const box = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const onClick = (event: MouseEvent): void => {
      const target = event.target as Element | null;
      const link = target?.closest?.('a[href]') as HTMLAnchorElement | null;
      if (link && /\.dmg$/i.test(link.pathname)) {
        setPlace(placeFor(link));
        return;
      }
      // A click anywhere outside the popover closes it.
      if (box.current && target && !box.current.contains(target)) setPlace(null);
    };
    const onKey = (event: KeyboardEvent): void => {
      if (event.key === 'Escape') setPlace(null);
    };
    document.addEventListener('click', onClick);
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('click', onClick);
      document.removeEventListener('keydown', onKey);
    };
  }, []);

  if (!place) return null;
  const style = place.sheet
    ? undefined
    : { top: `${place.top}px`, left: `${place.left}px`, width: `${Math.min(WIDTH, window.innerWidth - EDGE * 2)}px` };
  return (
    <div
      ref={box}
      className="dn"
      data-sheet={place.sheet ? '' : undefined}
      data-above={place.above ? '' : undefined}
      data-fixed={place.fixed ? '' : undefined}
      style={style}
      role="status"
      aria-live="polite"
    >
      <div className="dn-head">
        <b>Your download is starting</b>
        <button type="button" className="dn-close" aria-label="Close" onClick={() => setPlace(null)}>
          <svg width="10" height="10" viewBox="0 0 10 10" aria-hidden="true">
            <path d="M1.5 1.5l7 7M8.5 1.5l-7 7" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" />
          </svg>
        </button>
      </div>
      <p>
        Open the disk image and drag Keel to <span className="dn-key">Applications</span>. Open it from there.
      </p>
      <p>
        The first time, macOS will say it can’t verify Keel. Apple only removes that warning for apps that are
        notarized, and Keel isn’t yet.
      </p>
      <p>
        Click <span className="dn-key">Done</span>, then open <span className="dn-key">System Settings</span> ›{' '}
        <span className="dn-key">Privacy &amp; Security</span> and click <span className="dn-key">Open Anyway</span>.
        Only once. On macOS 13 or 14, right-click Keel and choose <span className="dn-key">Open</span>.
      </p>
      <a className="dn-link" href="/#first-open" data-analytics="first_open_steps" onClick={() => setPlace(null)}>
        See the steps
      </a>
    </div>
  );
}
