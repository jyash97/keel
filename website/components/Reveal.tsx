'use client';
// Reveal.tsx: marks elements as seen when they scroll into view, so CSS can fade and lift them in once
// (app/features.css, "Also in Keel: reveal"). Renders nothing. The hiding only applies when <html data-js> is
// set (lib/theme.ts's before-paint script) and motion is allowed, so without JavaScript or with Reduce motion
// everything simply shows.
import { useEffect } from 'react';

export function Reveal({ selector }: { selector: string }): null {
  useEffect(() => {
    const items = Array.from(document.querySelectorAll<HTMLElement>(selector));
    const show = (el: Element): void => el.setAttribute('data-in', '');
    if (!('IntersectionObserver' in window)) {
      items.forEach(show);
      return;
    }
    const io = new IntersectionObserver(
      (entries) => {
        for (const e of entries) {
          if (e.isIntersecting) {
            show(e.target);
            io.unobserve(e.target);
          }
        }
      },
      { rootMargin: '0px 0px -8% 0px', threshold: 0.15 },
    );
    items.forEach((el) => io.observe(el));
    return () => io.disconnect();
  }, [selector]);
  return null;
}
