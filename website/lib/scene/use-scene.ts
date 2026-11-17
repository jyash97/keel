'use client';
// use-scene.ts: connects the scene (a plain class) to React. One scene per page; React re-renders when its
// state changes, and the scene starts its scroll listener and animation loop after the first paint.
import { useEffect, useMemo, useRef, useSyncExternalStore } from 'react';
import { KeelScene } from './keel-scene';
import type { SceneVals } from './types';

declare global {
  interface Window {
    /** Matter.js, put here by loadPhysics() because the scene (a plain script) reads it as a global. */
    Matter?: unknown;
  }
}

export function useScene(): SceneVals {
  const ref = useRef<KeelScene | null>(null);
  if (ref.current === null) ref.current = new KeelScene();
  const scene = ref.current;
  // The server and the first client render both see version 0 (an empty state), so hydration matches.
  const version = useSyncExternalStore(scene.subscribe, scene.getVersion, () => 0);

  useEffect(() => {
    scene.componentDidMount();
    // The physics desk (grab a card, throw it in the Trash) needs Matter.js. It is a separate chunk, loaded
    // once the browser is idle so it never competes with the first paint; the desk is a plain scroll scene
    // until it arrives (and stays one if the import fails).
    let cancelled = false;
    const loadPhysics = () => {
      import('matter-js')
        .then((mod) => {
          if (cancelled) return;
          window.Matter = (mod as { default?: unknown }).default ?? mod;
          scene.enablePhysics();
        })
        .catch(() => {});
    };
    // (Safari has no requestIdleCallback)
    const hasIdle = typeof window.requestIdleCallback === 'function';
    const idle = hasIdle ? window.requestIdleCallback(loadPhysics, { timeout: 2000 }) : 0;
    const timer = hasIdle ? 0 : window.setTimeout(loadPhysics, 800);
    return () => {
      cancelled = true;
      if (hasIdle) window.cancelIdleCallback(idle);
      if (timer) window.clearTimeout(timer);
      scene.componentWillUnmount();
    };
  }, [scene]);

  // renderVals() builds a few hundred values; do it once per state change, not once per render.
  // eslint-disable-next-line react-hooks/exhaustive-deps
  return useMemo(() => scene.renderVals(), [scene, version]);
}
