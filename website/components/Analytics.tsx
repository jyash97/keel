'use client';
// Analytics.tsx: sends a page view after each page renders, including moves between pages without a reload
// (the legal pages link back with next/link). Renders nothing; lib/analytics.ts does the rest, and is off
// unless NEXT_PUBLIC_POSTHOG_KEY is set (see README.md > Analytics).
import { useEffect } from 'react';
import { usePathname } from 'next/navigation';
import { pageview } from '@/lib/analytics';

export function Analytics(): null {
  const pathname = usePathname();
  useEffect(() => {
    try {
      pageview();
    } catch {
      /* counting must never break the page */
    }
  }, [pathname]);
  return null;
}
