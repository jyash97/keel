'use client';
// StoryHead.tsx: the header over the story's stage. A big chapter number (1 to 4, "/ 4" beside it) that rolls
// like an odometer when the chapter changes, the chapter's name as an overline, the headline (bold sentence,
// then the grey one) and one thin progress line with a notch where each chapter starts. Before chapter 1 only a
// small grey hint shows ("Scroll to watch a workday"), so the hero's headline is the only big one.
//
// Every value comes from the scene (`v.chapter`, `v.caption`, `v.storyFill`, `v.progOpacity`). The swaps are
// CSS transitions on the clock (landing.css, "The story header"): the number rolls through `--chs`, a
// registered custom property, so a change in the middle of a roll carries on from where the digits are; the
// progress line and the fade-in after the hero follow the scroll. A picture: aria-hidden (the story is told to
// screen readers by the list at the end of Story).
import { useEffect, useRef, type CSSProperties } from 'react';
import { CHAPTERS } from '@/lib/scene/story-script';
import { T } from '@/lib/scene/timeline';
import type { SceneVals } from '@/lib/scene/types';

/** Where chapters 2 to 4 start along the progress line, in % of it. */
const NOTCHES = T.chapters
  .slice(1, 4)
  .map((c) => (((c - T.chapters[0]) / (T.chapters[4] - T.chapters[0])) * 100).toFixed(2) + '%');

/** A layer of a stack is the one on screen, one already passed (it left upwards) or one still to come.
 *  (`now` is fractional between two captions: then none is on screen.) */
const at = (i: number, now: number) => (i < now ? 'past' : i === now ? 'now' : 'next');

export function StoryHead({ v }: { v: SceneVals }) {
  // Transitions start once the page shows the scene's first state: opening the page in the middle of the story
  // draws its chapter at once instead of rolling there from chapter 1. The attribute is set by hand, two frames
  // after mounting; React never renders it, so it never removes it, and the server HTML still matches the
  // first client render.
  const head = useRef<HTMLDivElement>(null);
  useEffect(() => {
    let id = requestAnimationFrame(() => {
      id = requestAnimationFrame(() => head.current?.setAttribute('data-live', ''));
    });
    return () => cancelAnimationFrame(id);
  }, []);

  const furniture = { opacity: v.progOpacity };
  return (
    <div ref={head} className="sh" aria-hidden="true" style={{ '--chs': v.chapter } as CSSProperties}>
      <div className="sh-count num" style={furniture}>
        <span className="sh-roll">
          {CHAPTERS.map((name, i) => (
            <span key={name} className="sh-digit" style={{ '--k': i } as CSSProperties}>
              {i + 1}
            </span>
          ))}
        </span>
        <span className="sh-of">/ {CHAPTERS.length}</span>
      </div>
      <div className="sh-text">
        <div className="sh-stack" style={furniture}>
          {CHAPTERS.map((name, i) => (
            <span key={name} className="sh-name" data-st={at(i, v.chapter)}>
              {name}
            </span>
          ))}
        </div>
        <div className="sh-stack sh-caps">
          {v.captions.map((c, i) =>
            // A caption without a headline (the one over the hero) is only a small hint, so the hero's h1 stays
            // the one headline on the first screen.
            c.text ? (
              <p key={i} className="sh-cap" data-st={at(i, v.caption)}>
                {c.text} <span className="sh-aside">{c.aside}</span>
              </p>
            ) : (
              <p key={i} className="sh-cap sh-hint" data-st={at(i, v.caption)}>
                {c.aside}
              </p>
            ),
          )}
        </div>
      </div>
      <div className="sh-line" style={furniture}>
        <span className="sh-fill" style={{ transform: `scaleX(${v.storyFill})` }}></span>
        {NOTCHES.map((left) => (
          <span key={left} className="sh-notch" style={{ left }}></span>
        ))}
      </div>
    </div>
  );
}
