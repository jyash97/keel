'use client';
// KeelSite.tsx: the landing page's client half. The scene (lib/scene) owns the scroll story, the animations
// and the theme; the header and the story draw from its values (`v`) and re-render as it changes.
//
// Everything else (features, privacy, FAQ, water, footer) is static: app/page.tsx renders it on the server
// and passes it in as `below` and `footer`, so it ships as HTML and is never re-rendered by scene updates
// (React keeps the same element objects between renders, and skips them).
import type { ReactNode } from 'react';
import { useScene } from '@/lib/scene/use-scene';
import { SiteHeader } from './sections/SiteHeader';
import { Story } from './sections/Story';

export function KeelSite({ below, footer }: { below: ReactNode; footer: ReactNode }) {
  const v = useScene();
  return (
    <div className="keel">
      <SiteHeader v={v} />
      <main>
        <Story v={v} />
        {below}
      </main>
      {footer}
    </div>
  );
}
