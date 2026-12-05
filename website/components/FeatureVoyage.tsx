'use client';
// FeatureVoyage.tsx: the features section's only script (lib/voyage.ts). Renders nothing; after the first render
// it starts writing which feature and which beat of its story is on screen, for app/features.css to animate.
// The section is complete HTML without it: every illustration is then drawn in its finished state.
import { useEffect } from 'react';
import { startVoyage } from '@/lib/voyage';

export function FeatureVoyage(): null {
  useEffect(() => {
    const root = document.querySelector<HTMLElement>('[data-fx-voyage]');
    return root ? startVoyage(root) : undefined;
  }, []);
  return null;
}
